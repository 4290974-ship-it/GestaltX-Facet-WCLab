import json
from pathlib import Path
import re
import unicodedata
import unittest


ROOT = Path(__file__).resolve().parents[1]
LOCALES_DIR = ROOT / "localization"
MODULES_DIR = LOCALES_DIR / "modules"
CATALOG_PATH = ROOT / "GestaltX/Localizable.xcstrings"
FALLBACK_PATH = LOCALES_DIR / "fallback_keys.json"
MODULE_CATALOGS = ("facet", "wclab")
BASE_JSON_LOCALES = ("zh-Hant-TW", "zh-Hant-HK", "vi", "ru", "fa", "ko", "es", "ja", "tr")
# Brand/technical identifiers that are intentionally identical to the English source in the
# base catalog (they were already identical before the module merge; see fallback_keys.json).
BASE_TECHNICAL_IDENTITY = {
    "%lld bytes",
    "Apple Pencil",
    "Audio Intelligence",
    "Boolean",
    "Canada",
    "Dynamic Island",
    "Experimental",
    "GNU GPL v3",
    "GestaltX",
    "Hong Kong",
    "Loopback VPN",
    "MG Control",
    "Model",
    "NeoSpring",
    "OK",
    "Real",
    "Respring",
    "Stage Manager",
    "WAPI",
    "iPad",
    "worse_query",
}
# zh-Hans must be real Chinese for every key except these identifiers, which are identical
# to English by design (brand names and technical tokens from the modules).
ZH_HANS_TECHNICAL_IDENTITY = BASE_TECHNICAL_IDENTITY | {
    "App Group",
    "Facet",
    "TrueVideo",
    "WCLab",
    "hotd0g",
}
# Matches %@, %d, %.1f, %1$@, %lld, %lu, %llu, %%, ... (flags, width, precision and length).
PLACEHOLDER = re.compile(r"%(?:\d+\$)?[-+0#']*(?:\d+|\*)?(?:\.\d+)?(?:ll|l|h|hh|q|z|t|j)?[diufsg@xXoc%]")
CAPABILITY_KEYS = (
    "Siri AI Mode",
    "Set SiriMode to 2 without spoofing hardware. Experimental; resource downloads and availability are not guaranteed.",
    "High-Luminance Always-On Display",
    "Allow Always-On Display to reach a higher brightness level.",
    "Always-On Display Flipbook",
    "Enable AOD flipbook widgets on the Lock Screen.",
    "AOD Flipbook Count",
    "Set how many AOD flipbook entries are allowed. Experimental; the accepted range varies by build.",
    "Disable Wallpaper Parallax",
    "Stop the wallpaper from moving with device motion.",
    "HDR Photo Display",
    "Enable true HDR rendering for photos.",
    "Pulse Width Modulation",
    "Advertise PWM display support. Actual dimming behavior depends on the panel.",
    "DisplayPort Output",
    "Advertise DisplayPort output support. Compatible hardware is still required.",
    "Collision SOS",
    "Show collision detection in Emergency SOS settings. Hardware support is still required.",
    "Audio Mix",
    "Enable the audio mix capability for supported media.",
    "Spatial FaceTime Audio",
    "Enable spatial audio playback for FaceTime.",
    "Internal Settings Bundle",
    "Expose Apple's internal settings bundle. Some system services may behave differently.",
    "On-Device Siri",
    "Siri uses a device-specific capability type. Changing it may affect the Apple Intelligence Siri interface. Keep the current value or restore the recorded original.",
    "Audio Intelligence",
    "Advertise the iOS 27 audio intelligence capability.",
    "Personal Translator",
    "Advertise the personal translator capability.",
    "Photos Clean Up",
    "Advertise the photos inpainting (Clean Up) capability.",
    "Handwriting Synthesis",
    "Advertise the handwriting synthesis model capability.",
    "Always-Listening Hey Siri",
    "Advertise always-listening Hey Siri support.",
)
LOCALE_SCRIPTS = {
    "zh-Hant-TW": "CJK",
    "zh-Hant-HK": "CJK",
    "vi": "LATIN",
    "ru": "CYRILLIC",
    "fa": "ARABIC",
    "ko": "HANGUL",
}
ALL_LOCALE_SCRIPTS = {
    "en": {"LATIN"},
    "zh-Hans": {"LATIN", "CJK"},
    "zh-Hant-TW": {"LATIN", "CJK"},
    "zh-Hant-HK": {"LATIN", "CJK"},
    "vi": {"LATIN"},
    "ru": {"LATIN", "CYRILLIC"},
    "fa": {"LATIN", "ARABIC"},
    "ko": {"LATIN", "HANGUL"},
    "es": {"LATIN"},
    "ja": {"LATIN", "CJK", "HIRAGANA", "KATAKANA", "KATAKANA-HIRAGANA", "IDEOGRAPHIC"},
    "tr": {"LATIN"},
}
SWIFT_ESCAPES = {
    "n": "\n",
    "t": "\t",
    "r": "\r",
    '"': '"',
    "'": "'",
    "\\": "\\",
    "0": "\0",
}


def swift_string(raw):
    """Turn a Swift string-literal body (as captured from source) into its runtime value."""
    out = []
    index = 0
    while index < len(raw):
        character = raw[index]
        if character == "\\" and index + 1 < len(raw) and raw[index + 1] in SWIFT_ESCAPES:
            out.append(SWIFT_ESCAPES[raw[index + 1]])
            index += 2
        else:
            out.append(character)
            index += 1
    return "".join(out)


def has_chinese(value):
    return any(
        "\u3400" <= character <= "\u9fff" or "\uf900" <= character <= "\ufaff"
        for character in value
    )


def scripts(value):
    return {unicodedata.name(character).split()[0] for character in value if character.isalpha()}


class LocalizationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.catalog = json.loads(CATALOG_PATH.read_text(encoding="utf-8"))
        cls.strings = cls.catalog["strings"]
        cls.fallback = json.loads(FALLBACK_PATH.read_text(encoding="utf-8"))
        cls.base_keys = set(cls.fallback["base_keys"])
        cls.extra_keys = set(cls.fallback["extra_keys"])

    def test_all_locales_have_complete_valid_translations(self):
        self.assertEqual(self.catalog["sourceLanguage"], "en")
        for key, entry in self.strings.items():
            localizations = entry["localizations"]
            self.assertEqual(set(localizations), set(ALL_LOCALE_SCRIPTS), key)
            english = localizations["en"]["stringUnit"]["value"]
            for locale, localization in localizations.items():
                with self.subTest(locale=locale, key=key):
                    unit = localization["stringUnit"]
                    self.assertEqual(unit["state"], "translated")
                    value = unit["value"]
                    self.assertTrue(value.strip())
                    # Keys without intentional surrounding whitespace may never carry it in a value.
                    # Module fragments such as "Failed: " / "\n...\n" are exempt: their translations
                    # may legitimately trim the wrapper.
                    if key == key.strip():
                        self.assertEqual(value, value.strip())
                    self.assertCountEqual(PLACEHOLDER.findall(key), PLACEHOLDER.findall(value))
                    self.assertLessEqual(scripts(value), ALL_LOCALE_SCRIPTS[locale])
                    if locale != "en" and len(key.split()) >= 3 and key != "GNU GPL v3" and value == english:
                        self.assertIn(key, self.fallback["fallback"][locale], "Untranslated prose")

    def test_directly_used_localization_keys_exist(self):
        pattern = re.compile(
            r'\b(?:(?:L|text|GestaltFailure|CustomizationFailure)\(|SharedPlistError\(key:\s*'
            r'|String\(localized:\s*|NSLocalizedString\()'
            r'"([^"\\]*(?:\\.[^"\\]*)*)"'
        )
        for directory in ("GestaltX", "ShareExtension", "Shared"):
            for path in (ROOT / directory).rglob("*.swift"):
                for raw in pattern.findall(path.read_text(encoding="utf-8")):
                    if "\\(" in raw:
                        continue
                    key = swift_string(raw)
                    with self.subTest(file=str(path.relative_to(ROOT)), key=key):
                        self.assertIn(key, self.strings)

    def test_capability_translations_use_locale_script(self):
        for locale, script in LOCALE_SCRIPTS.items():
            translations = json.loads((LOCALES_DIR / f"{locale}.json").read_text(encoding="utf-8"))
            for key in CAPABILITY_KEYS:
                with self.subTest(locale=locale, key=key):
                    self.assertLessEqual(scripts(translations[key]), {"LATIN", script})
                    self.assertIn(script, scripts(translations[key]))

    def test_catalog_matches_translation_sources(self):
        for locale in BASE_JSON_LOCALES:
            path = LOCALES_DIR / f"{locale}.json"
            translations = json.loads(path.read_text(encoding="utf-8"))
            self.assertEqual(set(translations), set(self.strings), locale)
            for key, value in translations.items():
                with self.subTest(locale=locale, key=key):
                    unit = self.strings[key]["localizations"][locale]["stringUnit"]
                    self.assertEqual(unit["state"], "translated")
                    self.assertEqual(unit["value"], value)

    def test_fallback_keys_are_explicit_and_allowlisted(self):
        fallback = self.fallback["fallback"]
        counts = self.fallback["counts"]
        # 546 base keys are the original GestaltX catalog; they must all still be present.
        self.assertEqual(len(self.base_keys), 546)
        self.assertEqual(len(self.base_keys), len(set(self.base_keys)))
        self.assertLessEqual(self.base_keys, set(self.strings))
        self.assertEqual(counts["base_keys"], len(self.base_keys))
        self.assertEqual(counts["total_unique_keys"], len(self.strings))
        self.assertEqual(
            counts["base_keys"] + counts["extra_keys"] + counts["wclab_added_keys"] + counts["facet_added_keys"],
            len(self.strings),
        )
        self.assertEqual(set(fallback), set(ALL_LOCALE_SCRIPTS) - {"en"})
        for locale in sorted(set(ALL_LOCALE_SCRIPTS) - {"en"}):
            identity = sorted(
                key
                for key, entry in self.strings.items()
                if entry["localizations"][locale]["stringUnit"]["value"]
                == entry["localizations"]["en"]["stringUnit"]["value"]
            )
            with self.subTest(locale=locale):
                # fallback_keys.json is the exact English-fallback allow-list for the catalog.
                self.assertEqual(fallback[locale], identity)
                for key in identity:
                    if key in self.base_keys:
                        self.assertIn(key, BASE_TECHNICAL_IDENTITY, f"{locale}: base key fell back to English: {key!r}")
                    if locale == "zh-Hans":
                        self.assertIn(key, ZH_HANS_TECHNICAL_IDENTITY, f"zh-Hans: no Chinese translation for {key!r}")
        # zh-Hans must be real Chinese for every key where Chinese is expected.
        for key, entry in self.strings.items():
            if key in ZH_HANS_TECHNICAL_IDENTITY:
                continue
            with self.subTest(locale="zh-Hans", key=key):
                value = entry["localizations"]["zh-Hans"]["stringUnit"]["value"]
                self.assertNotEqual(value, entry["localizations"]["en"]["stringUnit"]["value"])
                self.assertTrue(has_chinese(value), f"zh-Hans value has no Chinese text: {value!r}")

    def test_every_module_catalog_key_is_present(self):
        modules = {}
        for name in MODULE_CATALOGS:
            payload = json.loads((MODULES_DIR / f"{name}.json").read_text(encoding="utf-8"))
            modules[name] = payload["locales"]
        facet = modules["facet"]
        wclab = modules["wclab"]
        # The full module catalogs are tracked: Facet 905 en / 906 zh (Facet
        # 0.2.6 plus GestaltX's 10 status-bar current-display keys, 22
        # Liquid Glass gray-scan keys, 38 switch/icon keys and 4 hint labels);
        # WCLab 548.
        self.assertEqual(len(facet["en"]), 905)
        self.assertEqual(len(facet["zh-Hans"]), 906)
        self.assertEqual(len(facet["zh-Hant"]), 906)
        for locale in ("en", "zh-Hans", "zh-Hant", "vi"):
            self.assertEqual(len(wclab[locale]), 548)
        facet_keys = set(facet["en"]) | set(facet["zh-Hans"]) | set(facet["zh-Hant"])
        wclab_keys = set(wclab["en"]) | set(wclab["zh-Hans"]) | set(wclab["zh-Hant"]) | set(wclab["vi"])
        for name, locales, keys in (("facet", facet, facet_keys), ("wclab", wclab, wclab_keys)):
            other_keys = wclab_keys if name == "facet" else facet_keys
            for key in sorted(keys):
                with self.subTest(module=name, key=key):
                    self.assertIn(key, self.strings)
                    entry = self.strings[key]["localizations"]
                    self.assertTrue(entry["en"]["stringUnit"]["value"].strip())
                    self.assertTrue(entry["zh-Hans"]["stringUnit"]["value"].strip())
                    # Keys overridden by the base catalog, extra_keys.tsv, or (for Facet keys)
                    # WCLab's precedence are checked for presence above; the owner supplies the text.
                    if key in self.base_keys or key in self.extra_keys or key in other_keys:
                        continue
                    self.assertEqual(entry["en"]["stringUnit"]["value"], locales["en"].get(key, key))
                    self.assertEqual(entry["zh-Hans"]["stringUnit"]["value"], locales["zh-Hans"][key])
                    self.assertEqual(entry["zh-Hant-TW"]["stringUnit"]["value"], locales["zh-Hant"][key])
                    self.assertEqual(entry["zh-Hant-HK"]["stringUnit"]["value"], locales["zh-Hant"][key])

    def test_merged_shell_and_text_keys_exist(self):
        required = {
            "Facet": "Facet",
            "WeChat": "微信",
            "WeChat Lab": "微信实验室",
            "Experiment Keys": "实验开关",
            "Lab Tools": "实验工具",
            "All": "全部",
            "Restore backups from every Facet tool": "还原 Facet 各工具的备份",
            "Edit WeChat's chat Easter eggs.": "编辑微信聊天彩蛋。",
            "WCLab": "WCLab",
            "hotd0g": "hotd0g",
            "Direct hosts": "直连主机",
            # Facet 0.2.6 English gaps (audit 4.2). Credits / License / Restore this backup?
            # already exist in the base catalog; the signing mismatch key ships in Facet's zh files.
            "Could not reach the helper service: ": "无法连接辅助服务：",
            "No modifiable disclosure tone files were found.": "未找到可修改的通话录音提示音文件。",
            "No pairing file, no computer and no jailbreak. A plain self-signed certificate is enough; the Siri entitlement is optional. Available features vary by iOS version, device and signing.":
                "不需要配对文件、不用连电脑、不用越狱。普通自签名证书即可，Siri 权限为可选项。可用功能因 iOS 版本、设备与签名而异。",
            "Replaces the three call-recording disclosure tones with silence. The originals are backed up before the first change.":
                "把三个通话录音提示音替换为静音。首次修改前会备份原始文件。",
            "Safety check failed: invalid layout structure. Aborted without writing.":
                "安全校验未通过：布局结构无效，已中止写入。",
            "Safety check failed: widget count mismatch. Aborted without writing.":
                "安全校验未通过：小组件数量不一致，已中止写入。",
        }
        for key, chinese in required.items():
            with self.subTest(key=key):
                self.assertIn(key, self.strings)
                self.assertEqual(self.strings[key]["localizations"]["zh-Hans"]["stringUnit"]["value"], chinese)
        for key in ("Credits", "License", "Restore this backup?"):
            self.assertIn(key, self.strings)
        signing = (
            "Signing / Bundle ID mismatch: the system helper rejected the XPC connection. Set the app's Bundle ID to "
            "match your certificate's App ID when signing, or install via SideStore / AltStore / LiveContainer / a "
            "wildcard certificate."
        )
        self.assertIn(signing, self.strings)
        self.assertIn("签名证书与 Bundle ID 不匹配", self.strings[signing]["localizations"]["zh-Hans"]["stringUnit"]["value"])
        # Facet shipped this one in Chinese but not English; the key is the English source.
        self.assertEqual(self.strings[signing]["localizations"]["en"]["stringUnit"]["value"], signing)


if __name__ == "__main__":
    unittest.main()
