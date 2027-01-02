// SPDX-License-Identifier: GPL-3.0-only
//
//  LiquidGlassControl.swift
//  One-tap Liquid Glass switches for the supported apps.
//
//  WeChat reuses WCLab's sibling-preserving experiment engine; the other apps
//  reuse the GPL-3.0 LiquidGlassHelper adapters under LiquidGlassBackend with
//  GestaltX's own container lookup and sandbox access.
//

import Foundation

enum LiquidGlassControlKind: String, CaseIterable, Sendable {
    case wechat, qq, x, weibo, taobao, xiaohongshu, bilibili, dianping, tiktok

    /// ExtraAppsStore's identifier. WeChat and QQ have dedicated backends.
    var helperID: String? {
        switch self {
        case .wechat, .qq: return nil
        case .x: return "twitter"
        case .weibo: return "weibo"
        case .taobao: return "taobao"
        case .xiaohongshu: return "xhs"
        case .bilibili: return "bili"
        case .dianping: return "dp"
        case .tiktok: return "tiktok"
        }
    }
}

struct LiquidGlassControlState: Equatable, Sendable {
    var supported = false
    var available = false
    var enabled = false
    var detail = ""
}

enum LiquidGlassControl {
    static let wechatKey = "clicfg_ios26_redesign_enabled"
    private static let wechatSnapshotPrefix = "gxlg.wechat.original."
    private static let lock = NSRecursiveLock()

    // MARK: - Registry

    /// The scanner calls this with the containers it already verified. It keeps
    /// the GPL adapters from doing their own slow container-room scan.
    static func register(_ containers: [String: String]) {
        lock.lock()
        defer { lock.unlock() }
        GXLGRegisterContainers(containers)
    }

    // MARK: - Read state

    static func probe(kind: LiquidGlassControlKind, bundleID: String, container: String?) -> LiquidGlassControlState {
        lock.lock()
        defer { lock.unlock() }
        switch kind {
        case .wechat:
            return probeWeChat(container: resolvedContainer(bundleID: bundleID, fallback: container))
        case .qq:
            return probeQQ()
        default:
            guard let helperID = kind.helperID else { return LiquidGlassControlState(supported: true) }
            let info = ExtraAppsStore.probeSingle(helperID)
            var state = LiquidGlassControlState(supported: true)
            state.available = info.available
            state.enabled = info.available && info.enabled
            return state
        }
    }

    static func setEnabled(kind: LiquidGlassControlKind, bundleID: String, container: String?, enabled: Bool) -> (state: LiquidGlassControlState, error: String?) {
        lock.lock()
        defer { lock.unlock() }
        switch kind {
        case .wechat:
            let result = applyWeChat(container: resolvedContainer(bundleID: bundleID, fallback: container), enabled: enabled)
            return (result.state, result.error)
        case .qq:
            let status = WQQGlassStatus(nil, nil)
            let available = boolValue(status["available"])
            guard available else {
                return (probeQQ(), L("Open QQ and sign in once, then scan again."))
            }
            let uin = (status["account"] as? String) ?? ""
            var diagnostic: NSString?
            let ok = WQQGlassSetEnabled(uin, enabled, &diagnostic)
            if !ok {
                let detail = (diagnostic as String?)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return (probeQQ(), detail.isEmpty ? L("QQ did not accept the Liquid Glass change.") : detail)
            }
            return (probeQQ(), nil)
        default:
            guard let helperID = kind.helperID else {
                return (LiquidGlassControlState(supported: true), L("This app has no one-tap adapter."))
            }
            let result = ExtraAppsStore.setEnabled(helperID, enabled)
            let state = probe(kind: kind, bundleID: bundleID, container: container)
            if !result.ok {
                return (state, result.detail)
            }
            return (state, nil)
        }
    }

    // MARK: - WeChat (WCLab experiment engine)

    private static func resolvedContainer(bundleID: String, fallback: String?) -> String? {
        if let fallback, !fallback.isEmpty { return fallback }
        return GXLGContainerForBundleID(bundleID)
    }

    private static func probeWeChat(container: String?) -> LiquidGlassControlState {
        var state = LiquidGlassControlState(supported: true)
        guard let container, !container.isEmpty else { return state }
        let dirs = WCExptDirectoriesInContainer(container, nil)
        guard !dirs.isEmpty else { return state }
        state.available = true
        var on = 0
        for dir in dirs {
            let keyState = WCLabExptEngine.state(forKey: wechatKey, inDirectory: dir)
            if valueIsOn(keyState.value) { on += 1 }
        }
        state.enabled = on > 0
        state.detail = "\(on)/\(dirs.count)"
        return state
    }

    private static func valueIsOn(_ value: String?) -> Bool {
        guard let value else { return false }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !trimmed.isEmpty && trimmed != "0" && trimmed != "false"
    }

    private static func wechatSnapshotKey(_ dir: String) -> String {
        "\(wechatSnapshotPrefix)\(dir)|\(wechatKey)"
    }

    private static func loadWechatSnapshot(_ dir: String) -> OriginalKeySnapshot? {
        guard let data = UserDefaults.standard.data(forKey: wechatSnapshotKey(dir)) else { return nil }
        return try? JSONDecoder().decode(OriginalKeySnapshot.self, from: data)
    }

    private static func saveWechatSnapshotIfNeeded(_ dir: String) {
        let storageKey = wechatSnapshotKey(dir)
        guard UserDefaults.standard.data(forKey: storageKey) == nil else { return }
        let keyState = WCLabExptEngine.state(forKey: wechatKey, inDirectory: dir)
        let snapshot = OriginalKeySnapshot(
            existed: keyState.exists,
            exptId: keyState.exptId,
            itemBytesBase64: keyState.itemBytes?.base64EncodedString(),
            originalValue: keyState.value
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    private static func clearWechatSnapshot(_ dir: String) {
        UserDefaults.standard.removeObject(forKey: wechatSnapshotKey(dir))
    }

    private static func wechatLockAfterWrite() -> Bool {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "wclab.lockAfterWrite") == nil { return true }
        return defaults.bool(forKey: "wclab.lockAfterWrite")
    }

    private static func applyWeChat(container: String?, enabled: Bool) -> (state: LiquidGlassControlState, error: String?) {
        guard let container, !container.isEmpty else {
            return (probeWeChat(container: nil), L("WeChat was not found or its data container is unavailable."))
        }
        let dirs = WCExptDirectoriesInContainer(container, nil)
        guard !dirs.isEmpty else {
            return (probeWeChat(container: container), L("Open WeChat once and sign in, then scan again."))
        }
        if WCProcessIsRunning("WeChat") {
            return (probeWeChat(container: container), L("Force-quit WeChat completely before changing its Liquid Glass setting."))
        }

        let lockAfterWrite = wechatLockAfterWrite()
        var before: [String: WCLabKeyState] = [:]
        var wasLocked: [String: Bool] = [:]
        var written: [String] = []
        var failure: String?

        for dir in dirs {
            before[dir] = WCLabExptEngine.state(forKey: wechatKey, inDirectory: dir)
            wasLocked[dir] = WCCacheFilesLocked(dir)
        }

        for dir in dirs {
            let prior = before[dir]!
            if enabled { saveWechatSnapshotIfNeeded(dir) }
            _ = WCSetCacheFilesLocked(dir, false)
            let result: WCLabWriteResult
            if enabled {
                result = WCLabExptEngine.writeKey(wechatKey, value: "1", inDirectory: dir)
            } else if let snapshot = loadWechatSnapshot(dir), !snapshot.existed {
                result = WCLabExptEngine.restoreKey(wechatKey, exptId: nil, itemBytes: nil, inDirectory: dir)
            } else {
                result = WCLabExptEngine.writeKey(wechatKey, value: "0", inDirectory: dir)
            }

            if result.ok {
                written.append(dir)
                if enabled {
                    if wasLocked[dir] == true || lockAfterWrite {
                        _ = WCSetCacheFilesLocked(dir, true)
                    }
                }
            } else {
                failure = result.log
                if wasLocked[dir] == true { _ = WCSetCacheFilesLocked(dir, true) }
                // Put this directory back exactly as it was before the attempt.
                _ = WCSetCacheFilesLocked(dir, false)
                _ = WCLabExptEngine.restoreKey(wechatKey,
                                               exptId: prior.exists ? prior.exptId : nil,
                                               itemBytes: prior.exists ? prior.itemBytes : nil,
                                               inDirectory: dir)
                if wasLocked[dir] == true { _ = WCSetCacheFilesLocked(dir, true) }
                break
            }
        }

        if failure != nil, !written.isEmpty {
            for dir in written.reversed() {
                guard let prior = before[dir] else { continue }
                _ = WCSetCacheFilesLocked(dir, false)
                _ = WCLabExptEngine.restoreKey(wechatKey,
                                               exptId: prior.exists ? prior.exptId : nil,
                                               itemBytes: prior.exists ? prior.itemBytes : nil,
                                               inDirectory: dir)
                if wasLocked[dir] == true { _ = WCSetCacheFilesLocked(dir, true) }
            }
        }

        let state = probeWeChat(container: container)
        if let failure {
            let trimmed = failure.trimmingCharacters(in: .whitespacesAndNewlines)
            return (state, trimmed.isEmpty ? L("WeChat did not accept the Liquid Glass change.") : trimmed)
        }
        if !enabled {
            for dir in dirs where state.enabled == false || written.contains(dir) { clearWechatSnapshot(dir) }
        }
        return (state, nil)
    }

    // MARK: - QQ

    private static func probeQQ() -> LiquidGlassControlState {
        let status = WQQGlassStatus(nil, nil)
        var state = LiquidGlassControlState(supported: true)
        state.available = boolValue(status["available"])
        state.enabled = state.available && boolValue(status["enabled"])
        if let account = status["account"] as? String, !account.isEmpty {
            state.detail = account
        }
        return state
    }

    private static func boolValue(_ value: Any?) -> Bool {
        if let number = value as? NSNumber { return number.boolValue }
        if let bool = value as? Bool { return bool }
        return false
    }
}
