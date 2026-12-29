# Facet 0.2.6 → GestaltX 1.2.4 merge notes (`GestaltX/Modules/Facet/`)

Source: `references/merge_src/Facet_0.2.6/Facet-0.2.6/Sources`.
Scope of this module: Facet 0.2.6 feature screens + their stores, access stack and
silent tone resources, compiled into the existing GestaltX app target through the
`GestaltX/` `PBXFileSystemSynchronizedRootGroup`. No Xcode target/project changes.
No build, simulator or device run was possible on this Windows host; verification
below is static.

## What is included

- `App/` (22 Swift files): `AirDropTool`, `AppModel`, `BadgeTool`, `Brand`,
  `CallToneTool`, `CardExtras`, `CarPlayWallpaperTool`, `FacetBackupsView`
  (Facet's `BackupsView.swift`, renamed), `FacetLog`, `HomeOrganizerTool`,
  `IconBatchView`, `IconThemeTool`, `LiquidGlass`, `LiquidGlassTool`,
  `LockScreenTool`, `SettingsTransfer`, `SpringBoardTool`, `StatusBarTool`,
  `StatusPresets`, `ToolsView`, `WalletCardTool`, `WatchPairingTool`.
- `Core/` (22 Swift files): all of `Sources/Core` — `BadgeStore`, `BinaryPlist`,
  `CardStore`, `CarPlayWallpaperStore`, `CPBitmapTemplate`, `HomeOrganizerStore`,
  `Hotd0g`, `IconLayout`, `IconThemeStore`, `KeypadThemeImportSession`,
  `KeypadThemeStore`, `LockScreenDesign`, `PasscodeThemeErrorText`, `PlistStore`,
  `PortableSettings`, `Skins`, `SpringBoard`, `StatusBarArchive`, `StatusBarStore`,
  `StoredFile`, `ToneStore`, `WalletCard`.
- `Access/` (6 ObjC files): `Hotd0gShim.h/.m`, `StatusBar.h/.m`, `CCBitmapWriter.h/.m`.
  Facet's `CardFace-Bridging-Header.h` is not copied.
- `Resources/` (3 files): `AirBeepStartSilence.caf`, `AirBeepStartSilence.m4a`,
  `AirBeepStopSilence.caf` (byte-identical to Facet's `SilentTones/`). `ToneStore`
  looks them up by name via `Bundle.main`, so they are copied flat into the bundle;
  no `resources` build-phase edits are needed with the synchronized group.
- `FacetTabView.swift`: new entry wrapper (see below).
- This file.

Tools reachable in the Facet tab: Wallet Card Face, AirDrop, Watch Pairing,
Liquid Glass, CarPlay Wallpaper, Passcode Theme, Custom App Icons, AI Home
Organizer, App Badges, Status Bar, Camera, System Tweaks, Call Recording Tones,
Transfer settings, Refresh SpringBoard, and the in-place Backups center.

## What is intentionally omitted

- Facet shell: `CardFaceApp.swift` (`@main`), `RootView.swift` (incl. `BrandMark`),
  `AboutView.swift` (incl. `CreditsView`, `DiagnosticsView`, `SandboxTokenView`),
  `WelcomeView.swift`, `NeoSpringView.swift`, `TemporaryExport.swift`.
- `BadgeIntents.swift` (App Intents / Shortcuts / Control Center badge + respring
  intents) and all of `Sources/Widgets/` (widget extension). No AppIntents/widget
  target in this pass.
- `Sources/Assets.xcassets/` and all `.lproj/Localizable.strings` (GestaltX keeps
  its own asset catalog and 11-locale `Localizable.xcstrings`). No localization
  file was touched by this module; all views call GestaltX's `L(_:)`.
- `Facet.xcodeproj`, `project.yml`, tests, docs, scripts, probes, Info.plist,
  entitlements.
- Facet's duplicate NeoSpring: the wrapper uses GestaltX's `NeoSpringView`.

## Collisions resolved

- `BackupsView` → `FacetBackupsView` (type and file renamed; file was
  `BackupsView.swift`, which also collided in basename with
  `Modules/WCLab/Views/BackupsView.swift`). It is no longer a tab: `ToolsView`
  now has a "Backups" row (utilities section) pushing `FacetBackupsView`.
- `Brand.swift`: removed the top-level `func L(_:)`. `enum Brand` is kept
  (`Brand.name == "Facet"`, used as the Facet navigation title and in Facet
  alerts). Note: `Brand.version`/`Brand.build` now read GestaltX's Info.plist
  values, not Facet 0.2.6's.
- `FacetLog.swift`: kept `FacetLog` (class, observer, append/clear/text); removed
  `ShareSheet`, `LogView` and all `TemporaryExport` references. The "Session Log"
  row was removed from `ToolsView`; GestaltX's log window is the session log UI.
  `FacetLog` currently has no on-screen consumer (it still collects lines; some
  callers also write them to `NSLog`/the device console).
- `ToolsView`: added `import UIKit`; Session Log row replaced by Backups row.
- Extra `import UIKit` added to `CarPlayWallpaperTool.swift`,
  `HomeOrganizerTool.swift`, `IconBatchView.swift`, `Core/HomeOrganizerStore.swift`.
  GestaltX builds with `SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY = YES`
  (Facet's own project did not), and these five files used UIKit types/members
  without importing UIKit. This is a no-op if SwiftUI already re-exports UIKit.
- No top-level `L`, `BackupsView`, `ShareSheet`, `TemporaryExport`, `LogView`,
  `RespringBridge`, `BrandMark`, `WelcomeView`, etc. remain in the module.
- `BadgeModel` is inside `#if !WIDGET_EXTENSION` in `BadgeStore.swift`; the
  GestaltX app target does not define `WIDGET_EXTENSION`, so it is compiled.

## Entry wrapper and GestaltX integration

`FacetTabView` owns `@StateObject`s for `AppModel`, `SpringBoardModel`,
`StatusBarModel`, `ToneModel`, `IconThemeModel`, `BadgeModel`,
`HomeOrganizerModel`; injects all seven with `.environmentObject`; wraps
`NavigationStack { ToolsView() }`; runs `Hotd0g.consumeSavedTokens()` and
`await model.bootstrap()` once via `.task` (guarded by `@State didBootstrap`);
and presents GestaltX's `NeoSpringView` with
`.fullScreenCover(isPresented: $model.isRespringing)`. The cover's binding resets
`isRespringing` on dismissal, and an `.onDisappear` on `NeoSpringView` also sets
`model.isRespringing = false` as a fallback. `AppModel.respring()` still only
sets the flag, so every existing "Refresh SpringBoard" action works unchanged.

`ContentView.swift` already adds it as a direct TabView child:
`FacetTabView().tabItem { Label(L("Facet"), systemImage: "paintbrush.pointed.fill") }.tag(2)`.
Do not wrap it in another `NavigationStack` (it owns one). It references only
`NeoSpringView` and the Facet models — no private ContentView API.

No Facet respring notification bridge is wired: `.facetTriggerRespring` and
`RespringBridge` existed only in the excluded `BadgeIntents.swift`, and no kept
file references them. In-app Refresh SpringBoard is unaffected; shortcut/Control
Center-triggered respring is omitted with the intents.

## Required bridging-header imports

From `GestaltX/GestaltX-Bridging-Header.h` (already added by the lead during this
merge; verified present):

```objc
#import "Modules/Facet/Access/Hotd0gShim.h"
#import "Modules/Facet/Access/StatusBar.h"
#import "Modules/Facet/Access/CCBitmapWriter.h"
```

Without these, Swift references to `hd_*`, `FacetStatusBar*` and `CC*` will not
compile. The `.m` files include their own headers from the same directory.

## Static verification performed

- Scanned 70 non-Facet Swift files in `GestaltX/` (including `Modules/WCLab` and the
  lead's updated `ContentView.swift`) against the 45 module Swift files: **no**
  duplicate top-level type, function or global-variable names, no duplicate
  declarations inside the module, and **no** Swift basename collisions. The only
  remaining top-level extension is Facet's `View.facetGlassSurface` /
  `facetGlassButton` (unique in the repo) and `StatusBarConfig` (Facet type).
- Code-only scan (comments stripped) for every dropped type/symbol/assets
  (`WelcomeView`, `AboutView`, `BrandMark`, `CreditsView`, `SandboxTokenView`,
  `ShareSheet`, `TemporaryExport`, `LogView`, `RespringBridge`,
  `facetTriggerRespring`, `RootView`, `FacetApp`, `BadgeIntents`, `AppMark`,
  `LaunchBackground`, `GitHubMark`): **no references** in kept code. `NeoSpringView`
  is the only excluded-file name used, and refers to GestaltX's view.
- No kept file references an image asset; `ToneStore` is the only
  `Bundle.main.url(forResource:)` user among kept files.
- ObjC: exported Facet symbols are `hd_*`, `FacetStatusBar*`, `CC*` (plus Facet
  `@objc` runtime names `FacetStrict*` / `FacetStatusBar*`); none collide with
  GestaltX or WCLab. `sandbox_extension_consume` is only declared `extern` by the
  Facet shim and WCLab (same system symbol, no duplicate definition).
- Files changed vs Facet source: `Brand.swift`, `FacetLog.swift`,
  `FacetBackupsView.swift` (renamed), `ToolsView.swift`, plus four additional
  `import UIKit` lines (`CarPlayWallpaperTool.swift`, `HomeOrganizerTool.swift`,
  `IconBatchView.swift`, `Core/HomeOrganizerStore.swift`). Everything else is
  byte-identical to the Facet source. Tone resources SHA-256 match Facet's copies.
- Localization keys used by the new Backups row (`"Backups"` and
  `"A backup is created before each write."`) already exist in GestaltX's
  `Localizable.xcstrings` (11 locales). **No new localization key was introduced**,
  so the localization merge does not need an addendum from this module.

## Compile / runtime risks and omissions

1. **No compiler available.** The above is not a build. The one hard external
   compile dependency is the three bridging-header imports above; the lead has
   added them to `GestaltX-Bridging-Header.h`. Swift 5.0 mode, ZIPFoundation
   0.9.20, and every framework used are present in the target.
2. **ZIPFoundation 0.9.20**: `LockScreenDesign.readArchive` calls
   `Archive(data:accessMode:pathEncoding:)`, the API Facet used with its 0.9.21
   pin. GestaltX's built 1.2.4 binary (0.9.20) contains that initializer's symbol,
   so it resolves with the current pin; no version bump is required for compile.
   Behavior with 0.9.20 is untested for keypad theme archives.
3. **Concurrency settings**: GestaltX sets `SWIFT_APPROACHABLE_CONCURRENCY = YES`
   (Facet did not). Expect Swift-5-mode warnings around Facet's `@MainActor`
   statics (`FacetLog.shared` / `FacetLog.formatter` used from nonisolated
   `Hotd0g.installLogger` and `LineCollector.add`); Facet shipped with those same
   patterns. They are not errors in Swift 5 mode, but would need cleanup under
   Swift 6 / warnings-as-errors. No `SWIFT_TREAT_WARNINGS_AS_ERRORS` is set now.
4. **Facet access tokens**: Facet's `Hotd0g` keeps its own `Facet.*` token defaults
   and the shim's plain-bookmark fallback. Facet's Sandbox Token import UI
   (`AboutView.swift`) is omitted, and GestaltX's `SandboxTokenView` writes
   GestaltX's keys, which Facet's `Hotd0g` does not read. Facet tools therefore
   rely on a direct hotd0g grant / bookmark fallback unless a token bridge is added
   later. This is a runtime access risk, not a compile error.
5. **Facet session log UI** (`LogView`) and About/Credits/Diagnostics screens are
   gone; `FacetLog` has no visible consumer and the Diagnostics UI for Wallet /
   SpringBoard / Status Bar / tones is not reachable. The underlying diagnostic
   methods remain in the stores/models.
6. **App Intents / Control Center / widget extension** are omitted
   (`BadgeIntents.swift`, `Sources/Widgets/`): badges and Refresh SpringBoard work
   in-app, but Shortcuts and Control Center controls for them are not available.
   No widget target/entitlements were added.
7. **Deployment**: GestaltX is iOS 26.0+; Facet's iOS 16–25 support is lost (as
   decided). Facet's `#available` guards remain and are harmless at 26.0+.
8. **Info.plist items** are the lead's scope: if the AI Home Organizer must reach
   arbitrary user-supplied HTTP endpoints, `NSAppTransportSecurity` is still
   needed; `.passthm` document handling and PhotosPicker usage may need the
   corresponding Info.plist declarations. Nothing in this module adds them.
9. **Facet assets/branding**: Facet's AppMark/GitHubMark/AppIcon/AccentColor and
   launch background are not used by kept files; the app keeps GestaltX's assets.
   The Facet tab shows GestaltX branding and a "Facet" navigation title.
10. **Possible docs-resource basename collision**: this file
    (`Modules/Facet/MERGE_NOTES.md`) shares its basename with
    `Modules/WCLab/MERGE_NOTES.md`. If Xcode's synchronized root group adds `.md`
    files to Copy Bundle Resources, both would flatten to the same bundle path.
    Rename one notes file or add membership exceptions for the two `.md` files.
    Nothing in the Facet code or its resources depends on this notes file.
