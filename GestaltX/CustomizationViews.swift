// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import Combine
import UniformTypeIdentifiers

@MainActor
final class CustomizationModel: ObservableObject {
    @Published private(set) var packs: [WallpaperPack] = []
    @Published private(set) var previews: [UUID: Data] = [:]
    @Published private(set) var busy = false
    @Published private(set) var isPresenting = false
    @Published var wallpaperExport: TemporaryExport?
    @Published private(set) var scannedPackages: [ScannedWallpaperPackage] = []
    @Published private(set) var scanningPackages = false
    @Published private(set) var scannedPackagesOnce = false
    @Published private(set) var scanPackageNote: String?
    @Published private(set) var installedWallpapers: [InstalledWallpaper] = []
    @Published private(set) var scanningInstalledWallpapers = false
    @Published private(set) var installedWallpapersOnce = false
    @Published private(set) var installedWallpaperNote: String?
    private var presentationOwners = Set<UUID>()
    func setPresenting(_ presenting: Bool, owner: UUID) {
        if presenting { presentationOwners.insert(owner) } else { presentationOwners.remove(owner) }
        isPresenting = !presentationOwners.isEmpty
    }
    @Published var message: String?
    private let store: CustomizationStore
    init() {
        let storage = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GestaltX/Customization", isDirectory: true)
        store = CustomizationStore(storage: storage, device: UIDevice.current.identifierForVendor?.uuidString ?? "local")
    }
    private func run(_ operation: () async throws -> Void) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do { try await operation() } catch is CancellationError {} catch { message = error.localizedDescription }
    }
    private func loadPreviews() async {
        for pack in packs where previews[pack.id] == nil { previews[pack.id] = try? await store.wallpaperPreview(pack.id) }
    }
    @Published private(set) var canRestoreOriginal = false
    func loadWallpapers() async {
        await run {
            packs = try await store.listWallpapers()
            await loadPreviews()
            canRestoreOriginal = try await store.hasRestorableWallpapers()
        }
    }
    func restoreOriginalWallpapers() async {
        await run {
            packs = try await store.restoreOriginalWallpapers()
            canRestoreOriginal = try await store.hasRestorableWallpapers()
            message = L("Original PosterBoard files were restored. Force-close PosterBoard afterward.")
        }
    }
    @discardableResult
    func importWallpaper(_ url: URL, id: UUID = UUID()) async -> Bool {
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        guard !busy else { return false }
        busy = true; defer { busy = false }
        do { packs = try await store.importWallpaper(url, id: id); await loadPreviews(); return true }
        catch { message = error.localizedDescription; return false }
    }
    func applyWallpaper(_ pack: WallpaperPack) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do {
            packs = try await store.applyWallpaper(pack.id)
            canRestoreOriginal = try await store.hasRestorableWallpapers()
            message = L("Wallpaper added. Open the wallpaper gallery to select it. If it does not appear, restart PosterBoard or respring.")
        } catch is CancellationError {
        } catch {
            message = error.localizedDescription + "\n\n" + L("If this keeps failing, tap Clear Collections and try again.")
        }
    }
    func exportWallpaper(_ pack: WallpaperPack) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do { wallpaperExport = try await store.exportWallpaper(pack.id) }
        catch { message = String(format: L("Export failed: %@"), error.localizedDescription) }
    }
    /// Scan packages that Wallive already imported, then show them for export.
    /// Runs automatically when Wallpaper Settings opens; nothing is written.
    func scanImportedPackages() async {
        guard !scanningPackages else { return }
        scanningPackages = true
        scanPackageNote = nil
        defer {
            scanningPackages = false
            scannedPackagesOnce = true
        }
        let report = await Task.detached(priority: .userInitiated) { ScannedWallpaperScanner.scan() }.value
        scannedPackages = report.packages
        scanPackageNote = report.packages.isEmpty
            ? L("No imported wallpaper packages were found in Wallive on this device.")
            : String(format: L("Found %d imported wallpaper packages on this device."), report.packages.count)
        if !report.errors.isEmpty {
            NotificationCenter.default.post(
                name: Notification.Name("GestaltX.worse_query.log"), object: nil,
                userInfo: ["message": "[wallpaper-scan] " + report.errors.joined(separator: " | ")]
            )
        }
    }
    func exportScannedPackage(_ package: ScannedWallpaperPackage) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do { wallpaperExport = try ScannedWallpaperScanner.export(package) }
        catch { message = String(format: L("Export failed: %@"), error.localizedDescription) }
    }
    /// Read Wallive wallpapers that are already installed in PosterBoard and
    /// prepare them for `.tendies` export. This never touches Wallive's
    /// encrypted packages; it only repackages decrypted system descriptors.
    func scanInstalledWallpapers() async {
        guard !scanningInstalledWallpapers else { return }
        scanningInstalledWallpapers = true
        installedWallpaperNote = nil
        defer {
            scanningInstalledWallpapers = false
            installedWallpapersOnce = true
        }
        do {
            let found = try await store.installedWallpapers()
            installedWallpapers = found
            installedWallpaperNote = found.isEmpty
                ? L("No installed Wallive wallpapers were found. Apply one in Wallive first, then scan again.")
                : String(format: L("Found %d installed Wallive wallpapers."), found.count)
        } catch {
            installedWallpapers = []
            installedWallpaperNote = String(format: L("Could not scan installed wallpapers: %@"), error.localizedDescription)
        }
    }
    func exportInstalledWallpaper(_ wallpaper: InstalledWallpaper) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do { wallpaperExport = try await store.exportInstalledWallpaper(wallpaper) }
        catch { message = String(format: L("Export failed: %@"), error.localizedDescription) }
    }

    // MARK: Clear Collections (Pocket Poster "Reset Collections")
    var systemLanguage: String? { PosterCollections.currentLanguage() }
    func clearCollections() {
        guard let language = systemLanguage else {
            message = L("The system language could not be read. Change the language in Settings and back to refresh collections manually.")
            return
        }
        if PosterCollections.reset(language: language) {
            message = L("Collections cleared. PosterBoard will refresh automatically. Apply your wallpaper again.")
        } else {
            message = String(format: L("The language API could not be called.\nSystem language code: %@. In Settings, go to General → Language & Region, switch to another language, then switch back and wait a few minutes."), language)
        }
    }

    // MARK: Video wallpapers (Pocket Poster "Videos")
    @Published var videos: [WallpaperVideo] = []
    /// While the Videos screen is on top it owns the message alert.
    @Published var videosScreenOpen = false
    @Published private(set) var videoProgress: String?
    func addVideo(_ url: URL, ignoreLimit: Bool) async -> String? {
        guard videos.count < WallpaperVideos.maximumVideos else {
            try? FileManager.default.removeItem(at: url)
            return String(format: L("You can add up to %d videos."), WallpaperVideos.maximumVideos)
        }
        let limit = ignoreLimit ? WallpaperVideos.extendedDuration : WallpaperVideos.maximumDuration
        let duration: Double
        do {
            duration = try await WallpaperVideos.duration(of: url)
        } catch {
            try? FileManager.default.removeItem(at: url)
            CustomizationArchive.log("Videos: could not read duration for \(url.lastPathComponent) (\(error.localizedDescription))")
            return L("The video could not be read.")
        }
        // Non-finite values (indefinite → infinity, invalid → NaN) must not be treated as "too long".
        guard duration.isFinite, duration > 0 else {
            try? FileManager.default.removeItem(at: url)
            CustomizationArchive.log("Videos: unreadable duration for \(url.lastPathComponent) (raw \(duration)s)")
            return L("The video could not be read.")
        }
        guard duration <= limit + 0.05 else {
            try? FileManager.default.removeItem(at: url)
            CustomizationArchive.log("Videos: rejected too-long clip \(url.lastPathComponent) (\(duration)s, limit \(limit)s)")
            return String(format: L("The video you imported is too long! Your video must be %d seconds or less."), Int(limit))
        }
        videos.append(WallpaperVideo(url: url, duration: duration))
        return nil
    }
    func removeVideos(at offsets: IndexSet) {
        let urls = offsets.compactMap { videos.indices.contains($0) ? videos[$0].url : nil }
        // Drop the rows first so LoopingVideoPlayer is dismantled before the files go away.
        videos.remove(atOffsets: offsets)
        DispatchQueue.main.async {
            for url in urls { try? FileManager.default.removeItem(at: url) }
        }
    }
    /// Generates one CollectionsPoster descriptor per video, imports them as a single
    /// wallpaper pack, and optionally applies it through the normal pipeline.
    func createVideoWallpaper(apply: Bool) async {
        guard !busy, !videos.isEmpty else { return }
        busy = true; defer { busy = false; videoProgress = nil }
        let selected = videos
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("GX-VideoWallpaper-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var imported = false
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for (index, video) in selected.enumerated() {
                let label = String(format: L("Generating video %d of %d…"), index + 1, selected.count)
                videoProgress = label
                try await Task.detached(priority: .userInitiated) {
                    try await WallpaperVideos.makeDescriptor(from: video.url, autoReverses: video.autoReverses, in: directory) { done, total in
                        Task { @MainActor [weak self] in
                            self?.videoProgress = label + " " + String(format: L("Frame %d of ~%d"), done, total)
                        }
                    }
                }.value
            }
            videoProgress = L("Saving wallpaper pack…")
            let formatter = DateFormatter(); formatter.dateStyle = .medium; formatter.timeStyle = .short
            let id = UUID()
            packs = try await store.importGeneratedWallpaper(directory, name: String(format: L("Video Wallpaper %@"), formatter.string(from: Date())), id: id)
            imported = true
            await loadPreviews()
            if apply {
                videoProgress = L("Applying…")
                packs = try await store.applyWallpaper(id)
                canRestoreOriginal = try await store.hasRestorableWallpapers()
                message = L("Video wallpaper added. Open the wallpaper gallery to select it. If it does not appear, tap Clear Collections, then restart PosterBoard or respring.")
            } else {
                message = L("Video wallpaper saved to Wallpaper Settings. Tap Apply on it when you're ready.")
            }
            await discardQueuedVideos(selected)
        } catch is CancellationError {
            if imported { await discardQueuedVideos(selected) }
        } catch {
            if imported && apply {
                message = error.localizedDescription + "\n\n" + L("The pack was saved in Wallpaper Settings. Tap Apply on it after you Clear Collections, rather than creating it again.")
            } else {
                message = error.localizedDescription + (apply ? "\n\n" + L("If this keeps failing, tap Clear Collections and try again.") : "")
            }
            if imported { await discardQueuedVideos(selected) }
        }
    }
    /// Drops already-imported clips so a retry cannot create a second pack.
    /// Tears down LoopingVideoPlayer / AVPlayerLooper before deleting the files they are still reading.
    private func discardQueuedVideos(_ selected: [WallpaperVideo]) async {
        videos.removeAll { item in selected.contains { $0.id == item.id } }
        await Task.yield()
        try? await Task.sleep(nanoseconds: 80_000_000)
        for video in selected { try? FileManager.default.removeItem(at: video.url) }
    }
    func removeWallpaper(_ pack: WallpaperPack) async {
        await run { packs = try await store.removeWallpaper(pack.id); previews.removeValue(forKey: pack.id) }
    }
    func deleteImportedWallpaper(_ pack: WallpaperPack) async {
        await run {
            try await store.deleteImportedWallpaper(pack.id)
            packs.removeAll { $0.id == pack.id }
            previews.removeValue(forKey: pack.id)
        }
    }
    func open(_ identifier: String) {
        guard GXCustomizationAccess.openApplication(identifier) else {
            message = L("The app could not be opened. Open it manually."); return
        }
    }
}

/// Copy mode owns the document inside this app; it does not depend on retained Files bookmarks.
struct CustomizationFilePicker: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let allowedTypes: [UTType]
    let complete: (Result<URL, Error>) -> Void
    init(allowedTypes: [UTType] = [.data, .zip], complete: @escaping (Result<URL, Error>) -> Void) {
        self.allowedTypes = allowedTypes
        self.complete = complete
    }
    func makeCoordinator() -> Coordinator { Coordinator(complete, cancel: { dismiss() }) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: allowedTypes, asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let complete: (Result<URL, Error>) -> Void
        let cancel: () -> Void
        init(_ complete: @escaping (Result<URL, Error>) -> Void, cancel: @escaping () -> Void) { self.complete = complete; self.cancel = cancel }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { cancel() }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let source = urls.first else { return }
            Task {
                let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                    let scoped = source.startAccessingSecurityScopedResource()
                    defer { if scoped { source.stopAccessingSecurityScopedResource() } }
                    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("GX-Import-\(UUID().uuidString)")
                    do {
                        let size = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                        guard size.isRegularFile == true, (size.fileSize ?? Int.max) <= CustomizationFiles.maximumFile else {
                            throw CustomizationFailure("The archive is invalid or exceeds the size limit.")
                        }
                        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
                        let target = directory.appendingPathComponent(source.lastPathComponent)
                        try FileManager.default.copyItem(at: source, to: target)
                        return .success(target)
                    } catch { try? FileManager.default.removeItem(at: directory); return .failure(error) }
                }.value
                complete(result)
            }
        }
    }
}

struct WallpapersView: View {
    @ObservedObject var model: CustomizationModel
    @State private var showsImport = false
    @State private var pendingApply: WallpaperPack?
    @State private var pendingDelete: WallpaperPack?
    @State private var pendingClear = false
    @State private var pendingRestore = false
    @State private var presentationOwner = UUID()
    var body: some View {
        List {
            installedSection
            scannedSection
            Section {
                Button { showsImport = true } label: { Label(L("Import Wallpaper"), systemImage: "square.and.arrow.down") }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Import a .tendies or .zip wallpaper pack. You can also share it to GestaltX."))
                    Text(L("Tap the share button on an imported pack to export it as a .tendies archive."))
                }
            }
            Section {
                NavigationLink { WallpaperVideosView(model: model) } label: {
                    LabeledContent {
                        if !model.videos.isEmpty { Text(String(model.videos.count)) }
                    } label: { Label(L("Videos"), systemImage: "video") }
                }
            } footer: { Text(String(format: L("Turn up to %d short videos into a live wallpaper pack."), WallpaperVideos.maximumVideos)) }
            if model.packs.isEmpty {
                Section { ContentUnavailableView(L("No Wallpapers"), systemImage: "photo.on.rectangle.angled") }
            } else {
                Section {
                    ForEach(model.packs) { pack in
                        HStack(spacing: 14) {
                            preview(pack).frame(width: 70, height: 110).clipShape(RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 8) {
                                Text(pack.name).font(.headline).lineLimit(2)
                                Label(String(pack.descriptors.count), systemImage: "square.stack").font(.caption).foregroundStyle(.secondary)
                                if pack.isApplied { Label(L("Applied"), systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green) }
                                HStack {
                                    Button(L("Apply")) { pendingApply = pack }.disabled(pack.isApplied)
                                    Spacer()
                                    Button { Task { await model.exportWallpaper(pack) } } label: {
                                        Label(L("Export"), systemImage: "square.and.arrow.up")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .accessibilityLabel(L("Export"))
                                    Button(role: .destructive) { pendingDelete = pack } label: { Image(systemName: "trash") }
                                        .accessibilityLabel(L("Delete"))
                                }.buttonStyle(.borderless)
                            }
                        }.padding(.vertical, 5)
                    }
                } header: { Text(L("Imported in the Lab")) }
            }
            Section {
                Button { model.open("com.apple.PosterBoard") } label: { Label(L("Open Wallpaper Gallery"), systemImage: "photo.on.rectangle") }
                Button(role: .destructive) { pendingClear = true } label: { Label(L("Clear Collections"), systemImage: "arrow.clockwise.circle") }
                Button { pendingRestore = true } label: { Label(L("Restore Original"), systemImage: "arrow.uturn.backward") }
                    .disabled(!model.canRestoreOriginal)
            } footer: {
                Text(L("Clear Collections is Pocket Poster's Reset Collections: it re-applies your current system language so PosterBoard rebuilds its wallpaper collections. Use it when Apply fails because a file already exists, or new wallpapers don't show up. Restore Original removes only wallpapers GestaltX added and restores the first PosterBoard defaults backup."))
            }
        }
        .navigationTitle(L("Wallpaper Settings"))
        .navigationBarTitleDisplayMode(.inline)
        .disabled(model.busy)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { if model.busy { ProgressView() } } }
        .task { await model.loadWallpapers() }
        .task { await model.scanInstalledWallpapers() }
        .task { await model.scanImportedPackages() }
        .refreshable {
            await model.loadWallpapers()
            await model.scanInstalledWallpapers()
            await model.scanImportedPackages()
        }
        .onChange(of: showsImport || pendingApply != nil || pendingDelete != nil || pendingClear || pendingRestore || model.message != nil || model.wallpaperExport != nil, initial: true) { _, presenting in
            model.setPresenting(presenting, owner: presentationOwner)
        }
        .onDisappear { if !showsImport { model.setPresenting(false, owner: presentationOwner) } }
        .sheet(isPresented: $showsImport) {
            CustomizationFilePicker { result in
                showsImport = false
                switch result {
                case .success(let url): Task { await model.importWallpaper(url) }
                case .failure(let error): model.message = error.localizedDescription
                }
            }.ignoresSafeArea()
        }
        .background {
            Color.clear
                .sheet(item: $model.wallpaperExport, onDismiss: { model.wallpaperExport = nil }) {
                    ShareSheet(export: $0)
                }
        }
        .alert(L("Apply these changes?"), isPresented: Binding(get: { pendingApply != nil }, set: { if !$0 { pendingApply = nil } })) {
            Button(L("Cancel"), role: .cancel) { pendingApply = nil }
            Button(L("Apply")) { if let pack = pendingApply { Task { await model.applyWallpaper(pack) } }; pendingApply = nil }
        } message: { Text(L("This adds new wallpapers without replacing your existing ones.")) }
        .alert(L("Delete the imported wallpaper pack?"), isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button(L("Cancel"), role: .cancel) { pendingDelete = nil }
            Button(L("Delete"), role: .destructive) { if let pack = pendingDelete { Task { await model.deleteImportedWallpaper(pack) } }; pendingDelete = nil }
        } message: { Text(L("This only deletes the imported pack from GestaltX. Applied wallpapers will be kept.")) }
        .alert(L("Clear Collections?"), isPresented: $pendingClear) {
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Clear Collections"), role: .destructive) { model.clearCollections() }
        } message: {
            Text(String(format: L("GestaltX re-applies your current language (%@) so PosterBoard refreshes its collections. Existing wallpapers are kept; the screen may briefly refresh."), model.systemLanguage ?? "?"))
        }
        .alert(L("Restore Original"), isPresented: $pendingRestore) {
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Restore"), role: .destructive) { Task { await model.restoreOriginalWallpapers() } }
        } message: {
            Text(L("Restore only wallpaper descriptors GestaltX added, and the first PosterBoard defaults backup. Force-close PosterBoard afterward."))
        }
        .alert(L("GestaltX"), isPresented: Binding(get: { model.message != nil && !model.videosScreenOpen }, set: { if !$0 { model.message = nil } })) {
            Button(L("OK"), role: .cancel) { model.message = nil }
        } message: { Text(model.message ?? "") }
    }
    @ViewBuilder private var installedSection: some View {
        Section {
            if model.scanningInstalledWallpapers {
                HStack(spacing: 12) {
                    ProgressView()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Scanning installed wallpapers…"))
                        Text(L("Reading decrypted PosterBoard descriptors installed by Wallive. Nothing is changed."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 3)
            }
            if !model.installedWallpapers.isEmpty {
                ForEach(model.installedWallpapers) { wallpaper in
                    installedWallpaperRow(wallpaper)
                }
            } else if !model.scanningInstalledWallpapers, let note = model.installedWallpaperNote {
                Label {
                    Text(note).font(.subheadline).foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "photo.on.rectangle.angled").foregroundStyle(.secondary)
                }.padding(.vertical, 2)
            }
            if model.installedWallpapersOnce {
                Button { Task { await model.scanInstalledWallpapers() } } label: {
                    Label(L("Scan Again"), systemImage: "arrow.clockwise")
                }.disabled(model.scanningInstalledWallpapers)
            }
        } header: {
            Text(L("Installed Wallive Wallpapers"))
        } footer: {
            Text(L("Exporting repackages the installed PosterBoard descriptors as a new .tendies archive. It does not decrypt Wallive's encrypted packages."))
        }
    }
    private func installedWallpaperRow(_ wallpaper: InstalledWallpaper) -> some View {
        HStack(spacing: 12) {
            Group {
                if let data = wallpaper.preview, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(uiColor: .tertiarySystemFill))
                        .overlay { Image(systemName: "photo.on.rectangle.angled").foregroundStyle(.secondary) }
                }
            }
            .frame(width: 54, height: 92)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(wallpaper.name).font(.body).lineLimit(2)
                Text(L("Installed in the system"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            Button { Task { await model.exportInstalledWallpaper(wallpaper) } } label: {
                Label(L("Export .tendies"), systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityLabel(L("Export .tendies"))
        }.padding(.vertical, 5)
    }
    @ViewBuilder private var scannedSection: some View {
        Section {
            if model.scanningPackages {
                HStack(spacing: 12) {
                    ProgressView()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Scanning imported wallpapers…"))
                        Text(L("Reading packages already imported into Wallive. Nothing is changed."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 3)
            }
            if !model.scannedPackages.isEmpty {
                ForEach(model.scannedPackages) { package in
                    scannedPackageRow(package)
                }
            } else if !model.scanningPackages, let note = model.scanPackageNote {
                Label {
                    Text(note).font(.subheadline).foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "photo.on.rectangle.angled").foregroundStyle(.secondary)
                }.padding(.vertical, 2)
            }
            if model.scannedPackagesOnce {
                Button { Task { await model.scanImportedPackages() } } label: {
                    Label(L("Scan Again"), systemImage: "arrow.clockwise")
                }.disabled(model.scanningPackages)
            }
        } header: {
            Text(L("Imported in Wallive"))
        } footer: {
            Text(L("Automatically scans wallpaper packages already imported into Wallive on this device. Packages are read-only; exporting does not change Wallive."))
        }
    }
    private func scannedPackageRow(_ package: ScannedWallpaperPackage) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 17, weight: .medium))
                .frame(width: 42, height: 42)
                .facetGlassSurface(cornerRadius: 11)
            VStack(alignment: .leading, spacing: 3) {
                Text(package.name).font(.body).lineLimit(2)
                Text(package.sourceName + " · " + ByteCountFormatter.string(fromByteCount: package.byteCount, countStyle: .file))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Button { Task { await model.exportScannedPackage(package) } } label: {
                Label(L("Export"), systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityLabel(L("Export"))
        }.padding(.vertical, 3)
    }
    @ViewBuilder private func preview(_ pack: WallpaperPack) -> some View {
        if let data = model.previews[pack.id], let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill().clipped()
        } else {
            RoundedRectangle(cornerRadius: 12).fill(Color(uiColor: .tertiarySystemFill))
                .overlay { Image(systemName: "photo.on.rectangle.angled").foregroundStyle(.secondary) }
        }
    }
}
