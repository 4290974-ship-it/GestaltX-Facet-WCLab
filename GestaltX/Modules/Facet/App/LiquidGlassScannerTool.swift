// SPDX-License-Identifier: GPL-3.0-only
//
//  LiquidGlassScannerTool.swift
//  Liquid Glass rollout scanner + one-tap switches for supported apps.
//

import SwiftUI
import Combine
import UIKit

@MainActor
final class LiquidGlassScannerModel: ObservableObject {
    @Published var scanning = false
    @Published var hasScanned = false
    @Published var progress = ""
    @Published var summary = ""
    @Published var errors: [String] = []
    @Published var detected: [LiquidGlassAppScan] = []
    @Published var knownOnly: [LiquidGlassAppScan] = []
    @Published var knownProfiles: [LiquidGlassKnownStatus] = []
    @Published var controls: [String: LiquidGlassControlState] = [:]
    @Published var scanGeneration = 0
    @Published var busyBundleID: String?
    @Published var controlMessage: String?
    @Published var controlMessageIsError = false
    @Published var lastControlBundleID: String?

    private var started = false

    var bundleIDsForIcons: [String] {
        var ids = Set(knownProfiles.flatMap(\.bundleIDs))
        ids.formUnion(detected.map(\.bundleID))
        ids.formUnion(knownOnly.map(\.bundleID))
        return Array(ids)
    }

    func scanIfNeeded() async {
        guard !started else { return }
        started = true
        await scan(deep: false)
    }

    func scan(deep: Bool = false) async {
        guard !scanning else { return }
        scanning = true
        progress = ""
        errors = []
        controlMessage = nil
        controlMessageIsError = false
        lastControlBundleID = nil
        let started = Date()
        let report = await Task.detached(priority: .userInitiated) {
            LiquidGlassScanner.scan(deep: deep) { text in
                Task { @MainActor in
                    self.progress = text
                }
            }
        }.value
        detected = report.detected
        knownOnly = report.knownOnly
        knownProfiles = report.knownProfiles
        controls = report.controls
        errors = report.errors
        var text = String(
            format: L("Apps scanned: %d · App groups: %d · With evidence: %d"),
            Int32(report.scannedApps), Int32(report.scannedGroups), Int32(report.detected.count)
        )
        if report.deepScan { text += " · " + L("Deep scan") }
        text += String(format: " · %.2fs", Date().timeIntervalSince(started))
        summary = text
        scanning = false
        hasScanned = true
        progress = ""
        scanGeneration += 1
    }

    func setEnabled(app: LiquidGlassAppScan, enabled: Bool) async {
        guard let kind = app.controlKind, busyBundleID == nil else { return }
        busyBundleID = app.bundleID
        controlMessage = nil
        controlMessageIsError = false
        lastControlBundleID = app.bundleID

        let result = await Task.detached(priority: .userInitiated) {
            LiquidGlassControl.setEnabled(kind: kind, bundleID: app.bundleID,
                                          container: nil, enabled: enabled)
        }.value
        var affected = Set([app.bundleID])
        for item in detected + knownOnly where item.controlKind == kind {
            affected.insert(item.bundleID)
        }
        for bundleID in affected {
            controls[bundleID] = result.state
        }

        if let error = result.error, !error.isEmpty {
            controlMessage = String(format: L("Could not change Liquid Glass: %@"), error)
            controlMessageIsError = true
        } else if enabled, result.state.available, !result.state.enabled {
            controlMessage = L("The change was written, but the switch still reads as off. Force-quit the app and scan again.")
            controlMessageIsError = true
        } else if !enabled, result.state.available, result.state.enabled {
            controlMessage = String(format: L("%@ is still on because its adapter restored the state from before the first change."), app.name)
            controlMessageIsError = true
        } else {
            controlMessage = String(format: L("Done. Force-quit %@ and reopen it to see the change."), app.name)
            controlMessageIsError = false
        }
        busyBundleID = nil
    }
}

struct LiquidGlassScannerTool: View {
    @StateObject private var model = LiquidGlassScannerModel()
    @StateObject private var icons = AppIconStore()
    @AppStorage("liquidglass.fetchStoreIcons") private var fetchStoreIcons = true

    var body: some View {
        List {
            Section {
                Text(L("Scan installed apps for Liquid Glass rollout switches. Nothing is written until you confirm a switch."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if model.scanning {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(L("Scanning…"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if !model.progress.isEmpty {
                            Text(model.progress)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                } else {
                    Button {
                        Task { await model.scan(deep: false) }
                    } label: {
                        Label(model.hasScanned ? L("Scan again") : L("Quick scan"), systemImage: "magnifyingglass")
                    }
                    Button {
                        Task { await model.scan(deep: true) }
                    } label: {
                        Label(L("Deep scan"), systemImage: "scope")
                    }
                }

                Text(L("Quick scan reads Preferences, MMKV, Application Support and the supported apps' known config paths. Deep scan also walks deeper folders and App Groups."))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if model.hasScanned {
                    Text(model.summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if !model.errors.isEmpty {
                    Text(model.errors.joined(separator: "\n"))
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .lineLimit(6)
                }
                if let message = model.controlMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(model.controlMessageIsError ? .red : .green)
                }
            }

            if model.hasScanned {
                if !model.detected.isEmpty {
                    Section(L("Detected Liquid Glass rollout keys")) {
                        ForEach(model.detected) { app in
                            LiquidGlassAppListItem(app: app, model: model, icons: icons)
                        }
                    }
                }
                if !model.knownOnly.isEmpty {
                    Section(L("Known capable, but no rollout keys found")) {
                        ForEach(model.knownOnly) { app in
                            LiquidGlassAppListItem(app: app, model: model, icons: icons)
                        }
                    }
                }
                if model.detected.isEmpty && model.knownOnly.isEmpty {
                    Section {
                        Text(L("No Liquid Glass rollout evidence found yet."))
                            .foregroundStyle(.secondary)
                    }
                }
                Section(L("Known support list (reference)")) {
                    ForEach(model.knownProfiles) { profile in
                        HStack(spacing: 10) {
                            LiquidGlassAppIcon(image: icons.icons[profile.bundleIDs.first ?? ""], size: 30)
                            Text(L(profile.name))
                            Spacer()
                            Text(profile.installed ? L("Installed") : L("Not installed"))
                                .font(.footnote)
                                .foregroundStyle(profile.installed ? .green : .secondary)
                        }
                    }
                    Text(L("Known support comes from public Liquid Glass helpers; availability varies by app version and account."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Toggle(L("Fetch App Store icons for other apps"), isOn: $fetchStoreIcons)
                    Text(L("Supported apps use bundled icons. Other installed apps are looked up by bundle ID on the App Store; turn this off to keep icon loading offline."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(L("Scanning is read-only. Switches only write after confirmation. Force-quit the target app before changing and reopen it afterward."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(L("Liquid Glass Gray Scan"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.scanIfNeeded() }
        .onChange(of: model.scanGeneration) { _, _ in
            icons.load(bundleIDs: model.bundleIDsForIcons, allowNetwork: fetchStoreIcons)
        }
        .onChange(of: fetchStoreIcons) { _, value in
            icons.load(bundleIDs: model.bundleIDsForIcons, allowNetwork: value)
        }
    }
}

private struct LiquidGlassAppListItem: View {
    let app: LiquidGlassAppScan
    @ObservedObject var model: LiquidGlassScannerModel
    @ObservedObject var icons: AppIconStore

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink {
                LiquidGlassAppDetailView(app: app, model: model, icons: icons)
            } label: {
                LiquidGlassAppRow(app: app, image: icons.icons[app.bundleID],
                                  control: model.controls[app.bundleID])
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if app.controlKind != nil {
                if let control = model.controls[app.bundleID] {
                    LiquidGlassSwitchControl(model: model, app: app, control: control)
                } else {
                    Text(L("Not ready"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private func localizedLiquidGlassHint(_ hint: String) -> String {
    switch hint {
    case "name: liquid/glass": return L("File name contains liquid/glass")
    case "experiment": return L("Experiment config")
    case "gray/rollout": return L("Gray release")
    case "Twitter archive": return L("Twitter archive")
    default: return hint
    }
}

private struct LiquidGlassAppRow: View {
    let app: LiquidGlassAppScan
    let image: UIImage?
    let control: LiquidGlassControlState?

    var body: some View {
        HStack(spacing: 12) {
            LiquidGlassAppIcon(image: image, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(app.name)
                        .lineLimit(1)
                    if app.knownCapable {
                        Text(L("Known capable"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else if app.hasEvidence {
                        Text(L("Discovered"))
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
                Text(app.bundleID + (app.version.isEmpty ? "" : " · \(app.version)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let control {
                    if !control.available {
                        Text(L("Not ready"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(control.enabled ? L("Enabled") : L("Not enabled"))
                            .font(.caption2)
                            .foregroundStyle(control.enabled ? .green : .secondary)
                    }
                } else if let first = app.evidence.first {
                    Text(L("Evidence") + ": " + first.key)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if !app.hints.isEmpty {
                    Text(L("Hints") + ": " + app.hints.map(localizedLiquidGlassHint).joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

private struct ToggleConfirmation: Identifiable {
    let id = UUID()
    let enabled: Bool
}

private struct LiquidGlassSwitchControl: View {
    @ObservedObject var model: LiquidGlassScannerModel
    let app: LiquidGlassAppScan
    let control: LiquidGlassControlState
    @State private var confirmation: ToggleConfirmation?

    var body: some View {
        Group {
            if model.busyBundleID == app.bundleID {
                ProgressView()
            } else if control.available {
                Toggle("", isOn: Binding(
                    get: { control.enabled },
                    set: { desired in
                        guard desired != control.enabled else { return }
                        confirmation = ToggleConfirmation(enabled: desired)
                    }
                ))
                .labelsHidden()
                .disabled(model.scanning || model.busyBundleID != nil)
                .accessibilityLabel(Text(app.name))
            } else {
                Text(L("Not ready"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .alert(item: $confirmation) { request in
            Alert(
                title: Text(String(format: request.enabled ? L("Enable Liquid Glass for %@?") : L("Turn off Liquid Glass for %@?"), app.name)),
                message: Text(request.enabled
                    ? L("This modifies the app's local configuration. Force-quit the app first, then reopen it after enabling. Continue?")
                    : L("This writes back the adapter's off state or restores its saved original state. Force-quit the app first. Continue?")),
                primaryButton: .default(Text(request.enabled ? L("Enable") : L("Turn off"))) {
                    Task { await model.setEnabled(app: app, enabled: request.enabled) }
                },
                secondaryButton: .cancel(Text(L("Cancel")))
            )
        }
    }
}

private struct LiquidGlassAppDetailView: View {
    let app: LiquidGlassAppScan
    @ObservedObject var model: LiquidGlassScannerModel
    @ObservedObject var icons: AppIconStore

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    LiquidGlassAppIcon(image: icons.icons[app.bundleID], size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.name)
                            .font(.headline)
                        Text(app.bundleID)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        if !app.version.isEmpty {
                            Text(L("Version") + ": " + app.version)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 4)
            }

            if app.controlKind != nil, let control = model.controls[app.bundleID] {
                Section(L("Liquid Glass")) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(control.enabled ? L("Enabled") : L("Not enabled"))
                            if !control.available {
                                Text(L("Open the app and sign in once, then scan again."))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else if !control.detail.isEmpty {
                                Text(control.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        LiquidGlassSwitchControl(model: model, app: app, control: control)
                    }
                    if model.lastControlBundleID == app.bundleID, let message = model.controlMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(model.controlMessageIsError ? .red : .green)
                    }
                    Text(L("Force-quit the app completely before changing its setting; reopen it afterward. Off follows the adapter's restore/off logic."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section(L("Liquid Glass")) {
                    Text(L("This app can be scanned, but it is not in the one-tap support list."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                LabeledContent(L("Bundle ID"), value: app.bundleID)
                LabeledContent(L("Version"), value: app.version.isEmpty ? "—" : app.version)
                if let profile = app.knownProfile {
                    LabeledContent(L("Known capable"), value: L(profile))
                }
            }

            if !app.hints.isEmpty {
                Section(L("Hints")) {
                    ForEach(app.hints, id: \.self) { hint in
                        Text(hint)
                            .font(.footnote)
                    }
                }
            }

            if app.evidence.isEmpty {
                Section {
                    Text(L("No Liquid Glass rollout evidence found yet."))
                        .foregroundStyle(.secondary)
                }
            } else {
                Section(L("Evidence")) {
                    ForEach(app.evidence) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.key)
                                .font(.system(.footnote, design: .monospaced))
                                .textSelection(.enabled)
                            Text(L("Value") + ": " + item.value)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            Text(L("Location") + ": " + item.location)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            if item.source == "adapter" {
                                Text(L("Source") + ": " + L("adapter state"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle(app.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
