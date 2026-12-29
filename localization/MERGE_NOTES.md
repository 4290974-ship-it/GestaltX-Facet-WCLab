# GestaltX 1.2.4 localization merge notes (Facet 0.2.6 + WCLab 2.0.5)

`GestaltX/Localizable.xcstrings` is generated from the tracked sources below. Do not edit the
catalog by hand and do not add Facet's `.lproj` folders or WCLab's `Localizable.xcstrings` to the
app target: every module lookup (`L()`, `text()`, `String(localized:)`, `Text("...")`) resolves
through this one catalog.

## Result

| Source | Catalog keys | New unique keys in the merged catalog |
| --- | ---: | ---: |
| GestaltX base (original 546-key catalog) | 546 | 546 |
| GestaltX extras (`localization/extra_keys.tsv`) | 90 | 90 |
| WCLab 2.0.5 catalog (`localization/modules/wclab.json`) | 548 | 489 |
| Facet 0.2.6 catalog (`localization/modules/facet.json`) | 832 | 774 |
| **Total** | | **1,899 keys × 11 locales = 20,889 values** |

All 11 locales (`en`, `zh-Hans`, `zh-Hant-TW`, `zh-Hant-HK`, `vi`, `ru`, `fa`, `ko`, `es`, `ja`,
`tr`) exist for every key. The 546 base translations were verified unchanged against the shipped
diagnostic IPA for all 11 locales (0 mismatches).

`tests/LocalizationTests.py`: **7 tests, 0 failures** (`Ran 7 tests ... OK`).

## Source files

| File | Contents |
| --- | --- |
| `scripts/generate_localization.py` | Embedded `TRANSLATIONS` TSV: the 546 original GestaltX keys → zh-Hans. Generator logic (sources, precedence, fallback audit, `--sync-locales`). |
| `localization/{es,fa,ja,ko,ru,tr,vi,zh-Hant-HK,zh-Hant-TW}.json` | The 9 non-en locale sources. Base translations are authoritative and never overwritten; the files were extended to all 1,899 keys (module translations where available, English fallback otherwise). |
| `localization/extra_keys.tsv` | 90 supplemental keys: `key<TAB>zh-Hans<TAB>zh-Hant-TW/HK<TAB>source`. Sources: `diagnostic-ipa` 24, `authored` 49, `shell` 11, `facet-gap` 6. Escapes: `\n`, `\t`, `\\`; an empty zh-Hant means English fallback. |
| `localization/modules/facet.json` | Full Facet 0.2.6 catalog extracted from the shipped IPA: en 831, zh-Hans 832, zh-Hant 832; union 832. The extra Chinese key is the signing / Bundle ID mismatch message, which Facet never put in `en.lproj`; the generator uses the key as its English source. 9 Facet `en` values differ from their lookup key (Facet retitled them); the en value is preserved, the key stays the lookup string. |
| `localization/modules/wclab.json` | Full WCLab 2.0.5 catalog: 548 keys × en/zh-Hans/zh-Hant/vi. English is the source key; the 8 English plural-variation entries are stored as their key string (e.g. `%lld files`). zh-Hant is WCLab's generic Traditional Chinese and seeds both GX Traditional locales. |
| `localization/fallback_keys.json` | **Generated** audit: `base_keys` (546), `extra_keys` (90), `counts`, and `fallback[locale]` = the exact keys whose value equals the English source. The test treats this as the English-fallback allow-list. |
| `tests/LocalizationTests.py` | Catalog completeness/quality, direct-key scan, capability script checks, source parity, fallback allow-list, full module-catalog presence, required shell/gap translations. |

The reference trees (`Facet_ipa`, `WCLab-2.0.5`, the diagnostic GestaltX IPA) are **not** read by
the generator or by the build/test path; extraction was a one-time step recorded in the module
JSONs' `source` / `notes` fields.

## Precedence for duplicate keys

1. **Base GestaltX 546 keys** — zh-Hans from `TRANSLATIONS`, the 9 other locales from `localization/*.json`. Never overwritten.
2. **`extra_keys.tsv`** — the 73 previously missing GX keys, the merged-shell labels and Facet's English gaps. `en` = key; `vi` = WCLab's vi when WCLab has the key, else English.
3. **WCLab** — en=key, zh-Hans, zh-Hant, vi from `wclab.json`.
4. **Facet** — en (or key), zh-Hans, zh-Hant from `facet.json`; no vi.

For the six JSON-only locales (`ru`, `fa`, `ko`, `es`, `ja`, `tr`) a translation present in
`localization/<locale>.json` is used for new keys; otherwise English fallback. (`vi` and
`zh-Hant-TW/HK` for new keys come from `extra_keys.tsv` / the module catalogs, and the JSON files
mirror them so `test_catalog_matches_translation_sources` remains exact.)

Overrides that mattered:

- Base wins: 49 Facet keys and 56 WCLab keys (e.g. `Credits`, `License`, `Restore this backup?`, `Restore`, `Cancel`, `About`).
- Extras win: `All` (Facet), and `WeChat` / `WeChat Lab` / `Experiment Keys` (WCLab). In particular `WeChat` is **微信** (not WCLab's 微信环境) and `Experiment Keys` is **实验开关** (not WCLab's 实验键); `WeChat Lab` = 微信实验室, `vi` = `Phòng thí nghiệm WeChat`.
- WCLab wins 8 non-base module-vs-module collisions: `Diagnostics`, `Name`, `None`, `Replace`, `Save`, `Size`, `Version`, `Write` (e.g. `Size` = 大小, `Replace` = 替换, `Save` = 保存/儲存).
- `All` was added explicitly (zh-Hans 全部) so WCLab's `Text("All")` resolves; WCLab's root/nav `WCLab` label and `String(localized: "hotd0g")` were added too.

All 832 Facet keys and all 548 WCLab keys are present in the catalog (overridden ones carry the
higher-precedence text).

## GestaltX's 73 previously missing keys

Reproduced with the test's key pattern; 73 unique keys (the catalog's direct-key scan now sees
all `L()`, `text()`, `GestaltFailure()`, `CustomizationFailure()`, `SharedPlistError(key:)`,
`String(localized:)` and `NSLocalizedString()` keys, plus the shell/module keys below).

- **24 Dialer Themer keys** (`Dialer Themer`, `Mask Keys`, `Key Size`, `Locating Phone container…`,
  the 8 manager errors, ...): zh-Hans and zh-Hant-TW/HK sourced from the diagnostic IPA's
  `zh-Hans` / `zh-Hant-TW` / `zh-Hant-HK` `.lproj` (TW and HK values are identical). E.g.
  `Dialer Themer` → 拨号主题, `Mask Keys` → 圆形遮罩, `Get Current Keys` → 读取当前按键.
- **49 authored keys** (video wallpapers, Clear Collections / PosterBoard, direct loopback pairing,
  write errors, etc.): natural Simplified Chinese written for this merge. zh-Hant-TW/HK fall back
  to English (flagged); all 73 also fall back to English in `vi`, `ru`, `fa`, `ko`, `es`, `ja`, `tr`.
- **Facet's 10 English gaps** (audit §4.2): `Credits`, `License`, `Restore this backup?` already
  exist in the base; the signing / Bundle ID mismatch key comes from Facet's Chinese files
  (en=key); the other six (`Could not reach the helper service: `, `No modifiable disclosure tone
  files were found.`, `No pairing file, no computer and no jailbreak. ...`, `Replaces the three
  call-recording disclosure tones with silence. ...`, `Safety check failed: invalid layout
  structure. ...`, `Safety check failed: widget count mismatch. ...`) are in `extra_keys.tsv`
  with both zh-Hans and zh-Hant.
- **Shell / merged UI** (`extra_keys.tsv`, `shell`): `Facet` (Facet), `WeChat` (微信), `WeChat Lab`
  (微信实验室), `Experiment Keys` (实验开关), `Lab Tools` (实验工具), `All` (全部), `WCLab`,
  `hotd0g`, `Restore backups from every Facet tool` (还原 Facet 各工具的备份),
  `Edit WeChat's chat Easter eggs.` (编辑微信聊天彩蛋。), `Direct hosts` (直连主机).

## Fallback policy and counts

Every key has all 11 locale entries with `state: "translated"`. `localization/fallback_keys.json`
is the exact allow-list of keys whose value is still the English source string.

- **Base keys**: English fallback is allowed only for brand/technical identifiers
  (`BASE_TECHNICAL_IDENTITY`, 21 keys, e.g. `WAPI`, `GestaltX`, `iPad`, `GNU GPL v3`, `OK`).
  No prose base key falls back in any locale.
- **zh-Hans**: real Chinese is required for every key except 12 identifiers
  (`BASE_TECHNICAL_IDENTITY` + `App Group`, `Facet`, `TrueVideo`, `WCLab`, `hotd0g`). The test
  asserts every other zh-Hans value differs from English and contains Chinese characters.
- **Other non-English locales**: new keys (extras / modules) may fall back to English; those are
  exactly the lists below. Existing base keys are never allowed to fall back unless they are the
  brand/technical identifiers above.

| Locale | Total English-fallback keys | Base identifiers | New keys falling back | New-key breakdown |
| --- | ---: | ---: | ---: | --- |
| zh-Hans | 12 | 7 | 5 | `Facet`, `WCLab`, `hotd0g`, `App Group`, `TrueVideo` (brand/technical only) |
| zh-Hant-TW | 63 | 7 | 56 | 49 authored GX keys + `App`, `App Group`, `Facet`, `Pay`, `TrueVideo`, `WCLab`, `hotd0g` |
| zh-Hant-HK | 63 | 7 | 56 | same as zh-Hant-TW |
| vi | 881 | 13 | 868 | 88 extras + 6 WCLab identity keys + all 774 Facet-added keys |
| ru | 1,363 | 10 | 1,353 | 90 extras + 489 WCLab + 774 Facet |
| fa | 1,362 | 9 | 1,353 | 90 extras + 489 WCLab + 774 Facet |
| ko | 1,362 | 9 | 1,353 | 90 extras + 489 WCLab + 774 Facet |
| es | 1,366 | 13 | 1,353 | 90 extras + 489 WCLab + 774 Facet |
| ja | 1,363 | 10 | 1,353 | 90 extras + 489 WCLab + 774 Facet |
| tr | 1,369 | 16 | 1,353 | 90 extras + 489 WCLab + 774 Facet |

**Untranslated (non-Chinese) module keys**

- **Facet**: no `vi`, `es`, `fa`, `ja`, `ko`, `ru`, `tr` in the source. Its 774 new keys fall back
  to English in all seven of those locales (vi is included in the 881 total). Facet has full
  zh-Hans and zh-Hant for all 832 keys.
- **WCLab**: full `vi` in the source; 6 of its 489 new keys are brand/technical strings identical
  to English in vi (`Pay`, `TrollStore`, `TrollStore 16.0+ · Sideload ≤ 27.3b1`, `WeChat %@ → %@`,
  `WeChat: %@ → %@`, `App Group`). WCLab has no `es`, `fa`, `ja`, `ko`, `ru`, `tr`; all 489 new
  WCLab keys fall back in those six locales. WCLab has full zh-Hans and zh-Hant for all 548 keys.
- **Chinese is complete for module UI**: every module key has a real zh-Hans; zh-Hant-TW/HK are
  seeded from the module's zh-Hant (WCLab's generic zh-Hant for both; a `zh-Hant` locale is
  deliberately **not** added to GX). The only module keys whose zh-Hant equals English are the four
  brand/technical ones `App`, `App Group`, `Pay`, `TrueVideo` (plus the extra brand tokens).

The 49 authored GX keys (video wallpapers / Clear Collections / direct loopback) have no zh-Hant
and no vi/ru/fa/ko/es/ja/tr translation yet; they are the only GX prose that is English in
zh-Hant-TW/HK.

## Remaining hard-coded `Text("...")` literals (not cataloged, intentionally)

A scan of all `Text("...")` literals still finds 34 keys absent from the catalog. They are
technical/brand/diagnostic strings, not untranslated UI prose:

- Facet status-bar network labels: `1x`, `3G`, `4G`, `5G`, `5G UC`, `5G UW`, `5G+`, `5GA`, `5GE`,
  `EDGE`, `GPRS`, `LTE`, `LTE+`, `LTE-A`.
- Facet AI organizer API labels: `Temperature`, `Top P`, `max_tokens`, `{"reasoning_effort": "high"}`.
- Brand/credit/model strings: `Auto`, `CacheExtra`, `Developed by huamidev`, `Splork`, `splork`,
  `forcequitOS · Taj C`, `hotd0g fork · huami1314 & lostfnm`, `iPhone 14 Pro · 2556`,
  `iPhone 14 Pro Max · 2796`, `iPhone 16 Pro · 2622`, `iPhone 16 Pro Max · 2868`,
  `iPhone Air · 2736`, `••• •••`.
- Chinese-only strings in the unreachable diagnostic views `ExtendedProbeView` / `UnixLoopbackDiagView`.

`Direct hosts` (a real GX label) was added to `extra_keys.tsv`; `Developed by huamidev` remains a
hard-coded credit line. Facet's `Text("Temperature")` etc. render as literal English, as in Facet.

## Maintaining this pipeline

```powershell
# regenerate the catalog + fallback audit (what the build does)
$env:PYTHONUTF8 = '1'; $env:PYTHONIOENCODING = 'utf-8'
python scripts/generate_localization.py

# after adding/removing keys in extra_keys.tsv or localization/modules/*.json:
# append the new keys/fallbacks to the 9 locale JSONs (base values are never overwritten)
python scripts/generate_localization.py --sync-locales

# tests
python tests/LocalizationTests.py -v
```

- New GestaltX / shell key: append a row to `localization/extra_keys.tsv`
  (`key`, `zh-Hans`, optional `zh-Hant`, source). zh-Hans is mandatory.
- New/updated module string: update `localization/modules/{facet,wclab}.json` (or re-extract from
  the reference tree) and run with `--sync-locales`. Keep full catalogs; do not prune demo keys.
- Base catalog: the 546-line `TRANSLATIONS` TSV in the generator plus the 9 JSONs. The generator
  raises if a base key is missing from a JSON, if a base translation would be overwritten, or if
  the embedded TSV no longer has 546 keys.
- The test unescapes Swift string literals before lookup, so keys containing `\n` (e.g. `The
  language API could not be called.\nSystem language code: %@...`) match their runtime form in
  the catalog. The placeholder check covers `%d`, `%@`, `%1$@`, `%lld`, `%lu`, `%llu`, `%.1f`, etc.
- The generator's inputs are only `scripts/generate_localization.py`, `localization/*.json`,
  `localization/extra_keys.tsv`, and `localization/modules/*.json`; `fallback_keys.json` and
  `Localizable.xcstrings` are outputs.
