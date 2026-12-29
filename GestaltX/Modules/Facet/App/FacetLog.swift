// SPDX-License-Identifier: GPL-3.0-only
//
//  FacetLog.swift
//  App-wide, timestamped session log, in GestaltX's
//  "[HH:mm:ss] [tag] message" plain-line shape.
//
//  GestaltX merge: FacetLog is kept as the in-memory collector used by the
//  ported Facet stores and AppModel. Facet's LogView and its ShareSheet /
//  TemporaryExport helpers are intentionally omitted: GestaltX already owns
//  ShareSheet and TemporaryExport, and GestaltX's own log window is the
//  session log UI. No kept Facet file refers to LogView or ShareSheet.
//

import SwiftUI
import UIKit
import Combine

@MainActor
final class FacetLog: ObservableObject {
    static let shared = FacetLog()

    @Published private(set) var lines: [String] = []
    private let capacity = 1200
    private var observer: NSObjectProtocol?

    private init() {
        // The hotd0g access layer forwards every step over this notification
        // (connected / bootstrap / carrier / grant / lease …), so the session
        // log reads like GestaltX's [worse_query] lines.
        observer = NotificationCenter.default.addObserver(
            forName: Notification.Name("CardFace.access.log"),
            object: nil,
            queue: nil
        ) { note in
            guard let message = note.userInfo?["message"] as? String else { return }
            FacetLog.shared.append("[hotd0g] \(message)")
        }
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    /// Append one line from any thread.
    nonisolated func append(_ text: String) {
        let line = "[\(Self.formatter.string(from: .now))] \(text)"
        Task { @MainActor in
            self.lines.append(line)
            if self.lines.count > self.capacity {
                self.lines.removeFirst(self.lines.count - self.capacity)
            }
        }
    }

    func clear() { lines.removeAll() }

    var text: String { lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n") }
}
