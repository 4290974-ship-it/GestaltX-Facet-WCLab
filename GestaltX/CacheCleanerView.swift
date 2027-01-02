// SPDX-License-Identifier: GPL-3.0-only
//
//  CacheCleanerView.swift
//  GestaltX
//
//  App cache scanner / cleaner UI. Ported from WQFiles' Cache Cleaner
//  (kolbicz/WQFiles, GPL-3.0-or-later). The engine only empties Library/Caches
//  and tmp inside app data containers; this screen never writes app settings,
//  documents or preferences.
//

import Combine
import Foundation
import SwiftUI

enum CacheCleanerFormat {
    static func bytes(_ value: UInt64) -> String {
        if value == 0 { return "0 B" }
        let clamped = min(value, UInt64(Int64.max))
        return ByteCountFormatter.string(fromByteCount: Int64(clamped), countStyle: .file)
    }
}

struct CacheCleanerRow: Identifiable, Equatable {
    let app: CacheCleanerApp
    var selected: Bool
    var id: String { app.id }
}

@MainActor
final class CacheCleanerModel: ObservableObject {
    @Published var rows: [CacheCleanerRow] = []
    @Published var isScanning = false
    @Published var isCleaning = false
    @Published var hasScanned = false
    @Published var status: String?
    @Published var detail: String?
    @Published var errorMessage: String?
    @Published var note: String?
    @Published var showsResult = false
    @Published var resultMessage = ""
    @Published var lastFreed: UInt64 = 0

    private var cancellation: CacheCleanerCancellation?
    private var scanTask: Task<Void, Never>?
    private var cleanTask: Task<Void, Never>?

    var selectedRows: [CacheCleanerRow] { rows.filter(\.selected) }
    var selectedCount: Int { selectedRows.count }
    var selectedBytes: UInt64 { selectedRows.reduce(0) { $0 + $1.app.totalBytes } }
    var busy: Bool { isScanning || isCleaning }

    func scanIfNeeded() {
        if !hasScanned && !busy { scan() }
    }

    func scan() {
        guard !busy else { return }
        isScanning = true
        hasScanned = true
        errorMessage = nil
        note = nil
        status = L("Preparing access…")
        detail = nil
        let cancellation = CacheCleanerCancellation()
        self.cancellation = cancellation
        let progress: @Sendable (CacheCleanerStage) -> Void = { [weak self] stage in
            Task { @MainActor in self?.apply(stage) }
        }
        scanTask = Task.detached(priority: .userInitiated) {
            let result = CacheCleanerEngine.scan(progress: progress, cancellation: cancellation)
            await MainActor.run { [weak self] in self?.finishScan(result) }
        }
    }

    private func apply(_ stage: CacheCleanerStage) {
        switch stage {
        case .preparing:
            status = L("Preparing access…")
            detail = nil
        case .readingNames:
            status = L("Reading app list…")
            detail = nil
        case .measuring(let done, let total):
            status = L("Scanning caches…")
            detail = "\(done) / \(total)"
        case .cleaning(let done, let total):
            status = L("Cleaning caches…")
            detail = "\(done) / \(total)"
        }
    }

    private func finishScan(_ result: CacheCleanerScanResult) {
        isScanning = false
        scanTask = nil
        cancellation = nil
        status = nil
        detail = nil
        hasScanned = true
        if let error = result.error {
            rows = []
            errorMessage = message(for: error)
            return
        }
        errorMessage = nil
        rows = result.apps.filter { !$0.limited }.map { CacheCleanerRow(app: $0, selected: true) }
        note = (result.limited > 0 || result.skipped > 0)
            ? L("Some folders could not be read or the scan limit was reached.") : nil
    }

    func toggle(_ id: String) {
        guard let index = rows.firstIndex(where: { $0.id == id }), !busy else { return }
        rows[index].selected.toggle()
    }

    func selectAll(_ selected: Bool) {
        guard !busy else { return }
        for index in rows.indices { rows[index].selected = selected }
    }

    func cleanSelected() {
        guard !busy, !selectedRows.isEmpty else { return }
        let apps = selectedRows.map(\.app)
        isCleaning = true
        errorMessage = nil
        lastFreed = 0
        status = L("Cleaning caches…")
        detail = nil
        let cancellation = CacheCleanerCancellation()
        self.cancellation = cancellation
        let progress: @Sendable (CacheCleanerStage) -> Void = { [weak self] stage in
            Task { @MainActor in self?.apply(stage) }
        }
        cleanTask = Task.detached(priority: .userInitiated) {
            let result = CacheCleanerEngine.clean(apps: apps, progress: progress, cancellation: cancellation)
            await MainActor.run { [weak self] in self?.finishClean(result) }
        }
    }

    private func finishClean(_ result: CacheCleanerCleanResult) {
        isCleaning = false
        cleanTask = nil
        cancellation = nil
        status = nil
        detail = nil
        if let error = result.error {
            errorMessage = message(for: error)
            return
        }
        lastFreed = result.freed
        let headline = result.failures.isEmpty
            ? L("Caches cleaned.") : L("Some caches could not be removed. Rescan before retrying.")
        var message = headline + "\n" + L("Freed") + " " + CacheCleanerFormat.bytes(result.freed)
        if !result.failures.isEmpty {
            message += "\n" + result.failures.prefix(5).joined(separator: ", ")
        }
        resultMessage = message
        showsResult = true
        // The list is stale after deleting caches; refresh it once the clean ends.
        if !result.cancelled { scan() }
    }

    func cancel() {
        cancellation?.cancel()
    }

    private func message(for error: CacheCleanerError) -> String {
        switch error {
        case .accessDenied:
            return L("Access to app containers is unavailable. Open the Home tab and tap Read; make sure hotd0g works. After a reboot, set a local carrier in About → hotd0g.")
        case .cannotList:
            return L("Could not list app containers. Try again after reading.")
        }
    }
}

struct CacheCleanerView: View {
    @StateObject private var model = CacheCleanerModel()
    @StateObject private var icons = AppIconStore()
    @AppStorage("liquidglass.fetchStoreIcons") private var fetchStoreIcons = true
    @State private var search = ""
    @State private var askClean = false

    private var visibleRows: [CacheCleanerRow] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return model.rows }
        return model.rows.filter {
            appName($0).localizedCaseInsensitiveContains(query) ||
            $0.app.id.localizedCaseInsensitiveContains(query)
        }
    }
    private func appName(_ row: CacheCleanerRow) -> String {
        if let name = icons.names[row.app.id], !name.isEmpty { return name }
        return row.app.name
    }

    var body: some View {
        List {
            Section {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Reclaimable"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(CacheCleanerFormat.bytes(model.selectedBytes))
                            .font(.title2.weight(.semibold))
                            .monospacedDigit()
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(L("Selected"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(model.selectedCount) / \(model.rows.count)")
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                    }
                }
                if model.busy {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(model.status ?? "")
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let detail = model.detail {
                            Text(detail).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Button {
                        model.scan()
                    } label: {
                        Label(L("Scan Caches"), systemImage: "arrow.clockwise")
                    }
                }
            } header: {
                Text(L("Cache Cleaner"))
            } footer: {
                Text(L("Only apps with at least 64 KB in Library/Caches and tmp are listed."))
            }

            if let error = model.errorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if let note = model.note {
                Section {
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                }
            }

            if !model.rows.isEmpty {
                Section {
                    if !model.busy {
                        HStack {
                            Button(L("Select All")) { model.selectAll(true) }
                            Button(L("Deselect All")) { model.selectAll(false) }
                            Spacer()
                        }
                        .font(.footnote)
                    }
                    ForEach(visibleRows) { row in
                        Button {
                            model.toggle(row.id)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: row.selected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(row.selected ? Color.accentColor : Color.secondary)
                                LiquidGlassAppIcon(image: icons.icons[row.app.id], size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(appName(row)).lineLimit(1)
                                    Text(row.app.id).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    Text("Library/Caches \(CacheCleanerFormat.bytes(row.app.cachesBytes)) · tmp \(CacheCleanerFormat.bytes(row.app.tempBytes))")
                                        .font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                Text(CacheCleanerFormat.bytes(row.app.totalBytes))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(model.busy)
                    }
                } header: {
                    Text(L("Apps"))
                } footer: {
                    Text(L("Cleaning removes Library/Caches and tmp for the selected apps. Some apps keep offline content there (music, maps, downloads) and may need to download it again. This cannot be undone."))
                }

                Section {
                    Button(role: .destructive) {
                        askClean = true
                    } label: {
                        HStack {
                            Image(systemName: "trash")
                            Text(L("Clean Selected"))
                            Spacer()
                            Text("\(model.selectedCount) · \(CacheCleanerFormat.bytes(model.selectedBytes))")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    .disabled(model.busy || model.selectedCount == 0)
                }
            } else if !model.busy && model.errorMessage == nil {
                Section {
                    Text(L("No cache data to clean.")).foregroundStyle(.secondary)
                }
            }
        }
        .listSectionSpacing(20)
        .navigationTitle(L("Cache Cleaner"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: L("Search apps or Bundle ID"))
        .task { model.scanIfNeeded() }
        .onChange(of: model.rows.map(\.id), initial: true) { _, ids in
            icons.load(bundleIDs: ids, allowNetwork: fetchStoreIcons)
        }
        .onChange(of: fetchStoreIcons) { _, allowNetwork in
            icons.load(bundleIDs: model.rows.map(\.id), allowNetwork: allowNetwork)
        }
        .alert(L("Clean selected caches?"), isPresented: $askClean) {
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Clean"), role: .destructive) { model.cleanSelected() }
        } message: {
            Text(L("Cleaning removes Library/Caches and tmp for the selected apps. Some apps keep offline content there (music, maps, downloads) and may need to download it again. This cannot be undone."))
        }
        .alert(L("Cache Cleaner"), isPresented: $model.showsResult) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(model.resultMessage)
        }
        .onDisappear { model.cancel() }
    }
}
