GestaltX — Third-Party Notices
Copyright (C) 2026 huamidev
https://github.com/huamidev

GestaltX application code is licensed under GNU GPL version 3. The worse_query component retains its GPL-3.0-or-later terms. The complete GPL v3 text is included with the app and in LICENSE. No warranty is provided.

1. worse_query
Author: Taj C (forcequit / forcequitOS)
Copyright (C) 2026 Taj C (forcequit)
Source: https://github.com/forcequitOS/worse_query
License: GPL-3.0-or-later, as stated in the source-file notices.
Included: worse_query.m and worse_query.h.
The original escape implementation and notices are preserved. GestaltX supplies its own application, document transactions and UI. The provisioned App Group identifier remains group.com.huami.gestultx.

2. NeoSpring / WebKit respring
Original technique: neonmodder123 — https://github.com/neonmodder123
Swift implementation: skadz108 — https://github.com/skadz108
NeoSpring project: rooootdev — https://github.com/rooootdev/neospring
GPL-licensed adaptation used as reference and incorporated here:
Nouvborne/Ketamine — https://github.com/Nouvborne/Ketamine
License: GNU GPL v3 (copy included in the app).
Included/adapted: the respring HTML in NeoSpringView.swift and the earlier GestaltX respring implementation.
GestaltX changes dated 2026-11-09: fixed raw-string closing-tag escaping and Web Crypto request length; added timeout, cancellation, nonpersistent WebKit data store and Simulator exclusion. NeoSpring itself is credited as a project/technique reference, not assigned a license it does not declare.

3. Research and workflow references (not bundled source)
PoomSmart/MGKeys: https://github.com/PoomSmart/MGKeys
leminlimez/Nugget: https://github.com/leminlimez/Nugget
rooootdev/mond: https://github.com/rooootdev/mond
frs0n/GestaltEdit: https://github.com/frs0n/GestaltEdit
These projects informed key names and workflow design. GestaltX implements its own preset catalog, plist model, backups, transactions and interface; their application code, assets and noncommercial-licensed components are not included. Each upstream retains its own license and copyright.

GestaltX is not affiliated with Apple or any credited project. Upstream sandbox-escape OS support is not a guarantee that the MobileGestalt system cache is writable, or that capability flags produce working hardware features. A verified file write does not prove a feature works or that a respring succeeded.

GitHub mark: Primer Octicons (GitHub), MIT license.
Source: https://raw.githubusercontent.com/primer/octicons/main/icons/mark-github-16.svg
Full license: Primer-Octicons-MIT.txt in the application bundle.
GitHub names and marks remain GitHub trademarks.


4a. Dialer Themer
Erosion Dialer Themer: https://github.com/jailbreakdotparty/Erosion
lunginspector / jailbreak.party. GNU GPL v3; full text: GestaltX/Licenses/Erosion-GPL-3.0.txt.
Ported KeypadManager / KeypadView into GestaltX, using GestaltX's resolveDataContainer, acquirePath / worse_query, and ZIPFoundation. No Erosion IPA binary was copied.


4b. Wallpaper Clear Collections + Videos
Pocket Poster: https://github.com/leminlimez/Pocket-Poster (commit fb07aa4)
leminlimez and contributors. GNU GPL v3; full text: GestaltX/Licenses/Pocket-Poster-GPL-3.0.txt.
Ported: "Reset Collections" (shown in GestaltX as Clear Collections; re-applies the system language via IPSettingsUtilities setLanguage:), the Videos feature (VideoHandler CAML frame generation, PlayerView / LoopingPlayerUIView preview) and the bundled Resources/VideoCAML descriptor template (GestaltX/Resources/VideoCAML).
GestaltX changes: async AVFoundation loading, orientation via CGImagePropertyOrientation, 30 fps / 2796 px frame caps, and generated descriptors feed GestaltX's existing wallpaper import/apply pipeline (worse_query into com.apple.PosterBoard) instead of Pocket Poster's app-hash symlink path.

5. Facet 0.2.6 feature module
Upstream: https://github.com/huami1314/Facet (tag v0.2.6)
Copyright (C) 2026 huamidev. License: GNU GPL v3 (the complete GPL v3 text is
included in LICENSE and GestaltX/Licenses).
Included: the Facet 0.2.6 feature sources under GestaltX/Modules/Facet (Wallet
card artwork, AirDrop, Watch pairing, Liquid Glass, CarPlay wallpaper, Passcode
Theme, custom app icons, AI Home Organizer, app badges, status bar, camera and
system tweaks, call-recording tones, settings transfer, and Facet's in-place
tool backup center). Facet's own app shell, About/Welcome/log/token UI, asset
catalog and widget extension are not part of this build. The bundled
AirBeep silent-tone files are included under GestaltX/Modules/Facet/Resources.
Facet's upstream acknowledgements also apply: hotd0g (lostfnm), blobswap
(YangJiiii / rooootdev), NeoSpring (rooootdev), AirBeep (LinkPass888), Nugget /
GoldenNugget (leminlimez / GoldensHQ), CarCanvas (leminlimez), and the other
projects credited in Facet's README and THIRD_PARTY_NOTICES.md. Facet's own
third-party notices describe those components; no additional license is
granted here.

6. WCLab 2.0.5 feature module
Upstream: https://github.com/huami1314/WCLab (tag v2.0.5)
Copyright (C) 2026 huamidev. License: GNU GPL v3 (the complete GPL v3 text is
included in LICENSE and the bundled WCLab-GPL-3.0.txt notice).
Included: the WeChat experiment cache engine and support code under
GestaltX/Modules/WCLab (exptappkey/exptappitem read and write, curated feature
catalog, key explorer, config import/export, hot update, dynamic config / + Menu,
experiment-cache backups and locking, and chat Easter eggs). WCLab's own
notification-sound and launch-image modules are intentionally not duplicated:
GestaltX's App Audio Library and App Launch Images provide those functions.
WCLab's original hotd0g transport is not compiled; its WCHotd0g.h API is
adapted onto GestaltX's access layer (Modules/WCLab/Core/WCHotd0g.m).
WCLab's upstream acknowledgements also apply: lostfnm (hotd0g), rooootdev
(blobswap), forcequitOS / Taj C (worse_query), PIE-xu (WCDuoGlass) and
huami1314 (WCABTestConfig).

Facet and WCLab are independent upstream projects; this merged build is not an
official Facet or WCLab release. Their authors are not responsible for changes
made for this merge.
