// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import ZIPFoundation

actor CustomizationStore {
    private let storage: URL
    private let device: String
    private let resolver: (@Sendable (String) throws -> URL)?
    private let fm = FileManager.default
    init(storage: URL, device: String, resolver: (@Sendable (String) throws -> URL)? = nil) {
        self.storage = storage; self.device = device; self.resolver = resolver
    }
    private var wallpapers: URL { storage.appendingPathComponent("Wallpapers", isDirectory: true) }
    private func folder(_ id: UUID) -> URL { wallpapers.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func manifest(_ id: UUID) -> URL { folder(id).appendingPathComponent("Pack.plist") }
    private func log(_ message: String) {
        NotificationCenter.default.post(name: Notification.Name("GestaltX.worse_query.log"), object: nil,
                                        userInfo: ["message": message])
    }
    private func access<T>(_ identifier: String, _ operation: (URL) throws -> T) throws -> T {
        if let resolver { return try operation(resolver(identifier)) }
        #if os(iOS) && !targetEnvironment(simulator)
        guard let path = GXCustomizationAccess.container(for: identifier) else {
            throw CustomizationFailure("The device container could not be located. Read again.")
        }
        let handle = GXCustomizationAccess.acquirePath(path)
        guard handle >= 0 else { throw CustomizationFailure("These system settings are not accessible on this device.") }
        defer { worse_query_release(handle) }
        return try operation(URL(fileURLWithPath: path, isDirectory: true))
        #else
        throw CustomizationFailure("Device access is unavailable in the Simulator. Open a plist to explore GestaltX.")
        #endif
    }
    func listWallpapers() throws -> [WallpaperPack] {
        try fm.createDirectory(at: wallpapers, withIntermediateDirectories: true)
        return try fm.contentsOfDirectory(at: wallpapers, includingPropertiesForKeys: nil).compactMap { url in
            guard let id = UUID(uuidString: url.lastPathComponent) else { return nil }
            return try loadPack(id)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    private func loadPack(_ id: UUID) throws -> WallpaperPack {
        try decodePack(Data(contentsOf: manifest(id)), id: id)
    }
    private func decodePack(_ data: Data, id: UUID) throws -> WallpaperPack {
        let pack = try PropertyListDecoder().decode(WallpaperPack.self, from: data)
        guard pack.id == id else { throw CustomizationFailure("The archive contains unsafe paths or links.") }
        return pack
    }
    private func savePack(_ pack: WallpaperPack) throws {
        try CustomizationFiles.saveVerified(pack, to: manifest(pack.id))
    }
    private func installationRecordsURL(_ id: UUID) throws -> URL {
        try CustomizationFiles.checked("WallpaperInstallations/\(id.uuidString).plist", in: storage, missing: true)
    }
    private func installationRecords(_ id: UUID) throws -> [Data] {
        let url = try installationRecordsURL(id)
        guard fm.fileExists(atPath: url.path) else { return [] }
        let records = try PropertyListDecoder().decode([Data].self, from: CustomizationFiles.read(url))
        for record in records { _ = try decodePack(record, id: id) }
        return records
    }
    func deleteImportedWallpaper(_ id: UUID) throws {
        let directory = try CustomizationFiles.checked("Wallpapers/\(id.uuidString)", in: storage, missing: true)
        guard fm.fileExists(atPath: directory.path) else { return }
        let data = try CustomizationFiles.read(CustomizationFiles.checked("Pack.plist", in: directory))
        let pack = try decodePack(data, id: id)
        if !pack.installations.isEmpty || pack.installedDevice != nil {
            var records = try installationRecords(id)
            if !records.contains(data) {
                // Keep complete manifests, including unknown fields and interrupted installations.
                // Multiple snapshots retain ownership if a share receipt reimports the same UUID.
                records.append(data)
                try CustomizationFiles.saveVerified(records, to: installationRecordsURL(id))
            }
        }
        try fm.removeItem(at: directory)
        log("Wallpapers: deleted the imported pack; applied wallpapers and installation records were kept.")
    }
    func importWallpaper(_ source: URL, id: UUID = UUID()) throws -> [WallpaperPack] {
        // Retrying a durable share receipt after interruption must not duplicate
        // an already imported pack. The library is only published when complete.
        if fm.fileExists(atPath: manifest(id).path) { _ = try loadPack(id); return try listWallpapers() }
        let temporary = fm.temporaryDirectory.appendingPathComponent("GX-Wallpaper-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: temporary) }
        try CustomizationArchive.extract(source, into: temporary)
        let packs = try importDescriptors(in: temporary, name: source.deletingPathExtension().lastPathComponent, id: id)
        preserveOriginalArchive(source, id: id)
        return packs
    }
    /// Imports descriptor folders GestaltX generated itself (for example video wallpapers
    /// built from the bundled VideoCAML template). The folder is consumed by the caller.
    func importGeneratedWallpaper(_ directory: URL, name: String, id: UUID = UUID()) throws -> [WallpaperPack] {
        if fm.fileExists(atPath: manifest(id).path) { _ = try loadPack(id); return try listWallpapers() }
        return try importDescriptors(in: directory, name: name, id: id)
    }
    private func importDescriptors(in temporary: URL, name: String, id: UUID) throws -> [WallpaperPack] {
        let descriptors = try WallpaperPackages.descriptors(in: temporary)
        let destination = folder(id)
        try fm.createDirectory(at: wallpapers, withIntermediateDirectories: true)
        let staging = wallpapers.appendingPathComponent(".import-\(UUID().uuidString)", isDirectory: true)
        var saved = false
        defer { if !saved { try? fm.removeItem(at: staging) } }
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        var pack = WallpaperPack(id: id, name: name, descriptors: [])
        for (sourceFolder, provider) in descriptors {
            let name = UUID().uuidString
            let target = staging.appendingPathComponent(name)
            try fm.copyItem(at: sourceFolder, to: target)
            if provider != .mercury { try WallpaperPackages.randomize(target) }
            let files = try CustomizationFiles.tree(target)
            guard !files.isEmpty else { throw CustomizationFailure("This pack contains no compatible wallpapers.") }
            pack.descriptors.append(.init(folder: name, provider: provider))
            if pack.preview == nil, let image = try CustomizationImages.thumbnail(in: target) {
                try image.write(to: staging.appendingPathComponent("Preview.png"), options: .atomic)
                pack.preview = "Preview.png"
            }
        }
        try CustomizationFiles.saveVerified(pack, to: staging.appendingPathComponent("Pack.plist"))
        try fm.moveItem(at: staging, to: destination); saved = true
        log("Wallpapers: imported \(pack.descriptors.count) descriptor(s).")
        return try listWallpapers()
    }

    /// Keep the exact source archive when it is a .tendies/.zip. New imports can
    /// then be exported byte-for-byte; older packs are rebuilt from descriptors.
    private func preserveOriginalArchive(_ source: URL, id: UUID) {
        let ext = source.pathExtension.lowercased()
        guard ext == "tendies" || ext == "zip" else { return }
        let destination = folder(id).appendingPathComponent(ext == "tendies" ? "Original.tendies" : "Original.zip")
        do {
            let values = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, (values.fileSize ?? Int.max) <= CustomizationFiles.maximumFile else { return }
            if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
            try fm.copyItem(at: source, to: destination)
            log("Wallpapers: kept the original archive for export.")
        } catch {
            log("Wallpapers: could not keep the original archive: \(error.localizedDescription)")
        }
    }

    private func originalArchiveURL(_ id: UUID) -> URL? {
        for name in ["Original.tendies", "Original.zip"] {
            let url = folder(id).appendingPathComponent(name)
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  let size = values.fileSize, size > 0, size <= CustomizationFiles.maximumFile else { continue }
            return url
        }
        return nil
    }

    /// Build a .tendies archive from the stored descriptors. This is used for
    /// packs imported before originals were preserved and for generated video
    /// wallpapers, which never had a source archive.
    private func writeExportArchive(_ pack: WallpaperPack, to zipURL: URL) throws {
        let archive = try Archive(url: zipURL, accessMode: .create)
        let root = folder(pack.id)
        try archive.addEntry(with: "descriptors", fileURL: root, compressionMethod: .none)
        for descriptor in pack.descriptors {
            guard UUID(uuidString: descriptor.folder) != nil else {
                throw CustomizationFailure("The archive contains unsafe paths or links.")
            }
            let source = try CustomizationFiles.checked(descriptor.folder, in: root)
            let sourceValues = try source.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard sourceValues.isDirectory == true, sourceValues.isSymbolicLink != true else {
                throw CustomizationFailure("The archive contains unsafe paths or links.")
            }
            let prefix: String
            switch descriptor.provider {
            case .collections: prefix = "collection"
            case .mercury: prefix = "mercury"
            case .video: prefix = "video-descriptor"
            }
            let entryRoot = "descriptors/\(prefix)-\(UUID().uuidString)"
            try archive.addEntry(with: entryRoot, fileURL: source, compressionMethod: .none)
            guard let enumerator = fm.enumerator(at: source,
                                                 includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey],
                                                 options: []) else {
                throw CustomizationFailure("The archive contains unsafe paths or links.")
            }
            let base = Self.normalizedPath(source.path)
            let basePrefix = base.hasSuffix("/") ? base : base + "/"
            for case let url as URL in enumerator {
                let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
                if values.isSymbolicLink == true {
                    throw CustomizationFailure("The archive contains unsafe paths or links.")
                }
                guard values.isDirectory == true || values.isRegularFile == true else { continue }
                let child = Self.normalizedPath(url.path)
                guard child.hasPrefix(basePrefix) else {
                    throw CustomizationFailure("The archive contains unsafe paths or links.")
                }
                let relative = String(child.dropFirst(basePrefix.count))
                guard !relative.isEmpty else { continue }
                _ = try CustomizationFiles.relative(relative)
                try archive.addEntry(with: entryRoot + "/" + relative, fileURL: url,
                                     compressionMethod: values.isDirectory == true ? .none : .deflate)
            }
        }
    }

    private static func normalizedPath(_ path: String) -> String {
        path.hasPrefix("/var/") ? "/private" + path : path
    }

    private func exportFileName(_ raw: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalid = CharacterSet(charactersIn: "/\\:\0").union(.controlCharacters)
        name = name.components(separatedBy: invalid).joined(separator: "-")
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if name.isEmpty { name = "Wallpaper" }
        if name.hasPrefix(".") { name = "Wallpaper" + name }
        if name.count > 80 { name = String(name.prefix(80)) }
        return name + ".tendies"
    }

    /// Export one imported pack for sharing/Files. Packs imported after this
    /// build use the exact original archive; older packs are rebuilt.
    func exportWallpaper(_ id: UUID) throws -> TemporaryExport {
        let pack = try loadPack(id)
        let name = exportFileName(pack.name)
        if let original = originalArchiveURL(id) {
            log("Wallpapers: exporting the original archive for \(pack.name).")
            return try TemporaryExport(fileURL: original, name: name)
        }
        guard !pack.descriptors.isEmpty else {
            throw CustomizationFailure("This pack contains no compatible wallpapers.")
        }
        let work = fm.temporaryDirectory.appendingPathComponent("GX-WallpaperExport-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let zipURL = work.appendingPathComponent("export.tendies")
        try writeExportArchive(pack, to: zipURL)
        let export = try TemporaryExport(fileURL: zipURL, name: name)
        log("Wallpapers: exported \(pack.name) as \(name).")
        return export
    }

    // MARK: - Wallive wallpapers already installed in PosterBoard

    private static func installedWallpaperName(_ date: Date?, id: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let suffix = date.map { formatter.string(from: $0) } ?? String(id.prefix(8))
        return String(format: L("Wallive Wallpaper %@"), suffix)
    }

    /// System-installed Wallive descriptors retain a `Wallive.wallpaper`
    /// reference in their provider content metadata. That marker lets us
    /// distinguish them from Apple's built-in descriptors without touching
    /// Wallive's encrypted package store.
    private static func hasWalliveMarker(in descriptor: URL) -> Bool {
        let fm = FileManager.default
        let userInfoNames = [
            "com.apple.posterkit.provider.contents.userInfo",
            "versions/1/contents/com.apple.posterkit.provider.contents.userInfo",
            "contents/com.apple.posterkit.provider.contents.userInfo"
        ]
        for relative in userInfoNames {
            guard let data = try? Data(contentsOf: descriptor.appendingPathComponent(relative)),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let name = plist["wallpaperRepresentingFileName"] as? String,
                  name.lowercased().contains("wallive") else { continue }
            return true
        }
        for relative in ["versions/1/contents/Wallive.wallpaper", "contents/Wallive.wallpaper", "Wallive.wallpaper"] {
            if fm.fileExists(atPath: descriptor.appendingPathComponent(relative).path) { return true }
        }
        guard let enumerator = fm.enumerator(at: descriptor,
                                             includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey],
                                             options: [.skipsHiddenFiles]) else { return false }
        var visited = 0
        for case let url as URL in enumerator {
            visited += 1
            if visited > 2000 { break }
            if url.lastPathComponent.lowercased() == "wallive.wallpaper" { return true }
            if url.lastPathComponent.lowercased() == "com.apple.posterkit.provider.contents.userInfo",
               let data = try? Data(contentsOf: url),
               let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
               let name = plist["wallpaperRepresentingFileName"] as? String,
               name.lowercased().contains("wallive") {
                return true
            }
        }
        return false
    }

    /// Read installed PosterBoard descriptors that belong to Wallive. The
    /// returned previews are only for selection; export rebuilds a .tendies
    /// archive from the decrypted descriptor files already on the device.
    func installedWallpapers() throws -> [InstalledWallpaper] {
        var found: [InstalledWallpaper] = []
        var seen = Set<String>()
        try access("com.apple.PosterBoard") { root in
            for provider in [WallpaperProvider.collections, .mercury, .video] {
                if found.count >= 24 { break }
                let paths = (try? WallpaperPackages.providerPaths(in: root, provider: provider)) ?? []
                for relative in paths {
                    if found.count >= 24 { break }
                    guard let base = try? CustomizationFiles.checked(relative, in: root),
                          let entries = try? fm.contentsOfDirectory(at: base,
                                                                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey],
                                                                    options: [.skipsHiddenFiles]) else { continue }
                    for entry in entries {
                        if found.count >= 24 { break }
                        guard UUID(uuidString: entry.lastPathComponent) != nil,
                              let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]),
                              values.isDirectory == true, values.isSymbolicLink != true else { continue }
                        let relativePath = relative + "/" + entry.lastPathComponent
                        guard seen.insert(relativePath).inserted, Self.hasWalliveMarker(in: entry) else { continue }
                        let preview: Data?
                        do { preview = try CustomizationImages.thumbnail(in: entry, size: 320) }
                        catch { preview = nil }
                        found.append(InstalledWallpaper(
                            id: relativePath,
                            name: Self.installedWallpaperName(values.contentModificationDate, id: entry.lastPathComponent),
                            relativePath: relativePath,
                            provider: provider,
                            modifiedAt: values.contentModificationDate,
                            preview: preview
                        ))
                    }
                }
            }
        }
        found.sort { lhs, rhs in
            if let left = lhs.modifiedAt, let right = rhs.modifiedAt, left != right { return left > right }
            if lhs.modifiedAt != nil, rhs.modifiedAt == nil { return true }
            if lhs.modifiedAt == nil, rhs.modifiedAt != nil { return false }
            return lhs.id < rhs.id
        }
        log("Installed Wallive wallpapers: found \(found.count).")
        return found
    }

    private func writeInstalledArchive(descriptor source: URL, provider: WallpaperProvider, to zipURL: URL) throws {
        let archive = try Archive(url: zipURL, accessMode: .create)
        try archive.addEntry(with: "descriptors", fileURL: source, compressionMethod: .none)
        let prefix: String
        switch provider {
        case .collections: prefix = "collection"
        case .mercury: prefix = "mercury"
        case .video: prefix = "video-descriptor"
        }
        let entryRoot = "descriptors/\(prefix)-\(UUID().uuidString)"
        try archive.addEntry(with: entryRoot, fileURL: source, compressionMethod: .none)
        guard let enumerator = fm.enumerator(at: source,
                                             includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey],
                                             options: []) else {
            throw CustomizationFailure("This installed wallpaper could not be read.")
        }
        let base = Self.normalizedPath(source.path)
        let basePrefix = base.hasSuffix("/") ? base : base + "/"
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
            if values.isSymbolicLink == true {
                throw CustomizationFailure("The archive contains unsafe paths or links.")
            }
            guard values.isDirectory == true || values.isRegularFile == true else { continue }
            let child = Self.normalizedPath(url.path)
            guard child.hasPrefix(basePrefix) else {
                throw CustomizationFailure("The archive contains unsafe paths or links.")
            }
            let relative = String(child.dropFirst(basePrefix.count))
            guard !relative.isEmpty else { continue }
            _ = try CustomizationFiles.relative(relative)
            try archive.addEntry(with: entryRoot + "/" + relative, fileURL: url,
                                 compressionMethod: values.isDirectory == true ? .none : .deflate)
        }
    }

    func exportInstalledWallpaper(_ wallpaper: InstalledWallpaper) throws -> TemporaryExport {
        let work = fm.temporaryDirectory.appendingPathComponent("GX-InstalledWallpaperExport-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let zipURL = work.appendingPathComponent("export.tendies")
        try access("com.apple.PosterBoard") { root in
            let paths = (try? WallpaperPackages.providerPaths(in: root, provider: wallpaper.provider)) ?? []
            guard paths.contains(where: { wallpaper.relativePath.hasPrefix($0 + "/") }) else {
                throw CustomizationFailure("This installed wallpaper is no longer available. Apply it in Wallive again and rescan.")
            }
            let source = try CustomizationFiles.checked(wallpaper.relativePath, in: root)
            let values = try source.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true, Self.hasWalliveMarker(in: source) else {
                throw CustomizationFailure("This installed wallpaper is no longer available. Apply it in Wallive again and rescan.")
            }
            try writeInstalledArchive(descriptor: source, provider: wallpaper.provider, to: zipURL)
        }
        let export = try TemporaryExport(fileURL: zipURL, name: exportFileName(wallpaper.name))
        log("Wallpapers: exported an installed Wallive wallpaper as \(export.url.lastPathComponent).")
        return export
    }

    func wallpaperPreview(_ id: UUID) throws -> Data? {
        guard let name = try loadPack(id).preview else { return nil }
        return try CustomizationFiles.read(CustomizationFiles.checked(name, in: folder(id)))
    }
    private func stageURL(_ relative: String, root: URL) throws -> URL {
        let target = try installationURL(relative, root: root)
        return target.deletingLastPathComponent().appendingPathComponent(".GestaltX-stage-\(target.lastPathComponent)")
    }
    private func installationURL(_ relative: String, root: URL) throws -> URL {
        let pieces = relative.split(separator: "/").map(String.init)
        guard pieces.count == 8, Array(pieces[0...2]) == ["Library", "Application Support", "PRBPosterExtensionDataStore"],
              Int(pieces[3]) != nil, pieces[4] == "Extensions", pieces[6] == "descriptors",
              WallpaperProvider.collections.identifiers.contains(pieces[5]) || WallpaperProvider.mercury.identifiers.contains(pieces[5]) || WallpaperProvider.video.identifiers.contains(pieces[5]),
              UUID(uuidString: pieces[7]) != nil else { throw CustomizationFailure("The archive contains unsafe paths or links.") }
        return try CustomizationFiles.checked(relative, in: root, missing: true)
    }
    private func removeInstallation(_ entry: WallpaperInstallation, root: URL) throws {
        for url in [try installationURL(entry.relative, root: root), try stageURL(entry.relative, root: root)] {
            guard fm.fileExists(atPath: url.path) else { continue }
            let actual = try CustomizationFiles.tree(url)
            guard actual.allSatisfy({ entry.files[$0.key] == $0.value }),
                  !entry.committed || actual == entry.files else {
                throw CustomizationFailure("This wallpaper was changed outside GestaltX. It was not removed.")
            }
            try fm.removeItem(at: url)
        }
    }
    func applyWallpaper(_ id: UUID) throws -> [WallpaperPack] {
        var pack = try loadPack(id)
        guard pack.installations.isEmpty else { return try listWallpapers() }
        pack.installedDevice = device
        try access("com.apple.PosterBoard") { root in
            do {
                for descriptor in pack.descriptors {
                    guard UUID(uuidString: descriptor.folder) != nil else { throw CustomizationFailure("The archive contains unsafe paths or links.") }
                    let source = try CustomizationFiles.checked(descriptor.folder, in: folder(id))
                    let hashes = try CustomizationFiles.tree(source)
                    for providerPath in try WallpaperPackages.providerPaths(in: root, provider: descriptor.provider) {
                        let relative = providerPath + "/" + UUID().uuidString
                        let target = try installationURL(relative, root: root)
                        let stage = try stageURL(relative, root: root)
                        guard !fm.fileExists(atPath: target.path), !fm.fileExists(atPath: stage.path) else {
                            throw CustomizationFailure("The files changed. Read again before applying.")
                        }
                        // Persist ownership before touching the device, including interrupted copies.
                        pack.installations.append(.init(relative: relative, files: hashes))
                        try savePack(pack)
                        try fm.copyItem(at: source, to: stage)
                        guard try CustomizationFiles.tree(stage) == hashes else {
                            throw CustomizationFailure("The files changed. Read again before applying.")
                        }
                        try fm.moveItem(at: stage, to: target)
                        pack.installations[pack.installations.count-1].committed = true
                        try savePack(pack)
                    }
                }
                try refreshPosterBoard(root)
            } catch {
                let originalError = error
                var remaining: [WallpaperInstallation] = []
                for entry in pack.installations {
                    do { try removeInstallation(entry, root: root) } catch { remaining.append(entry) }
                }
                pack.installations = remaining
                try savePack(pack)
                if !remaining.isEmpty { throw CustomizationFailure("Some files could not be restored. The backup has been kept.") }
                throw originalError
            }
        }
        log("Wallpapers: installed and verified \(pack.installations.count) descriptor folder(s).")
        return try listWallpapers()
    }
    private func refreshPosterBoard(_ root: URL) throws {
        let path = "Library/Preferences/com.apple.PosterBoard.unprotectedUserDefaults.plist"
        let url = try CustomizationFiles.checked(path, in: root, missing: true)
        var values: [String: Any] = [:]
        var before = CustomizationOriginal(data: nil)
        if fm.fileExists(atPath: url.path) {
            let data = try CustomizationFiles.read(url)
            guard let dictionary = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                throw CustomizationFailure("The files changed. Read again before applying.")
            }
            values = dictionary; before = .init(data: data)
        }
        // Gester's refresh flag, merged into existing preferences instead of replacing them.
        values["PBF_RESET_FILE_PROTECTIONS"] = true
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        let writer = CustomizationFileTransaction(root: root, storage: storage.appendingPathComponent("PosterBoardDefaults"), device: device)
        try writer.replace([path: data], expected: [path: before])
    }
    func removeWallpaper(_ id: UUID) throws -> [WallpaperPack] {
        let directory = try CustomizationFiles.checked("Wallpapers/\(id.uuidString)", in: storage, missing: true)
        let hasImport = fm.fileExists(atPath: directory.path)
        let imported = hasImport ? try loadPack(id) : nil
        var packs = try installationRecords(id).map { try decodePack($0, id: id) }
        if let imported { packs.append(imported) }
        guard !packs.isEmpty else { throw CocoaError(.fileReadNoSuchFile) }
        var installations: [WallpaperInstallation] = []
        for pack in packs where !pack.installations.isEmpty {
            guard pack.installedDevice == device else { throw CustomizationFailure("The files changed. Read again before applying.") }
            for entry in pack.installations {
                if let index = installations.firstIndex(where: { $0.relative == entry.relative }) {
                    guard installations[index].files == entry.files else {
                        throw CustomizationFailure("This wallpaper was changed outside GestaltX. It was not removed.")
                    }
                    installations[index].committed = installations[index].committed || entry.committed
                } else {
                    installations.append(entry)
                }
            }
        }
        if !installations.isEmpty {
            try access("com.apple.PosterBoard") { root in
                // Validate every installed folder before deleting the first one.
                for entry in installations {
                    let url = try installationURL(entry.relative, root: root)
                    if fm.fileExists(atPath: url.path), try CustomizationFiles.tree(url) != entry.files, entry.committed {
                        throw CustomizationFailure("This wallpaper was changed outside GestaltX. It was not removed.")
                    }
                }
                for entry in installations { try removeInstallation(entry, root: root) }
            }
        }
        if var pack = imported {
            pack.installations = []
            try savePack(pack)
        }
        let recordsURL = try installationRecordsURL(id)
        if fm.fileExists(atPath: recordsURL.path) { try fm.removeItem(at: recordsURL) }
        if hasImport { try fm.removeItem(at: directory) }
        log("Wallpapers: removed only this pack's tracked additions.")
        return try listWallpapers()
    }

    /// Installation records left after Delete: the pack folder is gone, but
    /// WallpaperInstallations/ still tracks descriptors on the device.
    /// Packs still in Wallpapers/ are excluded so `removeWallpaper` is not used
    /// on them (that API also deletes the library copy).
    private func deletedPackInstallationIDs() throws -> (owned: [UUID], foreign: Bool) {
        let directory = try CustomizationFiles.checked("WallpaperInstallations", in: storage, missing: true)
        guard fm.fileExists(atPath: directory.path) else { return ([], false) }
        let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw CustomizationFailure("The archive contains unsafe paths or links.")
        }
        var owned: [UUID] = []
        var foreign = false
        for url in try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]) {
            guard url.pathExtension.lowercased() == "plist",
                  let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { continue }
            let packFolder = try CustomizationFiles.checked("Wallpapers/\(id.uuidString)", in: storage, missing: true)
            if fm.fileExists(atPath: packFolder.path) { continue }
            let snapshots = try installationRecords(id).map { try decodePack($0, id: id) }
            if snapshots.contains(where: { !$0.installations.isEmpty && $0.installedDevice == device }) {
                owned.append(id)
            } else if snapshots.contains(where: { !$0.installations.isEmpty && $0.installedDevice != nil && $0.installedDevice != device }) {
                foreign = true
            }
        }
        return (owned.sorted { $0.uuidString < $1.uuidString }, foreign)
    }

    func hasRestorableWallpapers() throws -> Bool {
        if try listWallpapers().contains(where: { $0.isApplied && ($0.installedDevice == nil || $0.installedDevice == device) }) {
            return true
        }
        if try !deletedPackInstallationIDs().owned.isEmpty { return true }
        return posterBoardDefaultsJournalHasOriginals()
    }

    private func posterBoardDefaultsTransaction(root: URL) -> CustomizationFileTransaction {
        CustomizationFileTransaction(root: root, storage: storage.appendingPathComponent("PosterBoardDefaults"), device: device)
    }

    private func posterBoardDefaultsJournalHasOriginals() -> Bool {
        let url = storage.appendingPathComponent("PosterBoardDefaults/Originals.plist")
        guard fm.fileExists(atPath: url.path),
              let journal = try? PropertyListDecoder().decode(CustomizationJournal.self, from: Data(contentsOf: url)),
              journal.device == device else { return false }
        return !journal.originals.isEmpty
    }

    /// Removes GestaltX-installed wallpaper descriptors and restores the first PosterBoard defaults backup.
    func restoreOriginalWallpapers() throws -> [WallpaperPack] {
        let packs = try listWallpapers()
        let owned = packs.filter { $0.isApplied && ($0.installedDevice == nil || $0.installedDevice == device) }
        let leftover = try deletedPackInstallationIDs()
        let foreign = leftover.foreign || packs.contains { $0.isApplied && $0.installedDevice != nil && $0.installedDevice != device }
        guard !owned.isEmpty || !leftover.owned.isEmpty || posterBoardDefaultsJournalHasOriginals() else {
            if foreign { throw CustomizationFailure("These wallpapers were applied on a different device. They were not removed.") }
            throw CustomizationFailure("There is nothing to restore.")
        }
        // Deleted packs: reuse removeWallpaper, which reads WallpaperInstallations/ and
        // uninstalls those descriptors without requiring the library folder to still exist.
        for id in leftover.owned {
            _ = try removeWallpaper(id)
        }
        try access("com.apple.PosterBoard") { root in
            for pack in owned {
                for entry in pack.installations {
                    let url = try installationURL(entry.relative, root: root)
                    if fm.fileExists(atPath: url.path), try CustomizationFiles.tree(url) != entry.files, entry.committed {
                        throw CustomizationFailure("This wallpaper was changed outside GestaltX. It was not removed.")
                    }
                }
            }
            for pack in owned {
                for entry in pack.installations { try removeInstallation(entry, root: root) }
            }
            let writer = posterBoardDefaultsTransaction(root: root)
            if writer.hasOriginals { try writer.restore() }
            // Drop the first-backup journal so Restore Original disables until the next apply.
            let journalURL = storage.appendingPathComponent("PosterBoardDefaults/Originals.plist")
            if fm.fileExists(atPath: journalURL.path) { try fm.removeItem(at: journalURL) }
        }
        for pack in owned {
            var updated = pack
            updated.installations = []
            updated.installedDevice = nil
            try savePack(updated)
        }
        log("Wallpapers: restored original PosterBoard files and removed GestaltX-added descriptors.")
        return try listWallpapers()
    }
}

struct InstalledWallpaper: Identifiable, Sendable {
    let id: String
    let name: String
    let relativePath: String
    let provider: WallpaperProvider
    let modifiedAt: Date?
    let preview: Data?
}

// MARK: - Packages already imported into Wallive

struct ScannedWallpaperPackage: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let path: String
    let accessRoot: String
    let sourceName: String
    let byteCount: Int64
    let modifiedAt: Date?
}

struct ScannedWallpaperReport: Sendable {
    let packages: [ScannedWallpaperPackage]
    let errors: [String]
}

/// Read-only discovery of wallpaper packs already imported into Wallive. This
/// does not import, install, or modify anything in Wallive; it only locates its
/// TendiesPackages store so the same archives can be exported from the Lab.
enum ScannedWallpaperScanner {
    private static let knownIdentifiers: Set<String> = [
        "com.funnnew.ios.skep.worker",
        "com.mutually.wallpaper",
        "com.ezt.wallpp.hd4k"
    ]
    private static let packageExtensions: Set<String> = ["tendies", "wallive"]
    private static let maximumPackages = 200
    private static let maximumPackageSize = 2 * 1024 * 1024 * 1024

    static func scan() -> ScannedWallpaperReport {
        let raw = GXCustomizationAccess.launchApplicationInventory(true)
        let apps = raw["applications"] as? [[String: Any]] ?? []
        var candidates: [(id: String, name: String, hint: String?)] = []
        var seenApplications = Set<String>()
        for item in apps {
            if let installed = item["installed"] as? NSNumber, !installed.boolValue { continue }
            guard let identifier = item["identifier"] as? String, !identifier.isEmpty else { continue }
            let displayName = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let loweredName = displayName.lowercased()
            let loweredID = identifier.lowercased()
            guard knownIdentifiers.contains(identifier) || loweredName.contains("wallive") || loweredID.contains("wallive") else {
                continue
            }
            guard seenApplications.insert(identifier).inserted else { continue }
            candidates.append((identifier, displayName.isEmpty ? identifier : displayName, item["container"] as? String))
        }

        var packages: [ScannedWallpaperPackage] = []
        var errors: [String] = []
        var seenPaths = Set<String>()
        var seenRoots = Set<String>()
        for candidate in candidates {
            let container = GXCustomizationAccess.applicationContainer(for: candidate.id, hint: candidate.hint)
                ?? GXCustomizationAccess.resolveDataContainer(for: candidate.id)
            guard let container else {
                errors.append("\(candidate.name): data container unavailable")
                continue
            }
            var roots = [normalize(container)]
            roots.append(contentsOf: GXCustomizationAccess.applicationGroupContainers(for: candidate.id).values.map { normalize($0) })
            for root in roots {
                guard seenRoots.insert(root).inserted else { continue }
                let lease = GXCustomizationAccess.acquirePath(root)
                guard lease >= 0 else {
                    errors.append("\(candidate.name): access denied for \(root)")
                    continue
                }
                defer { worse_query_release(lease) }
                for directory in importDirectories(under: root) {
                    let remaining = maximumPackages - packages.count
                    if remaining <= 0 { break }
                    for package in packageFiles(in: directory, accessRoot: root, sourceName: candidate.name, limit: remaining)
                    where seenPaths.insert(package.path).inserted {
                        packages.append(package)
                    }
                }
            }
        }
        packages.sort { lhs, rhs in
            if let left = lhs.modifiedAt, let right = rhs.modifiedAt, left != right { return left > right }
            if lhs.modifiedAt != nil, rhs.modifiedAt == nil { return true }
            if lhs.modifiedAt == nil, rhs.modifiedAt != nil { return false }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        return ScannedWallpaperReport(packages: packages, errors: errors)
    }

    static func export(_ package: ScannedWallpaperPackage) throws -> TemporaryExport {
        let root = package.accessRoot.hasSuffix("/") ? package.accessRoot : package.accessRoot + "/"
        guard package.path.hasPrefix(root) else {
            throw CustomizationFailure("This package is no longer available.")
        }
        let lease = GXCustomizationAccess.acquirePath(package.accessRoot)
        guard lease >= 0 else {
            throw CustomizationFailure("The wallpaper package could not be read.")
        }
        defer { worse_query_release(lease) }
        let url = URL(fileURLWithPath: package.path)
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size > 0, size <= maximumPackageSize else {
            throw CustomizationFailure("This package is no longer available.")
        }
        let sourceExtension = url.pathExtension.lowercased()
        let fileExtension = packageExtensions.contains(sourceExtension) ? sourceExtension : "tendies"
        return try TemporaryExport(fileURL: url, name: exportName(package.name, fileExtension: fileExtension))
    }

    private static func normalize(_ path: String) -> String {
        path.hasPrefix("/var/") ? "/private" + path : path
    }

    private static func isRealDirectory(_ path: String) -> Bool {
        guard let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else {
            return false
        }
        return values.isDirectory == true && values.isSymbolicLink != true
    }

    /// Fast known locations first; if Wallive changes its layout, fall back to a
    /// bounded breadth-first search for its package-store folder.
    private static func importDirectories(under root: String) -> [String] {
        let known = [
            "TendiesPackages",
            "Documents/TendiesPackages",
            "Library/Application Support/TendiesPackages",
            "Library/Application Support/Wallive/TendiesPackages",
            "Library/Caches/TendiesPackages",
            "tmp/TendiesPackages"
        ]
        var found: [String] = []
        var visited = Set<String>()
        for relative in known {
            let path = root + "/" + relative
            if isRealDirectory(path), visited.insert(path).inserted { found.append(path) }
        }
        if !found.isEmpty { return found }

        let fm = FileManager.default
        let storeNames: Set<String> = ["tendiespackages", "importedtendiespackages", "importedtendies"]
        var queue: [(String, Int)] = [(root, 0)]
        var inspected = 0
        while !queue.isEmpty, inspected < 1200, found.count < 8 {
            let (directory, depth) = queue.removeFirst()
            inspected += 1
            guard let entries = try? fm.contentsOfDirectory(at: URL(fileURLWithPath: directory),
                                                            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                                                            options: [.skipsHiddenFiles]) else { continue }
            for entry in entries {
                guard let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                      values.isDirectory == true, values.isSymbolicLink != true else { continue }
                let name = entry.lastPathComponent.lowercased()
                if storeNames.contains(name) {
                    if visited.insert(entry.path).inserted { found.append(entry.path) }
                    continue
                }
                if depth < 3 { queue.append((entry.path, depth + 1)) }
            }
        }
        return found
    }

    private static func packageFiles(in directory: String, accessRoot: String, sourceName: String, limit: Int) -> [ScannedWallpaperPackage] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: URL(fileURLWithPath: directory),
                                             includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey],
                                             options: [.skipsHiddenFiles]) else { return [] }
        var packages: [ScannedWallpaperPackage] = []
        for case let url as URL in enumerator {
            if packages.count >= limit { break }
            guard packageExtensions.contains(url.pathExtension.lowercased()) else { continue }
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  let size = values.fileSize, size > 0, size <= maximumPackageSize else { continue }
            let stem = url.deletingPathExtension().lastPathComponent
            packages.append(ScannedWallpaperPackage(
                id: url.path,
                name: stem.isEmpty ? url.lastPathComponent : stem,
                path: url.path,
                accessRoot: accessRoot,
                sourceName: sourceName,
                byteCount: Int64(size),
                modifiedAt: values.contentModificationDate
            ))
        }
        return packages
    }

    private static func exportName(_ raw: String, fileExtension: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalid = CharacterSet(charactersIn: "/\\:\0").union(.controlCharacters)
        name = name.components(separatedBy: invalid).joined(separator: "-")
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if name.isEmpty { name = "Wallpaper" }
        if name.hasPrefix(".") { name = "Wallpaper" + name }
        if name.count > 80 { name = String(name.prefix(80)) }
        return name + "." + fileExtension
    }
}
