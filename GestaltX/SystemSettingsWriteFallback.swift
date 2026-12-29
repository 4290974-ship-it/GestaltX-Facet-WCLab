// SPDX-License-Identifier: GPL-3.0-only
//
//  SystemSettingsWriteFallback.swift
//  GestaltX
//
//  iOS 27.3.1 returns only a read-only sandbox scope for the plain bookmark
//  grant used by ConfigurationProfiles. The Settings plist still exists and is
//  readable, so try one inode-preserving route before giving up:
//
//    1. create a hard link to SharedDeviceConfiguration.plist in the app's
//       writable tmp directory (or, if the sandbox refuses that, in the MG
//       Caches directory covered by GXMGTokenAccess's read-write scope);
//    2. write the new bytes through the link (same inode as the real file);
//    3. remove the temporary link and let SystemSettingsStore read back and
//       verify the real path;
//    4. if the sandbox refuses file-link outside the app container, reuse the
//       proven iOS 27.3+ App-Group container-root race (normally used for the
//       MobileGestalt cache) against the ConfigurationProfiles SystemGroup
//       container root and write through that temporary read-write scope.
//
//  The normal atomic write is still attempted when the direct lease reports
//  write access; older iOS versions keep their previous behaviour.
//

import Foundation
import Darwin

enum GXSystemSettingsWriteFallback {
    private static let mgCaches = "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches"
    private static let logName = Notification.Name("GestaltX.worse_query.log")

    private static func log(_ message: String) {
        let tagged = "[system-settings][hardlink] " + message
        NSLog("[GXAccess] %@", tagged)
        NotificationCenter.default.post(name: logName, object: nil, userInfo: ["message": tagged])
    }

    private static func posixError(_ operation: String, _ code: Int32) -> NSError {
        let reason = String(cString: Darwin.strerror(code))
        return NSError(domain: NSPOSIXErrorDomain, code: Int(code),
                       userInfo: [NSLocalizedDescriptionKey: "\(operation) failed: \(reason) (errno \(code))"])
    }

    /// Entry point for SystemSettingsStore's writeOverride.
    static func write(_ target: URL, data: Data?) throws {
        guard let data else {
            // The lock-screen value is always a non-nil plist. A delete cannot
            // be represented by an inode-preserving write, so keep the previous
            // error path for that case.
            throw NSError(domain: "GestaltX.SystemSettings", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "This system file cannot be removed through the fallback writer."])
        }

        let path = target.path
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        let attributes = exists ? try? FileManager.default.attributesOfItem(atPath: path) : nil
        let mode = (attributes?[.posixPermissions] as? NSNumber)?.uint16Value

        // Keep the old write path when the lease actually grants write access.
        if exists, Darwin.access(path, W_OK) != 0 {
            log("direct lease is read-only for \(path); trying hardlink")
        } else {
            do {
                try data.write(to: target, options: .atomic)
                if let mode { _ = Darwin.chmod(path, mode_t(mode)) }
                return
            } catch {
                log("direct write failed (\(error.localizedDescription)); trying hardlink")
            }
        }

        guard exists, !isDirectory.boolValue else {
            throw NSError(domain: "GestaltX.SystemSettings", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "The settings file does not exist and cannot be linked."])
        }

        // Ask the existing access layer for a read lease on the parent. The
        // store already holds one, but keeping a local lease makes this helper
        // self-contained if it is ever called from another context.
        let parent = target.deletingLastPathComponent().path
        let readHandle = GXCustomizationAccess.acquirePath(parent)
        if readHandle < 0 {
            log("could not reacquire read lease for \(parent): \(readHandle)")
        }
        defer { if readHandle >= 0 { worse_query_release(readHandle) } }

        var attempts: [(String, String)] = []
        let temporaryDirectory = FileManager.default.temporaryDirectory
        attempts.append(("app-tmp", temporaryDirectory.appendingPathComponent("gxlink-\(UUID().uuidString)").path))

        // A hard link in the MG Caches tree enjoys the proven read-write lease
        // obtained by the 27.3 single-group race. Acquire that lease only if
        // the app's own tmp directory cannot be used.
        var mgHandle: Int64 = -1
        defer { if mgHandle >= 0 { worse_query_release(mgHandle) } }

        var lastError = EPERM
        for (label, linkPath) in attempts {
            errno = 0
            if Darwin.link(path, linkPath) != 0 {
                lastError = errno
                log("\(label) link refused errno=\(lastError) (\(String(cString: Darwin.strerror(lastError))))")
                continue
            }
            log("\(label) link created for \(path)")
            do {
                try overwrite(linkPath, with: data, mode: mode)
                _ = Darwin.unlink(linkPath)
                log("\(label) write succeeded for \(path)")
                return
            } catch {
                _ = Darwin.unlink(linkPath)
                lastError = Int32((error as NSError).code)
                log("\(label) write via link failed: \(error.localizedDescription)")
            }
        }

        // Last candidate: MG Caches read-write lease.
        mgHandle = GXCustomizationAccess.acquirePath(mgCaches)
        if mgHandle >= 0 {
            let linkPath = (mgCaches as NSString).appendingPathComponent("gxlink-\(UUID().uuidString)")
            errno = 0
            if Darwin.link(path, linkPath) == 0 {
                log("mg-caches link created for \(path)")
                do {
                    try overwrite(linkPath, with: data, mode: mode)
                    _ = Darwin.unlink(linkPath)
                    log("mg-caches write succeeded for \(path)")
                    return
                } catch {
                    _ = Darwin.unlink(linkPath)
                    lastError = Int32((error as NSError).code)
                    log("mg-caches write via link failed: \(error.localizedDescription)")
                }
            } else {
                lastError = errno
                log("mg-caches link refused errno=\(lastError) (\(String(cString: Darwin.strerror(lastError))))")
            }
        } else {
            log("MG Caches read-write lease unavailable: \(mgHandle)")
        }

        // Last resort: the sandbox may deny file-link for a file outside the
        // app container even when the link's destination is writable. Ask the
        // 27.3+ container-root race for a read-write scope covering the whole
        // ConfigurationProfiles SystemGroup container instead.
        let scopeHandle = GXMGTokenAccess.acquireConfigurationProfilesScope()
        if scopeHandle >= 0 {
            defer { worse_query_release(scopeHandle) }
            do {
                log("configurationprofiles scope acquired handle=\(scopeHandle); retrying write")
                try data.write(to: target, options: .atomic)
                if let mode { _ = Darwin.chmod(path, mode_t(mode)) }
                log("configurationprofiles scope write succeeded for \(path)")
                return
            } catch {
                lastError = Int32((error as NSError).code)
                log("configurationprofiles scope write failed: \(error.localizedDescription)")
            }
        } else {
            log("configurationprofiles scope unavailable: \(scopeHandle)")
        }
        throw posixError("hard-link fallback", lastError)
    }

    private static func overwrite(_ path: String, with data: Data, mode: UInt16?) throws {
        let fd = Darwin.open(path, O_WRONLY | O_TRUNC | O_CLOEXEC)
        guard fd >= 0 else { throw posixError("open(link)", errno) }
        defer { _ = Darwin.close(fd) }
        try data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var offset = 0
            while offset < data.count {
                let written = Darwin.write(fd, base.advanced(by: offset), data.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw posixError("write(link)", errno)
                }
                offset += written
            }
        }
        if let mode {
            _ = Darwin.fchmod(fd, mode_t(mode))
        }
        if Darwin.fsync(fd) != 0 {
            throw posixError("fsync(link)", errno)
        }
    }
}
