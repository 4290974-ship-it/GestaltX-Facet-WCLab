// SPDX-License-Identifier: GPL-3.0-only
//
//  LiquidGlassLocalization.swift
//  The ported GPL adapters use LGH(key, args...) for their diagnostics. These
//  strings stay as their original Chinese source text; the main GestaltX UI uses
//  L(_:) and the tracked Facet catalog. Keeping the adapter strings on a separate
//  name avoids adding ~170 unreviewed diagnostic keys to the localization audit.
//

import Foundation

func LGH(_ key: String) -> String { key }

func LGH(_ key: String, _ first: CVarArg, _ rest: CVarArg...) -> String {
    var arguments: [CVarArg] = [first]
    arguments.append(contentsOf: rest)
    return String(format: key, arguments: arguments)
}
