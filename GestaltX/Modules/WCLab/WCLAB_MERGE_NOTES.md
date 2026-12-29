# WCLab 2.0.5 → GestaltX 1.2.4 merge notes (`GestaltX/Modules/WCLab`)

Source: `references/merge_src/WCLab/WCLab-2.0.5` (GPL-3.0-only, © 2026 huamidev).
Target: `GestaltX` app target (iOS 26.0, Swift 5.0, synchronized root group — new files are
compiled automatically, no Xcode target or pbxproj change was made).

No compiler or Xcode is available on the build host, so this module was verified by static
review only. **It has not been built or run on a device.**

## Entry point and navigation

- `WeChatLabRootView` (`Views/ContentView.swift:30`) is the module root. It owns the
  `WCLabStore` and one `NavigationStack`; `.environmentObject(store)` is applied to that stack.
- WCLab's four-tab shell was removed. GestaltX now shows `WeChatLabRootView()` directly as its
  own tab (`GestaltX/ContentView.swift`, label `L("WeChat")`, tag 3), so there is no nested
  `NavigationStack` in the current wiring.
- Home form sections: WeChat, cache read/lock, Dynamic Config (`+ Menu`), Personalization
  (Chat Easter Eggs only), Featured Experiments (33-feature curated catalog), Experiment Config
  (Remote & Local Config, Feature Filter), Hot Update, **Lab Tools** (Keys, Backups, Log).
- `KeyExplorerView`, `WCBackupsView` and `WCLabLogView` are pushed from the "Lab Tools" section
  (previously separate tabs).
- Session Log link is kept; the view was renamed `WCLabLogView` (GestaltX has its own
  `SessionLogView`).
- Share/export is kept: `ShareURLItem` + `WCShareSheet` (renamed from `ShareSheet`, which
  GestaltX already declares), used for config export and hot-update backup.
- `onOpenURL` is kept only for `.json` file URLs, so GestaltX's plist/wallpaper share imports
  aren't swallowed. It only fires while the module view is in the hierarchy; the in-app
  "Import Experiment Config" picker is the reliable path. Open-in JSON may still be captured
  by GestaltX's own `DirectFileImports` handler in `ContentView.swift` — routing that to this
  module (if wanted) is a shell/Info.plist decision for the lead.

## Files

Included (all under `GestaltX/Modules/WCLab/`):

| Area | Files |
| --- | --- |
| `Core/` | `ExptStore.{h,m}`, `WCLabCrypto.{h,m}`, `WCLabDynaCfg.{h,m}`, `WCLabExptEngine.{h,m}`, `WCLabHotUpdate.{h,m}`, `WCLSDatabase.{h,m}`, `WCLSParser.{h,m}`, `WCSandbox.{h,m}`, `WCHotd0g.h`, **replacement** `WCHotd0g.m`, `worse_query.h` (declarations only) |
| `Models/` | `LabModels.swift`, `WCLabStore.swift` |
| `Egg/` | `EggConfig.swift`, `EggXML.swift`, `WCEggStore.swift`, `WCEggView.swift` |
| `Views/` | `ContentView.swift` (adapted root shell), `KeyExplorerView.swift`, `BackupsView.swift` (now `WCBackupsView`), `Compat.swift`, `DocumentPicker.swift`, `PhotoPicker.swift` |
| Module root | `WCLabSupport.swift` (minimal `WCLabFailure`), `MERGE_NOTES.md` |
| `Resources/` | `WCLabFeatures.json` (33 features / 5 categories / 40 keys), `WCLab-GPL-3.0.txt` |

Not copied (dropped by decision): `Sources/WCLabApp.swift` (`@main`), `Sources/Bridge.h`,
`Sources/Assets.xcassets`, `Views/AboutView.swift`, `Views/Onboarding.swift`,
`Views/StarPrompt.swift`, `Views/SandboxSettingsView.swift`, `Sound/**`, `Launch/**`,
`Resources/InfoPlist.xcstrings`, `Resources/Localizable.xcstrings`, all tests/docs/project
files. No `.lproj`, `.xcstrings` or asset catalog exists in this module.

Feature-by-feature:

- **Kept:** WeChat experiment engine (PBCoder/protobuf `mmexpt` read/patch/encode, synthetic
  expt IDs, per-key snapshots, atomic write + read-back verify + backups), 33-feature curated
  catalog + remote catalog sync (fixed `wclab` release URL, user-editable), WCCC-compatible
  AES/plain/Base64 config import and encrypted/plain export, key explorer (add/edit/remove/
  verify), experiment-cache backups (manual + auto, 15 newest), cache lock/unlock, hot-update
  inspect/backup/restore/clear, dynamic config / `+ Menu`, chat Easter-egg editor + official
  restore, multi-account ("All accounts" or one) and WeChat clone/container selection, session
  log, feature filter, `+ Menu` restore.
- **Dropped (GestaltX wins):** WeChat notification-sound replacement (`WCSoundView` /
  `WCSoundStore` / WCLab's `AppSound*` copies) — use GestaltX's App Sound Library; WeChat
  launch-image replacement (`WCLaunchView` / `WCLaunchStore` / WCLab's `LaunchArtwork*` copies)
  — use GestaltX's App Launch Images; About/Credits/Compatibility/License screens — use
  GestaltX's About; Onboarding/StarPrompt/Sandbox settings/token UI — use GestaltX's own
  access UI; WCLab tab shell, global Backups/Session Log, `Compat` iOS 16 shims keep the
  original helper (`EmptyStatePlaceholder`/`SearchEmptyPlaceholder`/
  access UI; WCLab's four-tab shell and its global Backups/Session Log/About tabs.
  `Views/Compat.swift` **was kept** because the kept views use its helpers
  (`EmptyStatePlaceholder`, `SearchEmptyPlaceholder`, `compatListSectionSpacing`); its iOS 16
  fallbacks are simply unused at GestaltX's iOS 26 minimum.
- **Removed intentionally:** WCLab's shipped `WCHotd0g.m` transport (broken carrier on iOS
  27.3 final), WCLab's `worse_query.m`, WCLab's own `sandboxTokens.v1` UI/auto-consume
  (`WCLabApp` was the only caller of `WCConsumeSavedSandboxTokens()`; GestaltX consumes its own
  tokens at launch via `GXSandboxToken`). The legacy `WCSandbox.m` token functions and
  `WCEscaperMethod` selector remain compiled as fallback code, but nothing in the UI calls the
  token import or route switcher. `WCEscaperMethodSelected()` defaults to `hotd0g`, which is
  now the GestaltX adapter; `WCGrantViaGroups` still uses App Group + `worse_query()` only as
  a fallback after the adapter fails.
- **Not ported at all:** WCLab's own `Core/worse_query.m` (GestaltX's is compiled and linked;
  `WCSandbox.m`/`WCHotd0g.m` call the same `worse_query()` / `worse_query_release()` symbols).
  `WCLSParser`/`WCLSDatabase` were kept despite the audit's "drop" recommendation because the
  lead's decision keeps them and `WCSandbox.m`'s LaunchServices-database fallback calls
  `WCLaunchServicesApps()`; they are uniquely prefixed (`WCLS*`) and do not duplicate GestaltX's
  `GXLaunchServices*` symbols.
- **Not implemented:** `WCHotd0gGrantFID` (no external callers; returns `-1` with a method
  message). LocalStorage `fid=` routing is handled inside GestaltX's hotd0g from a path.

## Access adapter: `Core/WCHotd0g.m`

WCLab's `WCHotd0g.h` API is preserved; the implementation is a thin adapter over GestaltX's
access layer. No WCLab carrier, bookmark forging or XPC transport code remains.

- `WCHotd0gCanReach(path)` — `YES` for `/private/var/mobile/...` and
  `/private/var/containers/...` (also normalizes `/var/...` → `/private/var/...`), `NO` for
  empty/other paths. Static reachability only; GestaltX does the real authorization.
- `WCHotd0gGrant(path, &method)` — calls `[GXCustomizationAccess acquirePath:path]`, returns
  GestaltX's handle unchanged. GestaltX's Auto route tries its maintained hotd0g backend first
  and its own `worse_query` fallback, and consults `GXSandboxToken` coverage; the selected
  GestaltX route is whatever the user chose in GestaltX. `method` receives a diagnostic string
  (`granted by GestaltX access (...route/token...)` or
  `GestaltX access failed (handle=..., route=...)`).
- `WCHotd0gRelease(handle)` — no-op for negative handles, `INT64_MAX` and
  `GXSandboxTokenLeaseHandle`; otherwise `worse_query_release(handle)` (GestaltX's). This
  covers both the GestaltX imported-token lease sentinel and `WCSandbox.m`'s
  `WC_DIRECT_HANDLE` (`INT64_MAX`).
- `WCHotd0gReset()` — `[GXHotd0gAccess reset]`; route selection itself stays with GestaltX
  (`GXCustomizationAccess`), not a second WCLab route store.
- `WCHotd0gDiagnostics()` — GestaltX selected route, hotd0g supported/available, imported token
  paths (`GXSandboxToken`), `[GXHotd0gAccess diagnostics]` and the last adapter grant.
- `WCHotd0gGrantFID(inode, &method)` — returns `-1` (unsupported by the adapter).
- Logging: every grant result is `NSLog`ed (tag `[WCLab][hotd0g→GX]`) and posted to
  `WCLab.sandbox.log`, which `WCLabStore` already observes, so it appears in the module's Log
  screen. GestaltX's own `GestaltX.worse_query.log` stream is not subscribed to by the module.
- `WCSandbox.m` was left behaviourally unchanged: it still tries `WCGrantViaHotd0g` first
  (now → GestaltX), then its legacy App Group `worse_query` fallback (using the app's real
  effective signature groups, not WCLab's hardcoded group). Its
  `WCConsumeSandboxToken`/`wclab.sandboxTokens.v1`/`WCImportSandboxTokens` code is retained
  but has no UI entry point (GestaltX's token UI is primary).

## Bridging header

As of this writing the working copy's `GestaltX/GestaltX-Bridging-Header.h` already contains
the needed imports (plus `WCHotd0g.h`, which is harmless; Swift does not call it directly):

```objc
#import "Modules/WCLab/Core/WCSandbox.h"
#import "Modules/WCLab/Core/ExptStore.h"
#import "Modules/WCLab/Core/WCLabCrypto.h"
#import "Modules/WCLab/Core/WCLabExptEngine.h"
#import "Modules/WCLab/Core/WCLabHotUpdate.h"
#import "Modules/WCLab/Core/WCLabDynaCfg.h"
```

These six are required: kept Swift uses `WCEscaperMethod*`, `WCSetEscaperMethod`,
`WCAppGroup*`, `WCResolvedAppGroup`, `WCSetPreferredContainer`, `WCWeChatApps`,
`WCExptDirectoriesInContainer`, `WCGrantAccess`, `WCReleaseAccess`, `WCProcessIsRunning`,
`WCSetCacheFilesLocked`, `WCCacheFilesLocked`, `WCExptStore`, `WCLabCrypto`, `WCLabDynaCfg`,
`WCLabExptEngine`, `WCLabWriteResult`, `WCLabHotUpdate`, `WCLabHotUpdateStatus`.
`WCLSDatabase.h`, `WCLSParser.h` and `WCHotd0g.h` are **not** needed by Swift.
`worse_query.h` is already included by GestaltX; the module's own `Core/worse_query.h`
(declarations only, same signatures) is used only by `WCSandbox.m`/`WCHotd0g.m`.

## Resource

`Resources/WCLabFeatures.json` is loaded by `CuratedCatalog.bundled` through
`Bundle.main.url(forResource: "WCLabFeatures", withExtension: "json")`. The target's
`PBXFileSystemSynchronizedRootGroup` has no exceptions for this folder and only
`Resources/VideoCAML` is an explicit folder reference, so Xcode should flatten the JSON to the
app bundle root and the lookup will succeed. **Verify in Xcode's Copy Bundle Resources that
`WCLabFeatures.json` (and the GPL text) are present; if the synchronized group keeps the
nested path instead, set it as a bundle resource at the root.** `WCLab-GPL-3.0.txt` is kept
for notice purposes; GestaltX's own license text was not touched.

## Collision handling

- Swift top-level types compared against **all** other files in the app target (including the
  Facet module and GestaltX root): no remaining collisions. Renames:
  `ContentView` → `WeChatLabRootView`; `BackupsView` → `WCBackupsView`; `ShareSheet` →
  `WCShareSheet`; `SessionLogView` → `WCLabLogView`; `CustomizationFailure` → `WCLabFailure`
  (`WCLabSupport.swift`, used by `WCEggStore.swift`/`WCEggView.swift`). `EggRow`/`EggThumbnail`
  are private to `WCEggView.swift`; `EggNode`/`EggConfig`/`EggXML`/`EggImage`/`WCEggModel` are
  unique to the module. `EmptyStatePlaceholder`/`SearchEmptyPlaceholder`/`compatListSectionSpacing`
  have no GestaltX equivalent.
- Dropped files' types (`AboutView`, `StarPrompt*`, `Onboarding*`, `WCSound*`, `WCLaunch*`,
  `AppSound*`, `LaunchArtwork*`, `ContainerOriginals`, `CustomizationFiles`, `BrandMark`,
  `CreditsView`, `CompatibilityView`, `LicenseTextView`, `SandboxTokenView`, old
  `BackupsView`/`SessionLogView`/`ShareSheet`) are not referenced by kept files (only comments
  mention some old names).
- ObjC: all exported symbols are `WC*`/`WCLab*`/`WCLS*`/`WCHotd0g*`; no overlap with
  GestaltX `GX*`/`worse_query*` or Facet. No `@main` in the module. The only duplicate
  basenames are `Views/ContentView.swift`, `Views/BackupsView.swift` (Swift types renamed) and
  `Core/worse_query.h` (declarations only; the only `worse_query.m` in the target is
  GestaltX's). Include resolution is local: `WCSandbox.m`/`WCHotd0g.m` import their sibling
  `worse_query.h`, while the bridging header resolves GestaltX's copy in `GestaltX/`.
- `WCLabSupport.swift` replaces WCLab's `Sound/CustomizationSupport.swift`, which was not
  copied (the Sound stack is dropped).

## Catalog localization fix (module change beyond a straight copy)

`CatalogText.pick` in `Models/LabModels.swift:44` now normalizes `zh-Hant-TW`/`zh-Hant-HK`
(preferred localizations in GestaltX) to the catalog's single `zh-Hant` entry. Without this,
Traditional Chinese users would fall through to the Simplified base `title`/`desc` because
WCLab's original exact-match lookup never sees `zh-Hant-*`. `AppLanguage.code` can now be a
longer code; `listSeparator` already uses `hasPrefix("zh")`.

## Localization (hand-off to the localization teammate)

The module ships no String Catalog; GestaltX's single `Localizable.xcstrings` must absorb the
kept WCLab keys (548-key WCLab catalog; many belong to dropped Sound/Launch/About/Onboarding/
Sandbox/StarPrompt UI and are now unused). Do not merge `InfoPlist.xcstrings` (display name
"WCLab"/微信实验室 and the "Experiment Config" document type are not added by this module).

New keys introduced by this adaptation (not in either WCLab 2.0.5 or current GestaltX catalog):

1. `Lab Tools` — home section header for Keys / Backups / Log.
2. `Edit WeChat's chat Easter eggs.` — Personalization footer (replaces the removed
   sound/launch footer "Replace WeChat's notification sound and launch image, and edit chat
   Easter eggs.", which is now unused).

Pre-existing missing key: `All` (`Text("All")` in `AccountPickerView`, reported by the audit)
is still absent from both catalogs and should be added by the localization pass. The
`WeChat` tab label added by the lead in `ContentView.swift` comes from the WCLab catalog
("WeChat" is present there). `WCLab`, `Chat Easter Eggs`, `Personalization`, `Keys`, `Log`,
`Backups` are existing WCLab keys. No WCLab string lookup was rewritten to `L()`.

`WCLabFeatures.json` carries its own `i18n` only for `en`/`zh-Hant`/`vi`; other GestaltX
locales fall back to English for catalog titles/descriptions (Simplified uses the base
`title`/`desc`). Extending those translations is separate from the String Catalog.

## Storage and migration

- Backups/exports stay where WCLab put them, all under the app's `Documents/`:
  `Documents/Backups/<timestamp>/` (mmexpt cache backups, 15 newest, `source.txt` records the
  originating account dir), `Documents/EggBackups/<container-uuid>/` (official egg.xml +
  file list, per container), `Documents/HotUpdateBackups/`, `Documents/Exports/`. GestaltX does
  not set `UIFileSharingEnabled` (only `LSSupportsOpeningDocumentsInPlace` / `public.data`), so
  these are not browsable in Files; the module's own Backups screen and the share sheet are
  the access paths. Do not move them into GestaltX's `Application Support/GestaltX/Backups`
  (MobileGestalt backups).
- WCLab `UserDefaults` keys (`wclab.*`) remain separate from GestaltX's (`GestaltX.*`). A
  standalone WCLab install cannot be migrated automatically (different bundle ID/container);
  backups/Files export would be the migration path. Per-key original snapshots are keyed by
  absolute mmexpt directory (`wclab.orig.<dir>|<key>`) and top-menu originals by absolute dir,
  so they do not survive a WeChat reinstall or container UUID change (unchanged from WCLab).
- `wclab.escaper` remains readable but has no UI switcher; GestaltX's route store
  (`GestaltX.access.route.v2`) is the effective route selection.

## Unresolved compile / runtime risks (no build was run)

1. **No compile verification.** Xcode is unavailable on this Windows host. The highest-value
   checks are: bridging header exposure (present), ObjC header include paths
   (`WCHotd0g.m` → `../../../GXCustomizationAccess.h`, `../../../GXHotd0gAccess.h`,
   `../../../GXSandboxToken.h`), and the ObjC/Swift method-name imports used by `WCLabStore`
   (unchanged from WCLab 2.0.5, so expected to match).
2. **Build-setting drift vs WCLab.** GestaltX uses `SWIFT_VERSION = 5.0` (same as WCLab) but also
   `SWIFT_APPROACHABLE_CONCURRENCY = YES` and
   `SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY = YES`, which WCLab's project did not set.
   Kept files use explicit imports for the Foundation/UIKit/ImageIO/PhotosUI APIs they use and
   GestaltX already has SwiftUI-only files using the same APIs (`ByteCountFormatter`,
   `String(localized:)`, `UIPasteboard`, `NSMutableData`), so no new import error is expected —
   but a compiler run may surface new warnings (especially around `WCLabStore`'s
   `Task.detached` / `@MainActor` / `nonisolated` snapshot helpers and `WCEggModel`'s actor
   store). These would be warnings in Swift 5 mode, not errors, unless warnings-as-errors is
   enabled (it is not set in the checked project settings).
3. **`WCEnsureContainerEscape` is one-shot** (`dispatch_once` in `WCSandbox.m`): the
   container-tree grant used only when LaunchServices/SpringBoard/LS-database enumeration finds
   no WeChat is attempted once per process. If GestaltX's hotd0g fails transiently at that
   moment, relaunch is required. Left as WCLab wrote it (per "leave WCSandbox fallback"), but
   worth a device test / possible retry improvement.
4. **Access adapter semantics depend on GestaltX.** `WCHotd0gCanReach` is intentionally broader
   than GestaltX's `plannedRouteForPath`; actual success/failure comes from
   `GXCustomizationAccess acquirePath:`. In Auto mode a failure handle may be from GestaltX's
   `worse_query` rather than hotd0g, so error-code decoding is only done when the route is
   forced to `splork`. `WCGrantAccess` may therefore try GX hotd0g → GX worse_query →
   WCLab's legacy group `worse_query`, which can take longer on failure; no correctness risk
   beyond duplicate attempts.
5. **WCSandbox's App Group fallback reads the app's effective signature.** WCLab's
   `WCEntitledAppGroups`/`WCAppGroupCandidates` are not WCLab's hardcoded group; they use
   GestaltX's signed groups. If GestaltX's build has no usable App Group, only hotd0g/GX tokens
   work (as intended). WCLab's `wclab.appGroupOverride` has no UI.
6. **Open-in JSON** depends on GestaltX's shell handling (see Entry point). The in-app picker
   works; JSON shared to the app while the WeChat tab is not active may be consumed by
   GestaltX's `DirectFileImports` instead of the module.
7. **Runtime-dependent features** (all cache writes, backups/restore, `+ Menu`, hot update,
   Easter eggs) require successful GestaltX container access on-device. On iOS 27.3+/27.4 the
   merged app inherits GestaltX's access guarantees and signing, not WCLab's. GestaltX's
   compiled `worse_query.m` is the only `worse_query` implementation linked; LSParser/LSDatabase
   are retained duplicates by decision, not symbol duplicates.
8. **Pre-existing copy debt kept to avoid new keys:** `KeyExplorerView`'s empty state and
   `WCEggStore`'s access error still say "on the Lab tab"; now the screen is a tab again in the
   current GestaltX wiring (so acceptable). The old WCLab footer key and Sound/Launch/About/
   Sandbox strings become unused in the merged catalog.
9. **Audit items not changed here:** the remote catalog is still fetched on launch from the
   pinned `huami1314/WCABTestConfig` `wclab` release URL (user-editable, unsigned manifest;
   remote packs are merge-only; writes still need the user to toggle/confirm). Hardcoded WCCC
   AES key/IV remains for compatibility (not a security boundary). These are product/security
   decisions for the lead, not compile blockers.
