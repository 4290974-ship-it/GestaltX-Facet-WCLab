// SPDX-License-Identifier: GPL-3.0-only
//
//  LiquidGlassScannerTool.swift
//  Read-only Liquid Glass rollout scanner for installed apps.
//

import SwiftUI
import Combine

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

    private var started = false

    func scanIfNeeded() async {
        guard !started else { return }
        started = true
        await scan()
    }

    func scan() async {
        guard !scanning else { return }
        scanning = true
        progress = ""
        errors = []
        let report = await Task.detached(priority: .userInitiated) {
            LiquidGlassScanner.scan { text in
                Task { @MainActor in
                    self.progress = text
                }
            }
        }.value
        detected = report.detected
        knownOnly = report.knownOnly
        knownProfiles = report.knownProfiles
        errors = report.errors
        summary = String(
            format: L("Apps scanned: %d · App groups: %d · With evidence: %d"),
            Int32(report.scannedApps), Int32(report.scannedGroups), Int32(report.detected.count)
        )
        scanning = false
        hasScanned = true
        progress = ""
    }
}

struct LiquidGlassScannerTool: View {
    @StateObject private var model = LiquidGlassScannerModel()

    var body: some View {
        List {
            Section {
                Text(L("Read-only scan of installed app data for Liquid Glass experiment keys. No app data is changed."))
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
                        Task { await model.scan() }
                    } label: {
                        Label(model.hasScanned ? L("Scan again") : L("Scan"), systemImage: "magnifyingglass")
                    }
                }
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
            }

            if model.hasScanned {
                if !model.detected.isEmpty {
                    Section(L("Detected Liquid Glass rollout keys")) {
                        ForEach(model.detected) { app in
                            NavigationLink {
                                LiquidGlassAppDetailView(app: app)
                            } label: {
                                LiquidGlassAppRow(app: app)
                            }
                        }
                    }
                }
                if !model.knownOnly.isEmpty {
                    Section(L("Known capable, but no rollout keys found")) {
                        ForEach(model.knownOnly) { app in
                            NavigationLink {
                                LiquidGlassAppDetailView(app: app)
                            } label: {
                                LiquidGlassAppRow(app: app)
                            }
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
                        HStack {
                            Text(profile.name)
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
                    Text(L("This scan reads local data only and shows keys/hints; it does not enable Liquid Glass."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(L("Liquid Glass Gray Scan"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.scanIfNeeded() }
    }
}

private struct LiquidGlassAppRow: View {
    let app: LiquidGlassAppScan

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: app.hasEvidence ? "drop.halffull" : "questionmark.circle")
                .foregroundStyle(app.hasEvidence ? .primary : .secondary)
                .frame(width: 26)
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
                if let first = app.evidence.first {
                    Text(first.key)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if !app.hints.isEmpty {
                    Text(app.hints.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

private struct LiquidGlassAppDetailView: View {
    let app: LiquidGlassAppScan

    var body: some View {
        List {
            Section {
                LabeledContent("Bundle ID", value: app.bundleID)
                LabeledContent("Version", value: app.version.isEmpty ? "—" : app.version)
                if let profile = app.knownProfile {
                    LabeledContent(L("Known capable"), value: profile)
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
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            Section {
                Text(L("Read-only scan of installed app data for Liquid Glass experiment keys. No app data is changed."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(app.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
