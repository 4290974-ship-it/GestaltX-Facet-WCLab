// SPDX-License-Identifier: GPL-3.0-only
//
//  StatusBarStore.swift
//  Status bar overrides via hotd0g.
//
//  SpringBoard reads /var/mobile/Library/SpringBoard/statusBarOverrides directly
//  (it is not a cfprefs domain), so unlike the SpringBoard preference keys this
//  can be written through the same hotd0g Library lease the Wallet cards use, and
//  it actually takes effect after a respring.
//

import Foundation
import Combine

enum StatusBarStoreError: LocalizedError {
    case lease(String)
    case io(String)
    case validation(String)

    var errorDescription: String? {
        switch self {
        case .lease(let s): return L("Could not obtain access: ") + s
        case .io(let s): return L("Read/write failed: ") + s
        case .validation(let s): return s
        }
    }
}

/// The user-facing override set. Each `…On` flag gates its value.
struct StatusBarConfig: Equatable, Codable {
    var carrierOn = false
    var carrier = ""
    var carrierBadgeOn = false
    var carrierBadge = ""
    // Names and labels currently shown by iOS. They are written back whenever
    // an entry is created without an explicit override for that field, so an
    // iOS 27 bars/type/label-only change does not blank the SIM's operator name.
    // They can come from the live system, a previous archive, or the user's
    // "Current display" fields.
    var baseCarrier = ""
    var baseCarrierBadge = ""
    var baseSecondaryCarrier = ""
    var baseSecondaryCarrierBadge = ""
    var cellularType = 10
    var secondaryCarrierOn = false
    var secondaryCarrier = ""
    var secondaryCarrierBadgeOn = false
    var secondaryCarrierBadge = ""
    var timeOn = false
    var time = ""
    var batteryOn = false
    var battery = 100
    var gsmOn = false
    var gsmBars = 4
    var secondaryGsmOn = false
    var secondaryGsmBars = 4
    var wifiOn = false
    var wifiBars = 3
    var breadcrumbOn = false
    var breadcrumb = ""
    var hideVPN = false
    var hideLocation = false
    var hideRotationLock = false
    var hideAlarm = false
    var hideRingerSilence = false
    var hideQuietMode = false
    var hideBluetooth = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        carrierOn = try c.decodeIfPresent(Bool.self, forKey: .carrierOn) ?? false
        carrier = try c.decodeIfPresent(String.self, forKey: .carrier) ?? ""
        carrierBadgeOn = try c.decodeIfPresent(Bool.self, forKey: .carrierBadgeOn) ?? false
        carrierBadge = try c.decodeIfPresent(String.self, forKey: .carrierBadge) ?? ""
        baseCarrier = try c.decodeIfPresent(String.self, forKey: .baseCarrier) ?? ""
        baseCarrierBadge = try c.decodeIfPresent(String.self, forKey: .baseCarrierBadge) ?? ""
        baseSecondaryCarrier = try c.decodeIfPresent(String.self, forKey: .baseSecondaryCarrier) ?? ""
        baseSecondaryCarrierBadge = try c.decodeIfPresent(String.self, forKey: .baseSecondaryCarrierBadge) ?? ""
        cellularType = try c.decodeIfPresent(Int.self, forKey: .cellularType) ?? 10
        secondaryCarrierOn = try c.decodeIfPresent(Bool.self, forKey: .secondaryCarrierOn) ?? false
        secondaryCarrier = try c.decodeIfPresent(String.self, forKey: .secondaryCarrier) ?? ""
        secondaryCarrierBadgeOn = try c.decodeIfPresent(Bool.self, forKey: .secondaryCarrierBadgeOn) ?? false
        secondaryCarrierBadge = try c.decodeIfPresent(String.self, forKey: .secondaryCarrierBadge) ?? ""
        timeOn = try c.decodeIfPresent(Bool.self, forKey: .timeOn) ?? false
        time = try c.decodeIfPresent(String.self, forKey: .time) ?? ""
        batteryOn = try c.decodeIfPresent(Bool.self, forKey: .batteryOn) ?? false
        battery = try c.decodeIfPresent(Int.self, forKey: .battery) ?? 100
        gsmOn = try c.decodeIfPresent(Bool.self, forKey: .gsmOn) ?? false
        gsmBars = try c.decodeIfPresent(Int.self, forKey: .gsmBars) ?? 4
        secondaryGsmOn = try c.decodeIfPresent(Bool.self, forKey: .secondaryGsmOn) ?? false
        secondaryGsmBars = try c.decodeIfPresent(Int.self, forKey: .secondaryGsmBars) ?? 4
        wifiOn = try c.decodeIfPresent(Bool.self, forKey: .wifiOn) ?? false
        wifiBars = try c.decodeIfPresent(Int.self, forKey: .wifiBars) ?? 3
        breadcrumbOn = try c.decodeIfPresent(Bool.self, forKey: .breadcrumbOn) ?? false
        breadcrumb = try c.decodeIfPresent(String.self, forKey: .breadcrumb) ?? ""
        hideVPN = try c.decodeIfPresent(Bool.self, forKey: .hideVPN) ?? false
        hideLocation = try c.decodeIfPresent(Bool.self, forKey: .hideLocation) ?? false
        hideRotationLock = try c.decodeIfPresent(Bool.self, forKey: .hideRotationLock) ?? false
        hideAlarm = try c.decodeIfPresent(Bool.self, forKey: .hideAlarm) ?? false
        hideRingerSilence = try c.decodeIfPresent(Bool.self, forKey: .hideRingerSilence) ?? false
        hideQuietMode = try c.decodeIfPresent(Bool.self, forKey: .hideQuietMode) ?? false
        hideBluetooth = try c.decodeIfPresent(Bool.self, forKey: .hideBluetooth) ?? false
    }

    var isEmpty: Bool { self == StatusBarConfig() }

    var hasHiddenIcons: Bool {
        hideVPN || hideLocation || hideRotationLock || hideAlarm || hideRingerSilence || hideQuietMode || hideBluetooth
    }

    var hasCarrierName: Bool {
        (carrierOn && Self.nonEmpty(carrier) != nil)
            || (secondaryCarrierOn && Self.nonEmpty(secondaryCarrier) != nil)
    }

    /// Trimmed, non-empty text. Whitespace-only overrides behave like an empty
    /// override (a deliberate hide) instead of writing an invisible name.
    static func nonEmpty(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var hasPrimaryEntry: Bool {
        (carrierOn && Self.nonEmpty(carrier) != nil) || gsmOn || carrierBadgeOn
    }

    var hasSecondaryEntry: Bool {
        (secondaryCarrierOn && Self.nonEmpty(secondaryCarrier) != nil)
            || secondaryGsmOn || secondaryCarrierBadgeOn
    }

    /// The value that will be written into the entry. An explicit override wins
    /// (an empty override means "hide"); otherwise the preserved current value
    /// is used. nil means no value is known and writing an entry would blank it.
    var primaryEntryName: String? {
        carrierOn ? Self.nonEmpty(carrier) : Self.nonEmpty(baseCarrier)
    }

    var primaryEntryBadge: String? {
        carrierBadgeOn ? Self.nonEmpty(carrierBadge) : Self.nonEmpty(baseCarrierBadge)
    }

    var secondaryEntryName: String? {
        secondaryCarrierOn ? Self.nonEmpty(secondaryCarrier) : Self.nonEmpty(baseSecondaryCarrier)
    }

    var secondaryEntryBadge: String? {
        secondaryCarrierBadgeOn ? Self.nonEmpty(secondaryCarrierBadge) : Self.nonEmpty(baseSecondaryCarrierBadge)
    }

    var hasAnyArchiveOverride: Bool {
        hasPrimaryEntry
            || hasSecondaryEntry
            || (timeOn && !time.isEmpty)
            || batteryOn
            || wifiOn
            || (breadcrumbOn && !breadcrumb.isEmpty)
            || hasHiddenIcons
    }

    /// Only undo a previously applied override. Incomplete text fields must still
    /// go through validation instead of triggering a restore.
    func removesLastOverride(from previous: StatusBarConfig) -> Bool {
        previous.hasAnyArchiveOverride && !hasAnyArchiveOverride
            && !carrierOn && !secondaryCarrierOn && !carrierBadgeOn && !secondaryCarrierBadgeOn
            && !timeOn && !breadcrumbOn
    }

    func toNative() -> FacetStatusBarConfig {
        var c = FacetStatusBarConfig()
        c.overrideCarrier = carrierOn ? 1 : 0
        c.overrideSecondaryCarrier = secondaryCarrierOn ? 1 : 0
        c.overrideCarrierBadge = carrierBadgeOn ? 1 : 0
        c.overrideSecondaryCarrierBadge = secondaryCarrierBadgeOn ? 1 : 0
        c.overrideTime = timeOn ? 1 : 0
        c.overrideBattery = batteryOn ? 1 : 0
        c.batteryCapacity = Int32(battery)
        c.overrideGSMBars = gsmOn ? 1 : 0
        c.gsmBars = Int32(gsmBars)
        c.overrideSecondaryGSMBars = secondaryGsmOn ? 1 : 0
        c.secondaryGsmBars = Int32(secondaryGsmBars)
        c.overrideWiFiBars = wifiOn ? 1 : 0
        c.wifiBars = Int32(wifiBars)
        c.overrideBreadcrumb = breadcrumbOn ? 1 : 0
        setCString(carrier, into: &c.carrier)
        setCString(secondaryCarrier, into: &c.secondaryCarrier)
        setCString(carrierBadge, into: &c.carrierBadge)
        setCString(secondaryCarrierBadge, into: &c.secondaryCarrierBadge)
        setCString(time, into: &c.timeText)
        setCString(breadcrumb, into: &c.breadcrumb)
        return c
    }
}

/// Copies a Swift string into a fixed C char array tuple, truncating to fit.
private func setCString<T>(_ s: String, into dest: inout T) {
    withUnsafeMutableBytes(of: &dest) { raw in
        guard let base = raw.baseAddress else { return }
        let cap = raw.count
        memset(base, 0, cap)
        let bytes = Array(s.utf8.prefix(cap - 1))
        bytes.withUnsafeBytes { src in
            if let s = src.baseAddress { memcpy(base, s, bytes.count) }
        }
    }
}

final class StatusBarStore {
    static let shared = StatusBarStore()

    private let fm = FileManager.default
    private let file = "/private/var/mobile/Library/SpringBoard/statusBarOverrides"
    private let archiveFile = StatusBarArchive.path

    /// iOS 27+ reads StatusBarOverrides.archive instead of the classic struct.
    var usesArchive: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
    }
    let accessMethod = "hotd0g · AirBeep shim"

    private let inPlaceDir = "/private/var/mobile/Library/SpringBoard/.facet-statusbar"
    private var inPlaceBackupPath: String { inPlaceDir + "/statusBarOverrides.orig" }
    private var inPlaceArchiveBackupPath: String { inPlaceDir + "/StatusBarOverrides.archive.orig" }
    fileprivate var inPlaceConfigPath: String { inPlaceDir + "/statusBar-config.json" }

    private var legacyBackupURL: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Facet/StatusBarBackup/statusBarOverrides")
    }

    private var legacyArchiveBackupURL: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Facet/StatusBarBackup/StatusBarOverrides.archive")
    }

    fileprivate func migrateLegacyIfNeeded() {
        if fm.fileExists(atPath: legacyBackupURL.path),
           let data = try? Data(contentsOf: legacyBackupURL) {
            if !Hotd0g.fileExists(inPlaceBackupPath) {
                try? Hotd0g.ensureDirectory(inPlaceDir)
                try? Hotd0g.writeCreating(inPlaceBackupPath, data)
            }
            if Hotd0g.fileExists(inPlaceBackupPath) {
                try? fm.removeItem(at: legacyBackupURL)
            }
        }
        if fm.fileExists(atPath: legacyArchiveBackupURL.path),
           let data = try? Data(contentsOf: legacyArchiveBackupURL) {
            if !Hotd0g.fileExists(inPlaceArchiveBackupPath) {
                try? Hotd0g.ensureDirectory(inPlaceDir)
                try? Hotd0g.writeCreating(inPlaceArchiveBackupPath, data)
            }
            if Hotd0g.fileExists(inPlaceArchiveBackupPath) {
                try? fm.removeItem(at: legacyArchiveBackupURL)
            }
        }
        let legacyCfg = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Facet/statusBar-config.json")
        if fm.fileExists(atPath: legacyCfg.path),
           let data = try? Data(contentsOf: legacyCfg) {
            if !Hotd0g.fileExists(inPlaceConfigPath) {
                try? Hotd0g.ensureDirectory(inPlaceDir)
                try? Hotd0g.writeCreating(inPlaceConfigPath, data)
            }
            if Hotd0g.fileExists(inPlaceConfigPath) {
                try? fm.removeItem(at: legacyCfg)
            }
        }
    }

    var hasBackup: Bool {
        migrateLegacyIfNeeded()
        let bakPath = usesArchive ? inPlaceArchiveBackupPath : inPlaceBackupPath
        let livePath = usesArchive ? archiveFile : file
        return Hotd0g.fileExists(bakPath) || Hotd0g.fileExists(livePath)
    }

    var backupDate: Date? {
        migrateLegacyIfNeeded()
        let bakPath = usesArchive ? inPlaceArchiveBackupPath : inPlaceBackupPath
        let livePath = usesArchive ? archiveFile : file
        return Hotd0g.modificationDate(bakPath) ?? Hotd0g.modificationDate(livePath)
    }

    /// Snapshots the current override file (in-place in SpringBoard/.facet-statusbar) before writes.
    private func backupOriginalIfNeeded(_ log: (String) -> Void) throws {
        migrateLegacyIfNeeded()
        try Hotd0g.ensureDirectory(inPlaceDir)
        if !Hotd0g.fileExists(inPlaceBackupPath) {
            if let data = try Hotd0g.readOptional(file) {
                try Hotd0g.writeCreating(inPlaceBackupPath, data)
                log("backed up original statusBarOverrides (\(data.count)B)")
            } else {
                try Hotd0g.writeCreating(inPlaceBackupPath, Data())
                log("no original statusBarOverrides; recorded empty backup")
            }
        } else {
            // Touch backup timestamp on each operation while preserving original payload
            if let orig = try? Hotd0g.readOptional(inPlaceBackupPath) {
                try? Hotd0g.writeCreating(inPlaceBackupPath, orig)
            }
        }
        if !Hotd0g.fileExists(inPlaceArchiveBackupPath) {
            if let data = try Hotd0g.readOptional(archiveFile) {
                try Hotd0g.writeCreating(inPlaceArchiveBackupPath, data)
                log("backed up original StatusBarOverrides.archive (\(data.count)B)")
            } else {
                try Hotd0g.writeCreating(inPlaceArchiveBackupPath, Data())
                log("no original StatusBarOverrides.archive; recorded empty backup")
            }
        } else {
            if let orig = try? Hotd0g.readOptional(inPlaceArchiveBackupPath) {
                try? Hotd0g.writeCreating(inPlaceArchiveBackupPath, orig)
            }
        }
    }

    private static func clean(_ value: String?) -> String? {
        guard let value else { return nil }
        return StatusBarConfig.nonEmpty(value)
    }

    /// Applies the override and returns the resolved config. On iOS 27+ the
    /// returned value carries the carrier names/labels that were written back
    /// (read from the live system, recovered from the previous archive, or
    /// entered under "Current display"), so the model can persist them.
    @discardableResult
    func apply(_ config: StatusBarConfig, log: (String) -> Void) throws -> StatusBarConfig {
        try backupOriginalIfNeeded(log)

        if usesArchive {
            guard config.hasAnyArchiveOverride else {
                throw StatusBarStoreError.io(L("Enable at least one status bar override before applying."))
            }
            var resolved = config

            // 1. Recover names/labels that a previous version wrote as custom
            // overrides. This keeps existing users' entries from blanking when
            // they switch to a bars/type-only configuration.
            if resolved.baseCarrier.isEmpty || resolved.baseSecondaryCarrier.isEmpty
                || resolved.baseCarrierBadge.isEmpty || resolved.baseSecondaryCarrierBadge.isEmpty {
                if let archive = try? Hotd0g.readOptional(archiveFile),
                   let names = StatusBarArchive.carrierNames(from: archive) {
                    if resolved.baseCarrier.isEmpty, let value = Self.clean(names.primary) {
                        resolved.baseCarrier = value
                    }
                    if resolved.baseSecondaryCarrier.isEmpty, let value = Self.clean(names.secondary) {
                        resolved.baseSecondaryCarrier = value
                    }
                    if let badges = StatusBarArchive.cellularBadges(from: archive) {
                        if resolved.baseCarrierBadge.isEmpty, let value = Self.clean(badges.primary) {
                            resolved.baseCarrierBadge = value
                        }
                        if resolved.baseSecondaryCarrierBadge.isEmpty, let value = Self.clean(badges.secondary) {
                            resolved.baseSecondaryCarrierBadge = value
                        }
                    }
                }
            }

            // 2. Ask the system for the names/labels it is showing right now.
            // The private telephony APIs can be denied to a sandboxed app; an
            // empty snapshot simply leaves the values above/manual fields in place.
            let live = GXLiveCarrierInfo.snapshot(withTimeout: 2.8)
            let livePrimary = Self.clean(live["primaryName"] as? String)
            let livePrimaryLabel = Self.clean(live["primaryLabel"] as? String)
            let liveSecondary = Self.clean(live["secondaryName"] as? String)
            let liveSecondaryLabel = Self.clean(live["secondaryLabel"] as? String)
            // Never overwrite values the user entered by hand (or recovered from
            // an older archive) with a live read whose SIM mapping could be
            // wrong. The explicit "Read current display" button does overwrite.
            if resolved.baseCarrier.isEmpty, let value = livePrimary { resolved.baseCarrier = value }
            if resolved.baseCarrierBadge.isEmpty, let value = livePrimaryLabel { resolved.baseCarrierBadge = value }
            if resolved.baseSecondaryCarrier.isEmpty, let value = liveSecondary { resolved.baseSecondaryCarrier = value }
            if resolved.baseSecondaryCarrierBadge.isEmpty, let value = liveSecondaryLabel {
                resolved.baseSecondaryCarrierBadge = value
            }
            let liveSimCount = (live["simCount"] as? NSNumber)?.intValue ?? 0
            let liveSource = (live["source"] as? String) ?? "none"
            let liveNotes = (live["notes"] as? String) ?? ""
            if livePrimary != nil || liveSecondary != nil
                || livePrimaryLabel != nil || liveSecondaryLabel != nil {
                log("live carrier info [\(liveSource), sims=\(liveSimCount)]: primary=\(livePrimary ?? "-")/\(livePrimaryLabel ?? "-") secondary=\(liveSecondary ?? "-")/\(liveSecondaryLabel ?? "-")")
            } else {
                log("live carrier info unavailable [\(liveSource)]\(liveNotes.isEmpty ? "" : ": \(liveNotes)")")
            }

            // 3. If an explicit override is the only source we have, remember it
            // as the current name. Turning the override off later must not
            // silently erase the name.
            if resolved.baseCarrier.isEmpty, resolved.carrierOn {
                resolved.baseCarrier = Self.clean(resolved.carrier) ?? ""
            }
            if resolved.baseCarrierBadge.isEmpty, resolved.carrierBadgeOn {
                resolved.baseCarrierBadge = Self.clean(resolved.carrierBadge) ?? ""
            }
            if resolved.baseSecondaryCarrier.isEmpty, resolved.secondaryCarrierOn {
                resolved.baseSecondaryCarrier = Self.clean(resolved.secondaryCarrier) ?? ""
            }
            if resolved.baseSecondaryCarrierBadge.isEmpty, resolved.secondaryCarrierBadgeOn {
                resolved.baseSecondaryCarrierBadge = Self.clean(resolved.secondaryCarrierBadge) ?? ""
            }

            // 4. Refuse to replace a SIM's whole entry when a name would be
            // blanked because we have no value for it. When both SIM entries are
            // overridden, a missing label would blank the line label too, so
            // require those as well. An explicit override with empty text
            // remains an intentional hide.
            var missing: [String] = []
            if resolved.hasPrimaryEntry {
                if resolved.primaryEntryName == nil && !resolved.carrierOn {
                    missing.append(L("Primary carrier name"))
                }
                if resolved.primaryEntryBadge == nil && !resolved.carrierBadgeOn,
                   resolved.hasSecondaryEntry {
                    missing.append(L("Primary SIM label"))
                }
            }
            if resolved.hasSecondaryEntry {
                if resolved.secondaryEntryName == nil && !resolved.secondaryCarrierOn {
                    missing.append(L("Secondary carrier name"))
                }
                if resolved.secondaryEntryBadge == nil && !resolved.secondaryCarrierBadgeOn {
                    missing.append(L("Secondary SIM label"))
                }
            }
            if !missing.isEmpty {
                let fields = ListFormatter.localizedString(byJoining: missing)
                throw StatusBarStoreError.validation(
                    L("Fill in these fields under Current display before applying: ") + fields
                )
            }

            guard let data = StatusBarArchive.data(from: resolved) else {
                throw StatusBarStoreError.io(L("could not build StatusBarOverrides.archive"))
            }
            if let problem = StatusBarArchive.validateForSystem(data) {
                throw StatusBarStoreError.io("StatusBarOverrides.archive preflight blocked write: \(problem)")
            }
            try Hotd0g.writeVerified(archiveFile, data, creating: true)
            log("wrote + verified StatusBarOverrides.archive (\(data.count)B)")
            return resolved
        }

        let data = FacetStatusBarOverrideData(config.toNative())
        guard data.count == FacetStatusBarOverrideDataSize(),
              (FacetStatusBarDescribe(data)["valid"] as? Bool) == true else {
            throw StatusBarStoreError.io("statusBarOverrides struct size validation failed")
        }
        try Hotd0g.writeVerified(file, data, creating: true)
        log("wrote + verified statusBarOverrides (\(data.count)B)")
        return config
    }

    func restore(log: (String) -> Void) throws {
        // Stock iOS has neither statusBarOverrides nor StatusBarOverrides.archive.
        // Removing both directly avoids writing back a stale/modified backup
        // captured after a reinstall or bundle-ID change.
        try Hotd0g.remove(file)
        log("removed statusBarOverrides")
        try Hotd0g.remove(archiveFile)
        log("removed StatusBarOverrides.archive (reboot required; do not respring)")

        let activePath = usesArchive ? archiveFile : file
        if try Hotd0g.readOptional(activePath) != nil {
            let name = usesArchive ? "StatusBarOverrides.archive" : "statusBarOverrides"
            throw StatusBarStoreError.io(L("verification failed: ") + name)
        }
        try? Hotd0g.remove(inPlaceBackupPath)
        try? Hotd0g.remove(inPlaceArchiveBackupPath)
    }

    /// Match full restore without touching the inactive format or replaying stale backups.
    func restoreActiveOverride(log: (String) -> Void) throws {
        let destination = usesArchive ? archiveFile : file
        let name = (destination as NSString).lastPathComponent
        try Hotd0g.remove(destination)
        guard try Hotd0g.readOptional(destination) == nil else {
            throw StatusBarStoreError.io(L("verification failed: ") + name)
        }
        try? Hotd0g.remove(usesArchive ? inPlaceArchiveBackupPath : inPlaceBackupPath)
        log("removed and verified \(name)")
    }

    func diagnostics() -> String {
        var lines: [String] = ["signing: " + Hotd0g.signingSummary()]
        lines.append("connect: " + (Hotd0g.connect() ? "ok" : "failed"))
        lines.append("route: \(usesArchive ? "StatusBarOverrides.archive (iOS 27+)" : "classic struct")")
        do {
            let current = try Hotd0g.readOptional(file)
            lines.append("statusBarOverrides: \(current.map { "\($0.count)B" } ?? "absent") (struct \(FacetStatusBarOverrideDataSize())B)")
        } catch {
            lines.append("statusBarOverrides: read failed (\(error.localizedDescription))")
        }
        do {
            let archive = try Hotd0g.readOptional(archiveFile)
            if let archive {
                let summary: String
                if let names = StatusBarArchive.carrierNames(from: archive) {
                    var parts = ["carrier=\(names.primary ?? "-")/\(names.secondary ?? "-")"]
                    if let badges = StatusBarArchive.cellularBadges(from: archive),
                       badges.primary != nil || badges.secondary != nil {
                        parts.append("badge=\(badges.primary ?? "-")/\(badges.secondary ?? "-")")
                    }
                    summary = parts.joined(separator: " ")
                } else {
                    summary = "carrier decode failed"
                }
                lines.append("StatusBarOverrides.archive: \(archive.count)B \(summary)")
            } else {
                lines.append("StatusBarOverrides.archive: absent")
            }
        } catch {
            lines.append("StatusBarOverrides.archive: read failed (\(error.localizedDescription))")
        }
        lines.append("backup: \(hasBackup)")
        return lines.joined(separator: "\n")
    }
}

@MainActor
final class StatusBarModel: ObservableObject {
    @Published var config = StatusBarConfig()
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?
    @Published var diagnostics = ""
    /// Result of the explicit "Read current display" probe; shown inline under
    /// the preserved name/label fields.
    @Published var readStatus = ""
    /// Controls whether the alert offers NeoSpring respring.
    /// Must stay false after an iOS 27+ restore (respringing causes SpringBoard
    /// to write systemstatusd's cached override back to disk).
    @Published var offerRespring = false

    private var applied = StatusBarConfig()
    @Published private(set) var presets: [StatusPreset] = []
    @Published private(set) var presetError: String?

    private var presetsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Facet/status-presets.json")
    }

    /// Publish only after the atomic save. A corrupt existing file must not
    /// silently become an empty preset list on the next edit.
    func replacePresets(_ values: [StatusPreset]) throws {
        guard presetError == nil else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let checked = try PortableSettings.validated(values, archive: usesArchive)
        let data = try JSONEncoder().encode(checked)
        guard data.count <= PortableSettings.byteLimit else {
            throw CocoaError(.fileWriteOutOfSpace)
        }
        try FileManager.default.createDirectory(at: presetsURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: presetsURL, options: .atomic)
        presets = checked
    }

    /// Persisted in-place under `/private/var/mobile/Library/SpringBoard/.facet-statusbar`
    /// so it survives both immediate respring and Facet uninstall/reinstall.
    private var inPlaceConfigPath: String {
        StatusBarStore.shared.inPlaceConfigPath
    }

    private func loadConfig() -> StatusBarConfig? {
        StatusBarStore.shared.migrateLegacyIfNeeded()
        guard let data = (try? Hotd0g.readOptional(inPlaceConfigPath)) ?? nil,
              let saved = try? JSONDecoder().decode(StatusBarConfig.self, from: data) else { return nil }
        return saved
    }

    private func saveConfig(_ config: StatusBarConfig) {
        let dir = (inPlaceConfigPath as NSString).deletingLastPathComponent
        try? Hotd0g.ensureDirectory(dir)
        if let data = try? JSONEncoder().encode(config) {
            try? Hotd0g.writeCreating(inPlaceConfigPath, data)
        }
    }

    var accessMethod: String { StatusBarStore.shared.accessMethod }
    var usesArchive: Bool { StatusBarStore.shared.usesArchive }
    var hasBackup: Bool { StatusBarStore.shared.hasBackup }
    var backupDate: Date? { StatusBarStore.shared.backupDate }

    // Saved preferences can outlive the archive or come from a previous encoder.
    var canApply: Bool {
        if usesArchive {
            // Editing only the "Current display" fields is not an override;
            // keep Apply off until a real toggle is on. Turning off the last
            // override must still be allowed so it can restore the original.
            if !config.hasAnyArchiveOverride { return applied.hasAnyArchiveOverride }
            return config != applied || config.hasCarrierName
        }
        return config != applied
    }

    init() {
        do {
            if let data = try StoredFile.readIfPresent(presetsURL) {
                let saved = try JSONDecoder().decode([StatusPreset].self, from: data)
                presets = try PortableSettings.validated(saved, archive: usesArchive)
            }
        } catch {
            presetError = error.localizedDescription
        }
        if let saved = loadConfig() {
            config = saved
            applied = saved
        }
    }

    func apply() async {
        guard !busy else { return }
        let desired = config
        let restoringLast = desired.removesLastOverride(from: applied)
        busy = true
        busyTitle = restoringLast ? L("Restoring…") : L("Applying changes…")
        log = []
        let collector = LineCollector()
        let result: Result<StatusBarConfig, Error> = await Task.detached(priority: .userInitiated) {
            do {
                let store = StatusBarStore.shared
                if restoringLast {
                    try store.restoreActiveOverride(log: { collector.add($0) })
                    return .success(desired)
                } else {
                    return .success(try store.apply(desired, log: { collector.add($0) }))
                }
            } catch {
                collector.add("[Err] \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success(let resolved):
            // Keep the names/labels that were actually written back (they may
            // have been read from the system or recovered from the archive).
            config = resolved
            applied = resolved
            saveConfig(resolved)
            if restoringLast && usesArchive {
                offerRespring = false
                alertMessage = L("Original status bar restored. Restart your device without refreshing SpringBoard.")
                return
            }
            offerRespring = true
            if StatusBarStore.shared.usesArchive {
                alertMessage = L("Status bar overrides written. Refresh SpringBoard to apply. When restoring later, reboot immediately without respringing.")
            } else {
                alertMessage = L("Status bar overrides written. Refresh SpringBoard to apply.")
            }
        case .failure(let error):
            offerRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    /// Fills the "Current display" fields from the names/labels iOS shows now.
    /// This is best effort: on a sandboxed iOS 27 install the private telephony
    /// APIs may be denied, in which case the user enters the four values once.
    func readCurrentDisplay() async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Read current display")
        readStatus = ""
        let snapshot = await Task.detached(priority: .userInitiated) {
            GXLiveCarrierInfo.snapshot(withTimeout: 2.8)
        }.value
        let primaryName = Self.clean(snapshot["primaryName"])
        let primaryLabel = Self.clean(snapshot["primaryLabel"])
        let secondaryName = Self.clean(snapshot["secondaryName"])
        let secondaryLabel = Self.clean(snapshot["secondaryLabel"])
        var filled = 0
        if let value = primaryName { config.baseCarrier = value; filled += 1 }
        if let value = primaryLabel { config.baseCarrierBadge = value; filled += 1 }
        if let value = secondaryName { config.baseSecondaryCarrier = value; filled += 1 }
        if let value = secondaryLabel { config.baseSecondaryCarrierBadge = value; filled += 1 }
        if filled > 0 {
            readStatus = L("Read from the current display.")
        } else {
            let source = (snapshot["source"] as? String) ?? "none"
            let notes = (snapshot["notes"] as? String) ?? ""
            log.append("[carrier] read unavailable [\(source)]\(notes.isEmpty ? "" : ": \(notes)")")
            readStatus = L("Could not read the current display. Enter the names and labels shown in Control Center.")
        }
        busy = false
    }

    private static func clean(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        return StatusBarConfig.nonEmpty(text)
    }

    func restoreOriginal() async {
        guard !busy else { return }
        busy = true; busyTitle = L("Restoring…"); log = []
        let collector = LineCollector()
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try StatusBarStore.shared.restore(log: { collector.add($0) }); return .success(()) }
            catch { collector.add("[Err] \(error.localizedDescription)"); return .failure(error) }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success:
            config = StatusBarConfig()
            applied = config
            try? Hotd0g.remove(inPlaceConfigPath)
            if StatusBarStore.shared.usesArchive {
                offerRespring = false
                alertMessage = L("Status bar archive removed. Reboot your device immediately without respringing — respringing causes SpringBoard to write the old override back from systemstatusd.")
            } else {
                offerRespring = true
                alertMessage = L("Status bar restored. Refresh SpringBoard to apply.")
            }
        case .failure(let error):
            offerRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func runDiagnostics() async {
        guard !busy else { return }
        busy = true; busyTitle = L("Running diagnostics…")
        diagnostics = await Task.detached { StatusBarStore.shared.diagnostics() }.value
        busy = false
    }
}
