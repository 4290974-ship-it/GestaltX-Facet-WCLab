// SPDX-License-Identifier: GPL-3.0-only
//
//  FacetTabView.swift
//  GestaltX merge entry point for the Facet 0.2.6 feature set.
//
//  Replaces Facet's own app shell (FacetApp + RootView): it owns the seven
//  ObservableObjects Facet's app used to inject, shows ToolsView inside its own
//  NavigationStack, runs AppModel.bootstrap() once, and uses GestaltX's
//  NeoSpringView (not Facet's) for the full-screen respring cover.
//
//  GestaltX integration (ContentView.swift): add FacetTabView as a direct
//  TabView child, e.g.
//
//      FacetTabView()
//          .tabItem { Label(L("Facet"), systemImage: "paintbrush.pointed.fill") }
//
//  Do not wrap FacetTabView in another NavigationStack: it already owns one.
//  FacetTabView needs no GestaltX private API and no Facet About / Welcome /
//  SandboxToken screens (those are intentionally omitted).
//

import SwiftUI
import Combine

struct FacetTabView: View {
    @StateObject private var model = AppModel()
    @StateObject private var springboard = SpringBoardModel()
    @StateObject private var statusBar = StatusBarModel()
    @StateObject private var tones = ToneModel()
    @StateObject private var iconTheme = IconThemeModel()
    @StateObject private var badges = BadgeModel()
    @StateObject private var homeOrganizer = HomeOrganizerModel()

    /// Guards the one-time bootstrap even if SwiftUI re-runs `.task` for the
    /// same view identity.
    @State private var didBootstrap = false

    var body: some View {
        NavigationStack { ToolsView() }
            .environmentObject(model)
            .environmentObject(springboard)
            .environmentObject(statusBar)
            .environmentObject(tones)
            .environmentObject(iconTheme)
            .environmentObject(badges)
            .environmentObject(homeOrganizer)
            .task {
                guard !didBootstrap else { return }
                didBootstrap = true
                // Equivalent of FacetApp.init's Hotd0g.consumeSavedTokens(),
                // done once before the first scan/tool use. Facet's own token
                // capture UI is omitted, so these tokens can only come from
                // Facet's UserDefaults keys (or a future bridge).
                Hotd0g.consumeSavedTokens()
                await model.bootstrap()
            }
            // GestaltX's NeoSpringView, the same cover ContentView uses for
            // GestaltManager.isRespringing. AppModel.respring() only sets
            // isRespringing = true, so binding dismissal resets it; the extra
            // onDisappear covers a cover torn down without a binding update.
            .fullScreenCover(isPresented: $model.isRespringing) {
                NeoSpringView()
                    .onDisappear {
                        if model.isRespringing { model.isRespringing = false }
                    }
            }
    }
}
