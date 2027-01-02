// SPDX-License-Identifier: GPL-3.0-only
//
//  CacheCleanerEngine.swift
//  GestaltX
//
//  App cache scan/clean based on WQFiles' Cache Cleaner (kolbicz/WQFiles,
//  GPL-3.0-or-later). Only Library/Caches and tmp inside app data containers
//  are measured and emptied. Every path is walked with directory-relative
//  openat(O_NOFOLLOW)/fstatat calls, so an app-controlled symlink is never
//  followed and files outside the selected cache folders are never touched.
//

import Foundation
import Darwin

enum CacheCleanerError: Sendable {
    case accessDenied
    case cannotList
}

struct CacheCleanerApp: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let container: String
    let containerDevice: UInt64
    let containerInode: UInt64
    let cachesBytes: UInt64
    let tempBytes: UInt64
    let limited: Bool
    var totalBytes: UInt64 { cachesBytes + tempBytes }
}

enum CacheCleanerStage: Sendable {
    case preparing
    case readingNames
    case measuring(done: Int, total: Int)
    case cleaning(done: Int, total: Int)
}

struct CacheCleanerScanResult: Sendable {
    var apps: [CacheCleanerApp] = []
    var checked: Int = 0
    var limited: Int = 0
    var skipped: Int = 0
    var error: CacheCleanerError?
}

struct CacheCleanerCleanResult: Sendable {
    var freed: UInt64 = 0
    var cleaned: Int = 0
    var failures: [String] = []
    var cancelled: Bool = false
    var error: CacheCleanerError?
}

final class CacheCleanerCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
}

/// Writes a small number of `[cache]` lines to the existing device log so a
/// failed scan can be diagnosed without guessing which access step failed.
enum CacheCleanerDiagnostics {
    static func log(_ message: String) {
        let line = "[cache] " + message
        NSLog("%@", line)
        NotificationCenter.default.post(name: Notification.Name("GestaltX.worse_query.log"),
                                        object: nil, userInfo: ["message": line])
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = documents.appendingPathComponent("gestaltx.log")
        let payload = (line + "\n").data(using: .utf8) ?? Data()
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: payload)
        } else {
            try? payload.write(to: url, options: .atomic)
        }
    }
}

enum CacheCleanerEngine {
    static let appRoot = "/private/var/mobile/Containers/Data/Application"
    /// WQFiles skips tiny rows; the same cutoff keeps the list to real caches.
    static let minimumBytes: UInt64 = 64 * 1024

    // MARK: - Scan

    /// Uses GestaltX's proven LaunchServices inventory for app identifiers,
    /// display names and container paths, then grants each container its own
    /// scope before measuring Library/Caches and tmp. The previous xattr-only
    /// implementation silently skipped every app when identity/name lookup
    /// failed after a reboot.
    static func scan(progress: @escaping @Sendable (CacheCleanerStage) -> Void,
                     cancellation: CacheCleanerCancellation) -> CacheCleanerScanResult {
        var result = CacheCleanerScanResult()
        progress(.preparing)
        let handle = GXCustomizationAccess.acquirePath(appRoot)
        guard handle >= 0 else {
            result.error = .accessDenied
            CacheCleanerDiagnostics.log("scan: appRoot access denied handle=\(handle)")
            return result
        }
        defer { worse_query_release(handle) }
        CacheCleanerDiagnostics.log("scan: appRoot handle=\(handle)")

        progress(.readingNames)
        let raw = GXCustomizationAccess.launchApplicationInventory(true)
        let items = raw["applications"] as? [[String: Any]] ?? []
        let displayNames = GXCustomizationAccess.applicationDisplayNames() as? [String: String] ?? [:]
        CacheCleanerDiagnostics.log("scan: inventory count=\(items.count) complete=\(raw["complete"] ?? "?")")
        let ownBundle = Bundle.main.bundleIdentifier ?? ""
        var jobs: [(id: String, name: String, container: String)] = []
        var seen = Set<String>()
        for item in items {
            if let installed = item["installed"] as? NSNumber, !installed.boolValue {
                result.skipped += 1
                continue
            }
            guard let id = item["identifier"] as? String, !id.isEmpty,
                  let rawContainer = item["container"] as? String else {
                result.skipped += 1
                continue
            }
            var container = rawContainer
            if container.hasPrefix("/var/") { container = "/private" + container }
            guard container.hasPrefix(appRoot + "/"),
                  let last = container.split(separator: "/").last,
                  UUID(uuidString: String(last)) != nil else {
                result.skipped += 1
                continue
            }
            if id == ownBundle { continue }
            guard seen.insert(container).inserted else { continue }
            let rawName = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let mappedName = displayNames[id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let bundleName = Self.appBundleDisplayName(item["bundle"] as? String) ?? ""
            let name: String
            if !rawName.isEmpty, rawName != id {
                name = rawName
            } else if !mappedName.isEmpty, mappedName != id {
                name = mappedName
            } else if !bundleName.isEmpty, bundleName != id {
                name = bundleName
            } else {
                name = id
            }
            jobs.append((id, name, container))
        }
        guard !jobs.isEmpty else {
            result.error = .cannotList
            CacheCleanerDiagnostics.log("scan: no apps after filtering inventory=\(items.count) skipped=\(result.skipped)")
            return result
        }

        for (index, job) in jobs.enumerated() {
            if cancellation.isCancelled { break }
            progress(.measuring(done: index, total: jobs.count))
            result.checked += 1

            let containerHandle = GXCustomizationAccess.acquirePath(job.container)
            defer { if containerHandle >= 0 { worse_query_release(containerHandle) } }
            let containerFD = open(job.container, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard containerFD >= 0 else {
                result.limited += 1
                CacheCleanerDiagnostics.log("scan: open failed app=\(job.id) errno=\(errno) token=\(containerHandle)")
                continue
            }
            var info = stat()
            guard fstat(containerFD, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR else {
                close(containerFD)
                result.limited += 1
                continue
            }
            let identity = GXCustomizationAccess.containerIdentity(for: job.container)
            if let identity, !identity.isEmpty, identity != job.id {
                close(containerFD)
                result.limited += 1
                CacheCleanerDiagnostics.log("scan: identity mismatch app=\(job.id) container=\(job.container) identity=\(identity)")
                continue
            }
            let caches = measure(child: ["Library", "Caches"], from: containerFD, cancellation: cancellation)
            let tmp = measure(child: ["tmp"], from: containerFD, cancellation: cancellation)
            close(containerFD)

            let limited = caches.error || tmp.error
            if limited { result.limited += 1 }
            CacheCleanerDiagnostics.log("scan: app=\(job.id) caches=\(caches.bytes) tmp=\(tmp.bytes) limited=\(limited) token=\(containerHandle) identity=\(identity ?? "-")")
            if !limited && caches.bytes + tmp.bytes < minimumBytes { continue }
            result.apps.append(CacheCleanerApp(id: job.id, name: job.name, container: job.container,
                                               containerDevice: UInt64(UInt32(bitPattern: info.st_dev)),
                                               containerInode: UInt64(info.st_ino),
                                               cachesBytes: caches.bytes, tempBytes: tmp.bytes,
                                               limited: limited))
        }
        progress(.measuring(done: jobs.count, total: jobs.count))
        result.apps.sort {
            if $0.totalBytes != $1.totalBytes { return $0.totalBytes > $1.totalBytes }
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        CacheCleanerDiagnostics.log("scan: done checked=\(result.checked) rows=\(result.apps.count) limited=\(result.limited) skipped=\(result.skipped)")
        return result
    }

    /// LaunchServices often returns only bundle identifiers for sideloaded or
    /// restricted apps. The app bundle itself still carries its display name;
    /// try the localized Info.plist, then fall back to the base name.
    private static func appBundleDisplayName(_ rawPath: String?) -> String? {
        guard let rawPath, !rawPath.isEmpty else { return nil }
        let path = rawPath.hasPrefix("/var/") ? "/private" + rawPath : rawPath
        guard let bundle = Bundle(path: path) else { return nil }
        for key in ["CFBundleDisplayName", "CFBundleName"] {
            if let localized = bundle.localizedInfoDictionary?[key] as? String {
                let trimmed = localized.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            if let base = bundle.object(forInfoDictionaryKey: key) as? String {
                let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private static func scanLegacy(progress: @escaping @Sendable (CacheCleanerStage) -> Void,
                     cancellation: CacheCleanerCancellation) -> CacheCleanerScanResult {
        var result = CacheCleanerScanResult()
        progress(.preparing)
        let handle = GXCustomizationAccess.acquirePath(appRoot)
        guard handle >= 0 else {
            result.error = .accessDenied
            return result
        }
        defer { worse_query_release(handle) }

        let rootFD = open(appRoot, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard rootFD >= 0 else {
            result.error = .cannotList
            return result
        }
        defer { close(rootFD) }

        let uuids = containerUUIDs(rootFD: rootFD)
        guard !uuids.isEmpty else {
            result.error = .cannotList
            return result
        }

        progress(.readingNames)
        let names = GXCustomizationAccess.applicationDisplayNames() as? [String: String] ?? [:]
        let ownBundle = Bundle.main.bundleIdentifier ?? ""
        let ownUUID = NSHomeDirectory().split(separator: "/").last.map(String.init) ?? ""

        for (index, uuid) in uuids.enumerated() {
            if cancellation.isCancelled { break }
            progress(.measuring(done: index, total: uuids.count))
            result.checked += 1

            let container = appRoot + "/" + uuid
            let containerFD = openat(rootFD, uuid, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard containerFD >= 0 else {
                result.limited += 1
                continue
            }

            var info = stat()
            guard fstat(containerFD, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR else {
                close(containerFD)
                result.limited += 1
                continue
            }

            guard let identity = GXCustomizationAccess.containerIdentity(for: container),
                  !identity.isEmpty else {
                close(containerFD)
                result.skipped += 1
                continue
            }
            if identity == ownBundle || uuid == ownUUID {
                close(containerFD)
                continue
            }
            // Only apps LaunchServices knows by a display name are user-facing
            // software. Anonymous daemon containers are left out.
            guard let displayName = names[identity], !displayName.isEmpty else {
                close(containerFD)
                result.skipped += 1
                continue
            }

            let caches = measure(child: ["Library", "Caches"], from: containerFD, cancellation: cancellation)
            let tmp = measure(child: ["tmp"], from: containerFD, cancellation: cancellation)
            close(containerFD)

            let device = UInt64(UInt32(bitPattern: info.st_dev))
            let inode = UInt64(info.st_ino)
            let limited = caches.error || tmp.error
            if !limited && caches.bytes + tmp.bytes < minimumBytes {
                continue
            }
            if limited { result.limited += 1 }
            result.apps.append(CacheCleanerApp(id: identity, name: displayName, container: container,
                                               containerDevice: device, containerInode: inode,
                                               cachesBytes: caches.bytes, tempBytes: tmp.bytes,
                                               limited: limited))
        }
        progress(.measuring(done: uuids.count, total: uuids.count))
        result.apps.sort {
            if $0.totalBytes != $1.totalBytes { return $0.totalBytes > $1.totalBytes }
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        return result
    }

    /// UUID-named directories directly under the app data root. Any symlink or
    /// non-directory entry is ignored; later opens also use O_NOFOLLOW.
    private static func containerUUIDs(rootFD: Int32) -> [String] {
        let streamFD = dup(rootFD)
        guard streamFD >= 0, let stream = fdopendir(streamFD) else {
            if streamFD >= 0 { close(streamFD) }
            return []
        }
        defer { closedir(stream) }
        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(stream) else { break }
            let name = entryName(entry)
            if name == "." || name == ".." || UUID(uuidString: name) == nil { continue }
            var info = stat()
            guard fstatat(rootFD, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
                  (info.st_mode & S_IFMT) == S_IFDIR else { continue }
            names.append(name)
        }
        names.sort()
        return names
    }

    private static func measure(child: [String], from baseFD: Int32,
                                cancellation: CacheCleanerCancellation) -> (bytes: UInt64, error: Bool) {
        let fd = openRelative(baseFD, child)
        guard fd >= 0 else {
            let code = errno
            // A missing Library/Caches or tmp is a normal empty target.
            return (0, code != ENOENT && code != ENOTDIR)
        }
        defer { close(fd) }
        let measured = measureDirectory(fd, cancellation: cancellation)
        return (measured.bytes, !measured.complete || measured.cancelled)
    }

    private static func measureDirectory(_ fd: Int32,
                                         cancellation: CacheCleanerCancellation) -> (bytes: UInt64, complete: Bool, cancelled: Bool) {
        let streamFD = dup(fd)
        guard streamFD >= 0, let stream = fdopendir(streamFD) else {
            if streamFD >= 0 { close(streamFD) }
            return (0, false, cancellation.isCancelled)
        }
        defer { closedir(stream) }
        var total: UInt64 = 0
        var complete = true
        var cancelled = false
        while true {
            if cancellation.isCancelled { cancelled = true; complete = false; break }
            errno = 0
            guard let entry = readdir(stream) else {
                if errno != 0 { complete = false }
                break
            }
            let name = entryName(entry)
            if name == "." || name == ".." { continue }
            var info = stat()
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { complete = false; continue }
            if (info.st_mode & S_IFMT) == S_IFDIR {
                let childFD = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard childFD >= 0 else { complete = false; continue }
                let sub = measureDirectory(childFD, cancellation: cancellation)
                close(childFD)
                total += sub.bytes
                if !sub.complete { complete = false }
                if sub.cancelled { cancelled = true; break }
            } else {
                total += allocatedSize(info)
            }
        }
        return (total, complete, cancelled)
    }

    // MARK: - Clean

    static func clean(apps: [CacheCleanerApp],
                      progress: @escaping @Sendable (CacheCleanerStage) -> Void,
                      cancellation: CacheCleanerCancellation) -> CacheCleanerCleanResult {
        var result = CacheCleanerCleanResult()
        guard !apps.isEmpty else { return result }
        progress(.preparing)
        let handle = GXCustomizationAccess.acquirePath(appRoot)
        guard handle >= 0 else {
            result.error = .accessDenied
            return result
        }
        defer { worse_query_release(handle) }
        CacheCleanerDiagnostics.log("clean: appRoot handle=\(handle) apps=\(apps.count)")

        for (index, app) in apps.enumerated() {
            if cancellation.isCancelled { result.cancelled = true; break }
            progress(.cleaning(done: index, total: apps.count))

            let containerHandle = GXCustomizationAccess.acquirePath(app.container)
            defer { if containerHandle >= 0 { worse_query_release(containerHandle) } }
            let containerFD = open(app.container, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard containerFD >= 0 else {
                result.failures.append(app.name)
                CacheCleanerDiagnostics.log("clean: open failed app=\(app.id) errno=\(errno) token=\(containerHandle)")
                continue
            }
            defer { close(containerFD) }

            var info = stat()
            guard fstat(containerFD, &info) == 0,
                  (info.st_mode & S_IFMT) == S_IFDIR,
                  UInt64(UInt32(bitPattern: info.st_dev)) == app.containerDevice,
                  UInt64(info.st_ino) == app.containerInode,
                  GXCustomizationAccess.containerIdentity(for: app.container) == app.id else {
                result.failures.append(app.name)
                CacheCleanerDiagnostics.log("clean: identity/inode check failed app=\(app.id) token=\(containerHandle)")
                continue
            }

            var allOK = true
            for child in [["Library", "Caches"], ["tmp"]] {
                let targetFD = openRelative(containerFD, child)
                guard targetFD >= 0 else {
                    let code = errno
                    if code != ENOENT && code != ENOTDIR { allOK = false }
                    continue
                }
                let purged = purgeDirectory(targetFD, cancellation: cancellation)
                close(targetFD)
                result.freed += purged.freed
                if purged.cancelled { result.cancelled = true }
                if !purged.complete { allOK = false }
                if purged.cancelled { break }
            }
            if allOK { result.cleaned += 1 } else { result.failures.append(app.name) }
            CacheCleanerDiagnostics.log("clean: app=\(app.id) ok=\(allOK) freed=\(result.freed) token=\(containerHandle)")
            if result.cancelled { break }
        }
        progress(.cleaning(done: apps.count, total: apps.count))
        CacheCleanerDiagnostics.log("clean: done freed=\(result.freed) cleaned=\(result.cleaned) failures=\(result.failures.count) cancelled=\(result.cancelled)")
        return result
    }

    private static func purgeDirectory(_ fd: Int32,
                                       cancellation: CacheCleanerCancellation) -> (freed: UInt64, complete: Bool, cancelled: Bool) {
        let streamFD = dup(fd)
        guard streamFD >= 0, let stream = fdopendir(streamFD) else {
            if streamFD >= 0 { close(streamFD) }
            return (0, false, cancellation.isCancelled)
        }
        defer { closedir(stream) }
        var freed: UInt64 = 0
        var complete = true
        var cancelled = false
        while true {
            if cancellation.isCancelled { cancelled = true; complete = false; break }
            errno = 0
            guard let entry = readdir(stream) else {
                if errno != 0 { complete = false }
                break
            }
            let name = entryName(entry)
            if name == "." || name == ".." { continue }
            var info = stat()
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { complete = false; continue }
            if (info.st_mode & S_IFMT) == S_IFDIR {
                let childFD = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard childFD >= 0 else { complete = false; continue }
                let sub = purgeDirectory(childFD, cancellation: cancellation)
                close(childFD)
                freed += sub.freed
                if sub.cancelled { cancelled = true; complete = false; break }
                if !sub.complete { complete = false; continue }
                if unlinkat(fd, name, AT_REMOVEDIR) != 0 { complete = false }
            } else if unlinkat(fd, name, 0) == 0 {
                freed += allocatedSize(info)
            } else {
                complete = false
            }
        }
        return (freed, complete, cancelled)
    }

    // MARK: - POSIX helpers

    /// Opens each component relative to the previous directory with O_NOFOLLOW.
    /// The returned descriptor is new and owned by the caller. On failure the
    /// original errno is preserved for the ENOENT/ELOOP distinction.
    private static func openRelative(_ baseFD: Int32, _ components: [String]) -> Int32 {
        var current = baseFD
        var owned = false
        for component in components {
            let next = openat(current, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            let failure = errno
            if owned { close(current) }
            if next < 0 { errno = failure; return -1 }
            current = next
            owned = true
        }
        if !owned { return dup(baseFD) }
        return current
    }

    private static func entryName(_ entry: UnsafeMutablePointer<dirent>) -> String {
        let capacity = MemoryLayout.size(ofValue: entry.pointee.d_name)
        return withUnsafePointer(to: &entry.pointee.d_name) {
            $0.withMemoryRebound(to: CChar.self, capacity: capacity) { String(cString: $0) }
        }
    }

    /// Allocated bytes; this is what deleting the file actually frees, unlike
    /// the logical st_size. Directories themselves stay in place.
    private static func allocatedSize(_ info: stat) -> UInt64 {
        guard info.st_blocks > 0 else { return 0 }
        let blocks = UInt64(info.st_blocks)
        let (value, overflow) = blocks.multipliedReportingOverflow(by: 512)
        return overflow ? UInt64.max : value
    }
}
