// SPDX-License-Identifier: GPL-3.0-only
//
//  Brand.swift
//  App name and links.
//
//  GestaltX merge: the L(_:) localization helper that lived here in Facet is
//  intentionally omitted; GestaltX declares the module-wide L(_:) in
//  Localization.swift and both share the same key-based NSLocalizedString
//  behaviour. Brand is kept as the Facet tab's title/identity.
//

import Foundation

enum Brand {
    static let name = "Facet"
    static let developer = "huamidev"
    static let github = URL(string: "https://github.com/huami1314/Facet")!

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    }
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    /// Upstream compatibility string, kept in one place.
    static let osRange = "iOS 16.0 – 27.3"
}
