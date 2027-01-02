// SPDX-License-Identifier: GPL-3.0-only
//
//  LiquidGlassLocalization.swift
//  The ported GPL adapters use L(key, args...) for their diagnostics. GestaltX's
//  base L(_:) remains untouched; this overload only serves the variadic calls.
//

import Foundation

func L(_ key: String, _ first: CVarArg, _ rest: CVarArg...) -> String {
    var arguments: [CVarArg] = [first]
    arguments.append(contentsOf: rest)
    return String(format: L(key), arguments: arguments)
}
