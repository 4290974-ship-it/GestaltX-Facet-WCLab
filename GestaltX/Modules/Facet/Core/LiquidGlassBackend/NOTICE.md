# Third-party Liquid Glass adapters

The files in this directory are adapted from **LiquidGlassHelper 1.0.6** by zhosix
(<https://github.com/zhosix/LiquidGlassHelper>), licensed under **GPL-3.0**.
The full license text is in `LICENSE-LiquidGlassHelper-GPL-3.0.txt`.

Adapted Swift adapters:

- `ExtraApps.swift` — X, Taobao
- `ExtraAppsMore.swift` — Bilibili, Dianping, TikTok
- `Weibo.swift` — Weibo
- `XHS.swift` — Xiaohongshu
- `XHSConfig.h/.m` — Xiaohongshu MMKV / archive codec
- `QQGlass.h/.m` — QQ preferences + MMKV switch

GestaltX changes:

- Container lookup is replaced by `LiquidGlassContainers` using GestaltX's
  verified LaunchServices inventory and sandbox-lease layer instead of the
  helper's own hotd0g copy.
- The helper's localized diagnostics use `LGH(...)` so the main interface keeps
  its tracked localization catalog; adapter diagnostics remain source-language
  text.
- The Bilibili first-enable backup now fails closed if the backup cannot be
  written instead of continuing without one.
- A WeChat adapter in `LiquidGlassControl.swift` reuses WCLab's
  `WCLabExptEngine` and `WCSetCacheFilesLocked`; no helper WeChat codec is
  bundled.

`zstddeclib.c` is Meta's single-file Zstandard decoder, dual-licensed under
BSD-3-Clause / GPL-2.0. GestaltX uses it under **BSD-3-Clause**; see
`LICENSE-zstd-BSD-3-Clause.txt`.
