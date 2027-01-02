// SPDX-License-Identifier: GPL-3.0-only
//
//  LiquidGlassScanner.swift
//  Read-only discovery of Liquid Glass rollout (灰度) switches in installed
//  apps' local data.
//
//  The scanner reuses GestaltX's LaunchServices inventory and the same
//  sandbox grants used by the cache cleaner. It reads plists, JSON, WeChat
//  `mmexpt` directories, MMKV files and small configuration files, looking for
//  keys that contain `liquid glass` (any separator/case) or the known
//  `glassGate` key. Nothing is written to any app.
//

import Foundation
import Darwin

struct LiquidGlassEvidence: Identifiable, Hashable {
    let id: UUID
    let key: String
    let value: String
    let location: String
    let source: String

    init(key: String, value: String, location: String, source: String) {
        self.id = UUID()
        self.key = key
        self.value = value
        self.location = location
        self.source = source
    }
}

struct LiquidGlassAppScan: Identifiable {
    let id: String
    let name: String
    let bundleID: String
    let version: String
    let knownProfile: String?
    let knownCapable: Bool
    let controlKind: LiquidGlassControlKind?
    let evidence: [LiquidGlassEvidence]
    let hints: [String]

    var hasEvidence: Bool { !evidence.isEmpty }
}

struct LiquidGlassKnownStatus: Identifiable {
    let id: String
    let name: String
    let bundleIDs: [String]
    let installed: Bool
    let expectedKeys: [String]
}

struct LiquidGlassScanReport {
    let scannedApps: Int
    let scannedGroups: Int
    let deepScan: Bool
    let detected: [LiquidGlassAppScan]
    let knownOnly: [LiquidGlassAppScan]
    let knownProfiles: [LiquidGlassKnownStatus]
    let controls: [String: LiquidGlassControlState]
    let errors: [String]
}

private struct LiquidGlassKnownApp {
    let name: String
    let bundleIDs: [String]
    let expectedKeys: [String]
    let control: LiquidGlassControlKind
}

private struct LiquidGlassScanContext {
    var evidence: [LiquidGlassEvidence] = []
    var seenEvidence: Set<String> = []
    var hints: Set<String> = []
    var filesRead = 0
    var bytesRead = 0
    var entriesVisited = 0
    var fileLimit = 180
    var byteLimit = 24 * 1024 * 1024
    var entryLimit = 6000
}

enum LiquidGlassScanner {
    // Public helper compatibility lists. A bundle ID in this table means the
    // app is known to expose a local Liquid Glass experiment switch in at
    // least one published helper; actual rollout still depends on the app
    // version and the account.
    private static let knownApps: [LiquidGlassKnownApp] = [
        LiquidGlassKnownApp(
            name: "WeChat",
            bundleIDs: ["com.tencent.xin"],
            expectedKeys: ["clicfg_ios26_redesign_enabled", "Library/WechatPrivate/*/mmexpt"],
            control: .wechat
        ),
        LiquidGlassKnownApp(
            name: "QQ",
            bundleIDs: ["com.tencent.mqq"],
            expectedKeys: ["qq_liquid_glass_enabled_*", "qq_liquid_glass_enabled_key_switch"],
            control: .qq
        ),
        LiquidGlassKnownApp(
            name: "X",
            bundleIDs: ["com.atebits.Tweetie2"],
            expectedKeys: ["T1LiquidGlassRedesignPersistedGate", "ios_liquid_glass_redesign_enabled"],
            control: .x
        ),
        LiquidGlassKnownApp(
            name: "Weibo",
            bundleIDs: ["com.sina.weibo"],
            expectedKeys: ["p_current_liquidGlass_tab_enable", "feature_use_liquidGlass_tab_disable"],
            control: .weibo
        ),
        LiquidGlassKnownApp(
            name: "Taobao",
            bundleIDs: ["com.taobao.taobao4iphone"],
            expectedKeys: ["DeprecatedSystemTabV2", "enableLiquidGlassOverlayTouchPriority"],
            control: .taobao
        ),
        LiquidGlassKnownApp(
            name: "Xiaohongshu",
            bundleIDs: ["com.xingin.discover"],
            expectedKeys: ["ios_liquid_glass_enable", "ios_device_foldable_arr"],
            control: .xiaohongshu
        ),
        LiquidGlassKnownApp(
            name: "Bilibili",
            bundleIDs: ["tv.danmaku.bilianime", "com.bilibili.inter"],
            expectedKeys: ["dd.adaptive_layout.enabled", "adaptive_layout.ios_models"],
            control: .bilibili
        ),
        LiquidGlassKnownApp(
            name: "Dianping",
            bundleIDs: ["com.dianping.dpscope"],
            expectedKeys: ["enable_home_liquid_tabbar"],
            control: .dianping
        ),
        LiquidGlassKnownApp(
            name: "TikTok",
            bundleIDs: ["com.zhiliaoapp.musically", "com.ss.iphone.ugc.Ame"],
            expectedKeys: ["ttk_tabbar_liquid_glass_enabled"],
            control: .tiktok
        ),
    ]

    private static let fileSizeLimit = 4 * 1024 * 1024
    private static let plistSizeLimit = 8 * 1024 * 1024
    private static let evidenceLimit = 80
    private static let skipDirectories: Set<String> = [
        "caches", "tmp", "httpstorages", "webkit", "logs", "cookies",
        "splashboard", "autosave", "saved application state", "soundboard",
        "cache", ".trash", "snapshots", "containermanager", "cache.db",
    ]
    private static let structuredExtensions: Set<String> = ["plist", "json", "xml", "strings"]
    private static let rawTokens: [String] = [
        "liquidglass", "liquid_glass", "liquid glass", "liquid-glass", "glassgate",
    ]
    private static let keyCharacters = CharacterSet(charactersIn:
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-")

    // MARK: - Entry point

    static func scan(deep: Bool = false, progress: @escaping (String) -> Void) -> LiquidGlassScanReport {
        var errors: [String] = []
        let raw = GXCustomizationAccess.launchApplicationInventory(true)
        let items = raw["applications"] as? [[String: Any]] ?? []
        let ownBundle = Bundle.main.bundleIdentifier ?? ""

        var installedIDs = Set<String>()
        var jobs: [Job] = []
        var seenContainers = Set<String>()
        for item in items {
            guard let identifier = item["identifier"] as? String, !identifier.isEmpty else { continue }
            if let installed = item["installed"] as? NSNumber, !installed.boolValue { continue }
            installedIDs.insert(identifier)
            guard identifier != ownBundle,
                  !identifier.hasPrefix("com.apple."),
                  let rawContainer = item["container"] as? String,
                  let container = canonicalContainer(rawContainer),
                  seenContainers.insert(container).inserted else { continue }
            let appProfile = profile(for: identifier)
            let rawName = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            // Known apps use the localized profile name; LaunchServices often
            // returns the English store name on a Chinese device.
            let name: String
            if let appProfile {
                name = L(appProfile.name)
            } else {
                name = rawName.isEmpty || rawName == identifier ? identifier : rawName
            }
            jobs.append(Job(bundleID: identifier, name: name, version: version(from: item),
                            container: container, profile: appProfile))
        }
        jobs.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if jobs.isEmpty {
            errors.append(L("No readable app containers found."))
        }

        // The third-party adapters resolve their targets through this map, so
        // they never have to enumerate every container room again.
        var registry: [String: String] = [:]
        for job in jobs where job.profile != nil {
            registry[job.bundleID] = job.container
        }
        LiquidGlassControl.register(registry)

        var scannedApps = 0
        var scannedGroups = 0
        var groupCache: [String: GroupScan] = [:]
        var results: [LiquidGlassAppScan] = []
        var controls: [String: LiquidGlassControlState] = [:]
        let total = max(jobs.count, 1)

        // One grant for the Application data root is much cheaper than one
        // hotd0g XPC per app. If the parent grant does not cover the subtree,
        // we release it and fall back to the previous per-container grants.
        var applicationRootLease = GXCustomizationAccess.acquirePath("/private/var/mobile/Containers/Data/Application")
        var applicationRootWorks = false
        if applicationRootLease >= 0, let first = jobs.first, canListLibrary(first.container) {
            applicationRootWorks = true
        }
        if applicationRootLease >= 0 && !applicationRootWorks {
            worse_query_release(applicationRootLease)
            applicationRootLease = -1
        }
        defer { if applicationRootLease >= 0 { worse_query_release(applicationRootLease) } }

        for (index, job) in jobs.enumerated() {
            progress("\(job.name) \(index + 1)/\(total)")
            var evidence: [LiquidGlassEvidence] = []
            var seen = Set<String>()
            var hints = Set<String>()
            let inheritedAccess = applicationRootWorks && canListLibrary(job.container)
            let appHandle: Int64 = inheritedAccess ? -1 : GXCustomizationAccess.acquirePath(job.container)
            if inheritedAccess || appHandle >= 0 {
                scannedApps += 1
                var context = LiquidGlassScanContext()
                // The supported apps have targeted adapter paths. Even a "deep"
                // run keeps them on the fast pass; only unknown apps get the
                // expensive recursive Library/Documents walk.
                if deep && job.profile == nil {
                    scanRoot(job.container, kind: "App", profile: job.profile, context: &context)
                } else {
                    context.fileLimit = job.profile == nil ? 55 : 100
                    context.byteLimit = job.profile == nil ? 12 * 1024 * 1024 : 20 * 1024 * 1024
                    context.entryLimit = job.profile == nil ? 3500 : 5500
                    scanRootFast(job.container, kind: "App", profile: job.profile, context: &context)
                }
                merge(context, evidence: &evidence, seen: &seen, hints: &hints)
                if appHandle >= 0 { worse_query_release(appHandle) }
            } else {
                errors.append("\(job.name): app container access denied")
            }

            if deep && job.profile == nil {
                // App Group containers can hold the same experiment stores. They
                // are mapped to the owning app by LaunchServices and scanned once.
                // The supported write adapters keep their config in the app
                // container, so neither the fast scan nor the adapter path
                // enumerates groups for them.
                let groups = GXCustomizationAccess.applicationGroupContainers(for: job.bundleID)
                for (groupID, groupPath) in groups {
                    if let cached = groupCache[groupPath] {
                        merge(cached, evidence: &evidence, seen: &seen, hints: &hints)
                        continue
                    }
                    let groupHandle = GXCustomizationAccess.acquirePath(groupPath)
                    guard groupHandle >= 0 else { continue }
                    scannedGroups += 1
                    var context = LiquidGlassScanContext()
                    scanRoot(groupPath, kind: "App Group \(groupID)", profile: job.profile, context: &context)
                    let cached = GroupScan(evidence: context.evidence, hints: context.hints)
                    groupCache[groupPath] = cached
                    merge(cached, evidence: &evidence, seen: &seen, hints: &hints)
                    worse_query_release(groupHandle)
                }
            }

            if let profile = job.profile {
                let state = LiquidGlassControl.probe(kind: profile.control,
                                                     bundleID: job.bundleID,
                                                     container: job.container)
                controls[job.bundleID] = state
                if state.enabled {
                    for item in knownEvidence(for: profile.control) {
                        let dedupe = evidenceIdentity(location: item.location, key: item.key)
                        if seen.insert(dedupe).inserted { evidence.append(item) }
                    }
                }
            }

            let known = job.profile != nil
            guard known || !evidence.isEmpty else { continue }
            results.append(LiquidGlassAppScan(
                id: job.bundleID,
                name: job.name,
                bundleID: job.bundleID,
                version: job.version,
                knownProfile: job.profile?.name,
                knownCapable: known,
                controlKind: job.profile?.control,
                evidence: evidence,
                hints: hints.sorted()
            ))
        }

        let detected = results
            .filter { $0.hasEvidence }
            .sorted {
                if $0.knownCapable != $1.knownCapable { return $0.knownCapable && !$1.knownCapable }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        let knownOnly = results
            .filter { $0.knownCapable && !$0.hasEvidence }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let profiled = knownApps.map { app in
            LiquidGlassKnownStatus(
                id: app.name,
                name: app.name,
                bundleIDs: app.bundleIDs,
                installed: app.bundleIDs.contains { installedIDs.contains($0) },
                expectedKeys: app.expectedKeys
            )
        }.sorted {
            if $0.installed != $1.installed { return $0.installed && !$1.installed }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        return LiquidGlassScanReport(
            scannedApps: scannedApps,
            scannedGroups: scannedGroups,
            deepScan: deep,
            detected: detected,
            knownOnly: knownOnly,
            knownProfiles: profiled,
            controls: controls,
            errors: errors
        )
    }

    private struct Job {
        let bundleID: String
        let name: String
        let version: String
        let container: String
        let profile: LiquidGlassKnownApp?
    }

    private struct GroupScan {
        let evidence: [LiquidGlassEvidence]
        let hints: Set<String>
    }

    private static func profile(for bundleID: String) -> LiquidGlassKnownApp? {
        knownApps.first { $0.bundleIDs.contains(bundleID) }
    }

    private static func canonicalContainer(_ raw: String) -> String? {
        var path = raw
        if path.hasPrefix("/var/") { path = "/private" + path }
        let root = "/private/var/mobile/Containers/Data/Application/"
        guard path.hasPrefix(root),
              let last = path.split(separator: "/").last,
              UUID(uuidString: String(last)) != nil else { return nil }
        return path
    }

    /// Cheapest useful probe for a parent-directory grant. Access is enforced at
    /// open/read time, so a successful Library listing proves the grant reaches
    /// the container subtree; otherwise the caller falls back to a per-app lease.
    private static func canListLibrary(_ container: String) -> Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: container + "/Library")) != nil
    }

    private static func version(from item: [String: Any]) -> String {
        guard let generation = item["generation"] as? String else { return "" }
        let parts = generation.components(separatedBy: "|")
        guard parts.count >= 2, !parts[1].isEmpty else { return "" }
        return parts[1]
    }

    private static func merge(_ context: LiquidGlassScanContext,
                              evidence: inout [LiquidGlassEvidence],
                              seen: inout Set<String>,
                              hints: inout Set<String>) {
        for item in context.evidence {
            let dedupe = evidenceIdentity(location: item.location, key: item.key)
            if seen.insert(dedupe).inserted { evidence.append(item) }
        }
        hints.formUnion(context.hints)
    }

    private static func merge(_ cached: GroupScan,
                              evidence: inout [LiquidGlassEvidence],
                              seen: inout Set<String>,
                              hints: inout Set<String>) {
        for item in cached.evidence {
            let dedupe = evidenceIdentity(location: item.location, key: item.key)
            if seen.insert(dedupe).inserted { evidence.append(item) }
        }
        hints.formUnion(cached.hints)
    }

    // MARK: - Directory scanning

    private static func scanRoot(_ root: String, kind: String,
                                 profile: LiquidGlassKnownApp?,
                                 context: inout LiquidGlassScanContext) {
        scanDirectory(root + "/Library", relative: "Library", depth: 1, maxDepth: 6,
                      kind: kind, context: &context)
        scanDirectory(root + "/Documents", relative: "Documents", depth: 1, maxDepth: 2,
                      kind: kind, context: &context)
    }

    /// Fast scan: the stores the supported adapters actually use plus shallow
    /// Preferences/MMKV/Application Support for generic discovery. No App Group
    /// leases and no deep directory walks, which is what made the first version
    /// slow on a phone with dozens of apps.
    private static func scanRootFast(_ root: String, kind: String,
                                     profile: LiquidGlassKnownApp?,
                                     context: inout LiquidGlassScanContext) {
        // Known adapter paths come first so a large Application Support folder
        // can never consume the budget before a supported app's real switches.
        if let control = profile?.control {
            switch control {
            case .wechat:
                // This also discovers the per-account mmexpt directories through
                // the existing special case in scanDirectory.
                scanDirectory(root + "/Library/WechatPrivate", relative: "Library/WechatPrivate",
                              depth: 1, maxDepth: 3, kind: kind, context: &context)
            case .x:
                scanAllFiles(root + "/Documents/com.twitter.TFSFeatureSwitches.config",
                             relative: "Documents/com.twitter.TFSFeatureSwitches.config",
                             kind: kind, depth: 1, maxDepth: 1, context: &context)
            case .xiaohongshu:
                scanAllFiles(root + "/Documents/XYStorageCoreRoot/Infra/storage.infra.configCenter/Files",
                             relative: "Documents/XYStorageCoreRoot/Infra/storage.infra.configCenter/Files",
                             kind: kind, depth: 1, maxDepth: 1, context: &context)
                scanAllFiles(root + "/Documents/XYStorageCoreRoot/Infra/storage.infra.configCenter/KVPairs/specialCharacter",
                             relative: "Documents/XYStorageCoreRoot/Infra/storage.infra.configCenter/KVPairs/specialCharacter",
                             kind: kind, depth: 1, maxDepth: 1, context: &context)
            case .dianping:
                scanAllFiles(root + "/Documents/com.cipstorage.archiver/public/dp_halo_config_storage/com.tumblr.TMDiskCache.",
                             relative: "Documents/com.cipstorage.archiver/public/dp_halo_config_storage/com.tumblr.TMDiskCache.",
                             kind: kind, depth: 1, maxDepth: 1, context: &context)
            default:
                break
            }
        }

        scanDirectory(root + "/Library/Preferences", relative: "Library/Preferences",
                      depth: 1, maxDepth: 1, kind: kind, context: &context)
        scanDirectory(root + "/Library/MMKV", relative: "Library/MMKV",
                      depth: 1, maxDepth: 2, kind: kind, context: &context)
        scanDirectory(root + "/Library/Application Support", relative: "Library/Application Support",
                      depth: 1, maxDepth: 2, kind: kind, context: &context)
        scanDirectory(root + "/Documents", relative: "Documents",
                      depth: 1, maxDepth: 2, kind: kind, context: &context)
    }

    private static func knownEvidence(for control: LiquidGlassControlKind) -> [LiquidGlassEvidence] {
        let item: (String, String, String)
        switch control {
        case .wechat:
            item = ("clicfg_ios26_redesign_enabled", "1", "Library/WechatPrivate/*/mmexpt")
        case .qq:
            item = ("qq_liquid_glass_enabled_key_switch", "1", "Documents/mmkv/*_mmkv.UnitedConfig.storage")
        case .x:
            item = ("ios_liquid_glass_redesign_enabled", "true", "Documents/com.twitter.TFSFeatureSwitches.config/app.featureswitches.4.*")
        case .weibo:
            item = ("p_current_liquidGlass_tab_enable", "true", "Library/Preferences/*_WBAB2Configuration.plist")
        case .taobao:
            item = ("DeprecatedSystemTabV2", "false", "Documents/orange_storage/orange_config_*.json")
        case .xiaohongshu:
            item = ("ios_liquid_glass_enable", "true", "XYStorageCoreRoot · configCenter")
        case .bilibili:
            item = ("dd.adaptive_layout.enabled", "true", "Library/Preferences/dd_core_data.plist")
        case .dianping:
            item = ("enable_home_liquid_tabbar", "true", "Documents/.../Halo_cip_key_newparam")
        case .tiktok:
            item = ("ttk_tabbar_liquid_glass_enabled", "true", "Library/AWEStorage/UnifyStorage.sqlite")
        }
        return [LiquidGlassEvidence(key: item.0, value: item.1, location: item.2, source: "adapter")]
    }

    private static func scanDirectory(_ directory: String, relative: String,
                                      depth: Int, maxDepth: Int,
                                      kind: String,
                                      context: inout LiquidGlassScanContext) {
        guard depth <= maxDepth,
              context.filesRead < context.fileLimit,
              context.bytesRead < context.byteLimit,
              context.entriesVisited < context.entryLimit,
              let entries = try? FileManager.default.contentsOfDirectory(atPath: directory) else { return }
        for entry in entries {
            if context.filesRead >= context.fileLimit || context.bytesRead >= context.byteLimit { break }
            context.entriesVisited += 1
            if context.entriesVisited >= context.entryLimit { break }
            let child = directory + "/" + entry
            var info = stat()
            guard child.withCString({ lstat($0, &info) }) == 0 else { continue }
            let mode = info.st_mode & S_IFMT
            if mode == S_IFLNK { continue }
            let relativePath = relative + "/" + entry
            if mode == S_IFDIR {
                let lower = entry.lowercased()
                if skipDirectories.contains(lower) { continue }
                if lower == "mmexpt" {
                    context.hints.insert("mmexpt")
                    scanExperimentDirectory(child, kind: kind, relative: relativePath, depth: 1, context: &context)
                    continue
                }
                if depth < maxDepth {
                    scanDirectory(child, relative: relativePath, depth: depth + 1, maxDepth: maxDepth,
                                  kind: kind, context: &context)
                }
            } else if mode == S_IFREG {
                let lower = entry.lowercased()
                let ext = (entry as NSString).pathExtension.lowercased()
                let marker = nameMarker(lower)
                guard structuredExtensions.contains(ext) || marker != nil else { continue }
                if let marker { context.hints.insert(marker) }
                scanFile(child, kind: kind, relative: relativePath,
                         parseAsPlist: ext == "plist" || ext == "strings",
                         parseAsJSON: ext == "json", context: &context)
            }
        }
    }

    private static func scanExperimentDirectory(_ directory: String, kind: String,
                                                relative: String, depth: Int,
                                                context: inout LiquidGlassScanContext) {
        guard depth <= 2,
              context.filesRead < context.fileLimit,
              context.bytesRead < context.byteLimit,
              context.entriesVisited < context.entryLimit,
              let entries = try? FileManager.default.contentsOfDirectory(atPath: directory) else { return }
        for entry in entries {
            if context.filesRead >= context.fileLimit || context.bytesRead >= context.byteLimit { break }
            context.entriesVisited += 1
            if context.entriesVisited >= context.entryLimit { break }
            let child = directory + "/" + entry
            var info = stat()
            guard child.withCString({ lstat($0, &info) }) == 0 else { continue }
            let mode = info.st_mode & S_IFMT
            if mode == S_IFLNK { continue }
            let relativePath = relative + "/" + entry
            if mode == S_IFDIR {
                if depth < 2 {
                    scanExperimentDirectory(child, kind: kind, relative: relativePath,
                                            depth: depth + 1, context: &context)
                }
            } else if mode == S_IFREG {
                let ext = (entry as NSString).pathExtension.lowercased()
                scanFile(child, kind: kind, relative: relativePath,
                         parseAsPlist: ext == "plist" || ext == "strings",
                         parseAsJSON: ext == "json", context: &context)
            }
        }
    }

    /// Read every regular file under a known adapter directory. These stores
    /// (TFS feature switches, XHS configCenter, Dianping Halo) use extension-less
    /// names and deep paths that the generic walk would never guess.
    private static func scanAllFiles(_ directory: String, relative: String,
                                     kind: String, depth: Int, maxDepth: Int,
                                     context: inout LiquidGlassScanContext) {
        guard depth <= maxDepth,
              context.filesRead < context.fileLimit,
              context.bytesRead < context.byteLimit,
              context.entriesVisited < context.entryLimit,
              let entries = try? FileManager.default.contentsOfDirectory(atPath: directory) else { return }
        for entry in entries {
            if context.filesRead >= context.fileLimit || context.bytesRead >= context.byteLimit { break }
            context.entriesVisited += 1
            if context.entriesVisited >= context.entryLimit { break }
            let child = directory + "/" + entry
            var info = stat()
            guard child.withCString({ lstat($0, &info) }) == 0 else { continue }
            let mode = info.st_mode & S_IFMT
            if mode == S_IFLNK { continue }
            let relativePath = relative + "/" + entry
            if mode == S_IFDIR {
                if depth < maxDepth {
                    scanAllFiles(child, relative: relativePath, kind: kind,
                                 depth: depth + 1, maxDepth: maxDepth, context: &context)
                }
            } else if mode == S_IFREG {
                let ext = (entry as NSString).pathExtension.lowercased()
                scanFile(child, kind: kind, relative: relativePath,
                         parseAsPlist: ext == "plist" || ext == "strings",
                         parseAsJSON: ext == "json", context: &context)
            }
        }
    }

    private static func nameMarker(_ lower: String) -> String? {
        if lower.contains("liquid") || lower.contains("glass") { return "name: liquid/glass" }
        if lower.contains("mmkv") { return "MMKV" }
        if lower.contains("mmexpt") { return "mmexpt" }
        if lower.contains("experiment") || lower.contains("expt") { return "experiment" }
        if lower.contains("gray") || lower.contains("rollout") { return "gray/rollout" }
        if lower.contains("twitterarchive") { return "Twitter archive" }
        return nil
    }

    // MARK: - File inspection

    private static func scanFile(_ path: String, kind: String, relative: String,
                                 parseAsPlist: Bool, parseAsJSON: Bool,
                                 context: inout LiquidGlassScanContext) {
        guard context.filesRead < context.fileLimit,
              context.bytesRead < context.byteLimit else { return }
        var info = stat()
        guard path.withCString({ lstat($0, &info) }) == 0,
              (info.st_mode & S_IFMT) == S_IFREG else { return }
        let size = Int(info.st_size)
        let limit = parseAsPlist ? plistSizeLimit : fileSizeLimit
        guard size > 0, size <= limit else { return }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return }
        context.filesRead += 1
        context.bytesRead += data.count
        let location = kind + "/" + relative
        if parseAsPlist {
            inspectPlist(data, location: location, context: &context)
        } else if parseAsJSON {
            inspectJSON(data, location: location, context: &context)
        }
        // Also scan raw bytes: NSKeyedArchiver stores keys in object arrays,
        // and MMKV/experiment stores are not plists.
        rawScan(data, location: location, context: &context)
    }

    private static func inspectPlist(_ data: Data, location: String,
                                     context: inout LiquidGlassScanContext) {
        guard let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) else { return }
        var visited = 0
        flatten(object, path: "", location: location, context: &context, visited: &visited)
    }

    private static func inspectJSON(_ data: Data, location: String,
                                    context: inout LiquidGlassScanContext) {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: []) else { return }
        var visited = 0
        flatten(object, path: "", location: location, context: &context, visited: &visited)
    }

    private static func flatten(_ value: Any, path: String, location: String,
                                context: inout LiquidGlassScanContext, visited: inout Int) {
        guard visited < 1500, context.evidence.count < evidenceLimit else { return }
        visited += 1
        if let dictionary = value as? [String: Any] {
            for (key, child) in dictionary {
                guard context.evidence.count < evidenceLimit else { return }
                let keyPath = path.isEmpty ? key : path + "." + key
                if isLiquidGlassKey(key) {
                    addEvidence(key: keyPath, value: displayValue(child), location: location,
                                source: "plist/json", context: &context)
                }
                flatten(child, path: keyPath, location: location, context: &context, visited: &visited)
            }
        } else if let array = value as? [Any] {
            for (index, child) in array.enumerated() {
                guard context.evidence.count < evidenceLimit else { return }
                flatten(child, path: path + "[\(index)]", location: location, context: &context, visited: &visited)
            }
        }
    }

    private static func rawScan(_ data: Data, location: String,
                                context: inout LiquidGlassScanContext) {
        guard context.evidence.count < evidenceLimit else { return }
        var texts: [String] = []
        if let text = String(data: data, encoding: .isoLatin1) { texts.append(text) }
        if data.contains(0) {
            if let text = String(data: data, encoding: .utf16LittleEndian) { texts.append(text) }
            if let text = String(data: data, encoding: .utf16BigEndian) { texts.append(text) }
        }
        for text in texts {
            guard context.evidence.count < evidenceLimit else { break }
            let lower = text.lowercased()
            guard rawTokens.contains(where: { lower.contains($0) }) else { continue }
            var found: [String] = []
            var seen = Set<String>()
            for candidate in text.components(separatedBy: keyCharacters.inverted) {
                guard candidate.count >= 4, candidate.count <= 120,
                      isLiquidGlassKey(candidate), seen.insert(candidate).inserted else { continue }
                found.append(candidate)
                if found.count >= 20 { break }
            }
            if found.isEmpty {
                for token in rawTokens where lower.contains(token) {
                    if seen.insert(token).inserted { found.append(token) }
                }
            }
            for key in found {
                addEvidence(key: key, value: "—", location: location, source: "raw", context: &context)
                if context.evidence.count >= evidenceLimit { break }
            }
        }
    }

    private static func isLiquidGlassKey(_ raw: String) -> Bool {
        let normalized = raw.lowercased().filter { $0.isLetter || $0.isNumber }
        if normalized.contains("liquidglass") { return true }
        if normalized == "glassgate" || normalized.hasSuffix("glassgate") { return true }
        return false
    }

    private static func addEvidence(key: String, value: String, location: String,
                                    source: String, context: inout LiquidGlassScanContext) {
        guard context.evidence.count < evidenceLimit else { return }
        let dedupe = evidenceIdentity(location: location, key: key)
        guard context.seenEvidence.insert(dedupe).inserted else { return }
        context.evidence.append(LiquidGlassEvidence(key: key, value: value, location: location, source: source))
    }

    private static func evidenceIdentity(location: String, key: String) -> String {
        let last = key.split(separator: ".").last.map(String.init) ?? key
        return location + "|" + last.lowercased()
    }

    private static func displayValue(_ value: Any) -> String {
        if let bool = value as? Bool { return bool ? "true" : "false" }
        if let number = value as? NSNumber { return number.stringValue }
        if let string = value as? String { return String(string.prefix(160)) }
        if let data = value as? Data { return "<\(data.count) bytes>" }
        if let array = value as? [Any] { return "[\(array.count) items]" }
        if let dictionary = value as? [String: Any] { return "{\(dictionary.count) keys}" }
        return String(describing: value).prefix(160).description
    }
}
