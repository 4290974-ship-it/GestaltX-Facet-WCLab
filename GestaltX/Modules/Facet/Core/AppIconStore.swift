// SPDX-License-Identifier: GPL-3.0-only
//
//  AppIconStore.swift
//  Real app icons for the Liquid Glass scanner.
//
//  Icons for the supported apps are bundled (App Store listing artwork, fetched
//  at build time). Other installed apps can be looked up by bundle ID through
//  Apple's public lookup API. The lookup is opt-out and results are cached in
//  GestaltX's own Application Support directory.
//

import Foundation
import UIKit
import Combine
import SwiftUI

struct LiquidGlassAppIcon: View {
    let image: UIImage?
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: size * 0.237, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemFill))
                Image(systemName: "app")
                    .font(.system(size: size * 0.42, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.237, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.237, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .accessibilityHidden(true)
    }
}

@MainActor
final class AppIconStore: ObservableObject {
    @Published private(set) var icons: [String: UIImage] = [:]
    @Published private(set) var names: [String: String] = [:]

    /// App Store listing artwork bundled with GestaltX for the one-tap capable
    /// apps. The lookup API's artwork is keyed by the app's store bundle ID.
    static let bundledResources: [String: String] = [
        "com.tencent.xin": "lg-app-wechat",
        "com.tencent.mqq": "lg-app-qq",
        "com.atebits.Tweetie2": "lg-app-x",
        "com.sina.weibo": "lg-app-weibo",
        "com.taobao.taobao4iphone": "lg-app-taobao",
        "com.xingin.discover": "lg-app-xiaohongshu",
        "tv.danmaku.bilianime": "lg-app-bilibili",
        "com.bilibili.inter": "lg-app-bilibili",
        "com.dianping.dpscope": "lg-app-dianping",
        "com.zhiliaoapp.musically": "lg-app-tiktok",
        "com.ss.iphone.ugc.Ame": "lg-app-tiktok",
    ]

    /// Used when LaunchServices cannot return a localized name for a
    /// sideloaded or restricted app. Other names come from the App Store
    /// lookup that already supplies the icons.
    static let bundledNames: [String: String] = [
        "com.tencent.xin": "微信",
        "com.tencent.mqq": "QQ",
        "com.atebits.Tweetie2": "X",
        "com.sina.weibo": "微博",
        "com.taobao.taobao4iphone": "淘宝",
        "com.xingin.discover": "小红书",
        "tv.danmaku.bilianime": "哔哩哔哩",
        "com.bilibili.inter": "哔哩哔哩",
        "com.dianping.dpscope": "大众点评",
        "com.zhiliaoapp.musically": "TikTok",
        "com.ss.iphone.ugc.Ame": "TikTok",
        "com.ss.iphone.ugc.Aweme": "抖音",
        "com.soda.music": "汽水音乐",
        "com.tencent.jkchess": "金铲铲之战",
        "com.360buy.jdmobile": "京东",
        "com.tencent.ied.app.lolbible": "掌上英雄联盟",
        "com.meituan.imeituan": "美团",
        "com.phoenix.video": "红果短剧"
    ]

    private var loading: Set<String> = []
    private var attempted: Set<String> = []
    private let cacheDirectory: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        cacheDirectory = base
            .appendingPathComponent("GestaltX", isDirectory: true)
            .appendingPathComponent("AppIcons", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        // The supported apps never wait for network access.
        for (bundleID, resource) in Self.bundledResources {
            if let image = Self.loadBundled(resource) {
                icons[bundleID] = image
            }
        }
        if let data = try? Data(contentsOf: cacheDirectory.appendingPathComponent("store-names.json")),
           let stored = try? JSONDecoder().decode([String: String].self, from: data) {
            names = stored
        }
        for (bundleID, name) in Self.bundledNames { names[bundleID] = name }
    }

    func load(bundleIDs: [String], allowNetwork: Bool) {
        let wanted = Set(bundleIDs)
        for bundleID in wanted where icons[bundleID] == nil {
            if let image = Self.loadCached(bundleID, in: cacheDirectory) {
                icons[bundleID] = image
            }
        }
        guard allowNetwork else { return }
        let need = wanted.filter {
            (icons[$0] == nil || names[$0] == nil) && !attempted.contains($0) && !loading.contains($0)
        }
        guard !need.isEmpty else { return }
        loading.formUnion(need)
        attempted.formUnion(need)
        let ids = Array(need)
        Task.detached(priority: .utility) { [weak self] in
            let fetched = await AppIconLoader.fetch(bundleIDs: ids)
            await MainActor.run {
                guard let self else { return }
                for (bundleID, data) in fetched.icons {
                    if let image = UIImage(data: data) {
                        self.icons[bundleID] = image
                        Self.writeCache(data, bundleID: bundleID, in: self.cacheDirectory)
                    }
                }
                for (bundleID, rawName) in fetched.names {
                    let name = Self.cleanedName(rawName)
                    if !name.isEmpty { self.names[bundleID] = name }
                }
                Self.writeNames(self.names, in: self.cacheDirectory)
                for bundleID in ids { self.loading.remove(bundleID) }
            }
        }
    }

    private static func loadBundled(_ resource: String) -> UIImage? {
        let names = [resource + ".png"]
        for name in names {
            if let url = Bundle.main.url(forResource: resource, withExtension: "png")
                ?? Bundle.main.url(forResource: name, withExtension: nil)
                ?? Bundle.main.url(forResource: resource, withExtension: "png",
                                   subdirectory: "LiquidGlassAppIcons") {
                if let image = UIImage(contentsOfFile: url.path) { return image }
            }
        }
        return nil
    }

    private static func cacheURL(_ bundleID: String, in directory: URL) -> URL {
        let safe = bundleID.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        return directory.appendingPathComponent(safe + ".img")
    }

    private static func loadCached(_ bundleID: String, in directory: URL) -> UIImage? {
        let url = cacheURL(bundleID, in: directory)
        guard let data = try? Data(contentsOf: url), data.count <= 2 * 1024 * 1024 else { return nil }
        return UIImage(data: data)
    }

    private static func writeCache(_ data: Data, bundleID: String, in directory: URL) {
        guard data.count <= 2 * 1024 * 1024 else { return }
        try? data.write(to: cacheURL(bundleID, in: directory), options: .atomic)
    }

    private static func writeNames(_ names: [String: String], in directory: URL) {
        guard let data = try? JSONEncoder().encode(names) else { return }
        try? data.write(to: directory.appendingPathComponent("store-names.json"), options: .atomic)
    }

    private static func cleanedName(_ raw: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for separator in [" - ", " — ", " – "] {
            if let range = name.range(of: separator) {
                let head = String(name[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                if head.count >= 2 { name = head; break }
            }
        }
        if let dash = name.firstIndex(of: "-") {
            let head = String(name[..<dash]).trimmingCharacters(in: .whitespacesAndNewlines)
            if head.count >= 2, head.count <= 12 { name = head }
        }
        return name
    }
}

private enum AppIconLoader {
    private struct Lookup: Decodable {
        let results: [Item]
    }

    private struct Item: Decodable {
        let bundleId: String
        let artworkUrl512: String?
        let artworkUrl100: String?
        let trackName: String?
    }

    struct Assets: Sendable {
        var icons: [String: Data] = [:]
        var names: [String: String] = [:]
    }

    static func fetch(bundleIDs: [String]) async -> Assets {
        var assets = Assets()
        guard !bundleIDs.isEmpty else { return assets }
        var remaining = Set(bundleIDs)
        // The CN and US storefronts cover the apps supported by this tool and
        // most other region-specific apps without needing a region picker.
        for country in ["cn", "us"] where !remaining.isEmpty {
            let ids = Array(remaining).sorted()
            for chunkStart in stride(from: 0, to: ids.count, by: 40) {
                let chunk = Array(ids[chunkStart..<min(chunkStart + 40, ids.count)])
                let items = await lookup(chunk, country: country)
                for item in items where remaining.contains(item.bundleId) {
                    if assets.names[item.bundleId] == nil, let name = item.trackName, !name.isEmpty {
                        assets.names[item.bundleId] = name
                    }
                    if assets.icons[item.bundleId] == nil,
                       let route = item.artworkUrl512 ?? item.artworkUrl100,
                       let url = URL(string: route),
                       let data = await download(url),
                       data.count > 128, data.count <= 2 * 1024 * 1024 {
                        assets.icons[item.bundleId] = data
                    }
                    if assets.names[item.bundleId] != nil, assets.icons[item.bundleId] != nil {
                        remaining.remove(item.bundleId)
                    }
                }
                if remaining.isEmpty { break }
            }
        }
        return assets
    }

    private static func lookup(_ bundleIDs: [String], country: String) async -> [Item] {
        var components = URLComponents(string: "https://itunes.apple.com/lookup")
        components?.queryItems = [
            URLQueryItem(name: "bundleId", value: bundleIDs.joined(separator: ",")),
            URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "entity", value: "software"),
        ]
        guard let url = components?.url else { return [] }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("GestaltX/1.2.4", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let lookup = try? JSONDecoder().decode(Lookup.self, from: data) else { return [] }
        return lookup.results
    }

    private static func download(_ url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
