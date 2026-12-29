// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 huamidev
//
//  WCLabSupport.swift
//  Minimal shared support for the WeChat Lab module.
//
//  WCLab's original Sound/CustomizationSupport.swift defined
//  `CustomizationFailure` (and `CustomizationFiles`), which collides with
//  GestaltX's own `CustomizationFailure` in CustomizationFiles.swift. The sound
//  stack is not ported (GestaltX's App Sound Library replaces it); only the error
//  type was needed by the Easter-egg editor, so it lives here as `WCLabFailure`.
//

import Foundation

/// Failure with a user-readable message, localized through the string catalog.
struct WCLabFailure: LocalizedError {
    let message: String
    init(_ message: String.LocalizationValue) { self.message = String(localized: message) }
    var errorDescription: String? { message }
}
