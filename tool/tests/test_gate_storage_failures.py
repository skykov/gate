"""Device storage failures name the data, not the generic operation failure."""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
CORE = ROOT / "apps" / "gate_gui" / "lib" / "core"
L10N = CORE / "l10n"
ANDROID = ROOT / "apps" / "gate_gui" / "android" / "app" / "src" / "main" / "kotlin" / "xyz" / "gate" / "vpn"

LOCALES = (
    "ar", "de", "en", "es", "fa", "fr", "id", "it", "ja", "ko", "nl",
    "pl", "pt", "ru", "th", "tr", "uk", "vi", "zh_cn", "zh_hk", "zh_tw",
)

CODES = (
    "CLEAR_ALL_FAILED",
    "LOCAL_PREFERENCES_FAILED",
    "PROFILE_STORE_FAILED",
    "PER_APP_STORE_FAILED",
    "PER_APP_CATALOG_FAILED",
    "CHAIN_FILE_READ_FAILED",
)

REMEDIES = {
    "CLEAR_ALL_FAILED": "diag_fix_retry",
    "LOCAL_PREFERENCES_FAILED": "diag_fix_check_app_data",
    "PROFILE_STORE_FAILED": "diag_fix_check_app_data",
    "PER_APP_STORE_FAILED": "diag_fix_check_app_data",
    "PER_APP_CATALOG_FAILED": "diag_fix_retry",
    "CHAIN_FILE_READ_FAILED": "diag_fix_choose_chain_file",
}

# The Android shell names some storage conditions after the screen that hit
# them. They must keep resolving onto the engine names that have copy.
ALIASES = {
    "RECENTS_SETTINGS_FAILED": "LOCAL_PREFERENCES_FAILED",
    "PLATFORM_LOCALE_SAVE_FAILED": "LOCAL_PREFERENCES_FAILED",
    "ENGINE_IPC_CLOSED": "ENGINE_IPC_UNAVAILABLE",
    "ENGINE_IPC_TIMEOUT": "ENGINE_REQUEST_TIMEOUT",
}


class StorageFailureCopy(unittest.TestCase):
    def test_every_catalogue_names_each_storage_failure(self):
        entry = re.compile(r"'([A-Za-z0-9_]+)':\s*\n?\s*'((?:[^'\\]|\\.)*)'")
        for locale in LOCALES:
            path = L10N / f"{locale}.dart"
            self.assertTrue(path.is_file(), locale)
            entries = dict(entry.findall(path.read_text(encoding="utf-8")))
            for code in CODES:
                key = f"diag_fail_{code}"
                self.assertIn(key, entries, f"{locale}/{key}")
                self.assertTrue(entries[key].strip(), f"{locale}/{key} is empty")

    def test_each_storage_failure_gets_its_own_remediation(self):
        source = (CORE / "user_facing_errors.dart").read_text(encoding="utf-8")
        anchor = "final remediation = switch (resolved)"
        self.assertIn(anchor, source)
        block = source[source.index(anchor):]
        for code, fix in REMEDIES.items():
            self.assertIn(f"'{code}'", block)
            self.assertIn(f"'{fix}'", block)

    def test_android_spellings_resolve_to_the_engine_names(self):
        aliases = (CORE / "engine_code_aliases.dart").read_text(encoding="utf-8")
        for code, canonical in ALIASES.items():
            self.assertIn(f"'{code}': '{canonical}'", aliases)
        shell = "\n".join(
            (ANDROID / name).read_text(encoding="utf-8")
            for name in (
                "AndroidEngineMethodHandler.kt",
                "MainActivity.kt",
                "VpnControlClient.kt",
            )
        )
        for code in ALIASES:
            self.assertIn(f'"{code}"', shell, code)
        # The Android shell owns the storage failures; the engine never sends
        # PROFILE_STORE_FAILED / PER_APP_STORE_FAILED on its own.
        for code in ("PROFILE_STORE_FAILED", "PER_APP_STORE_FAILED", "PER_APP_CATALOG_FAILED"):
            self.assertIn(f'"{code}"', shell, code)
        self.assertIn('"CHAIN_FILE_READ_FAILED"', shell)

    def test_the_flutter_test_pins_the_aliases(self):
        test = (ROOT / "apps" / "gate_gui" / "test" / "user_facing_errors_test.dart").read_text(encoding="utf-8")
        for code in (*CODES, *ALIASES):
            self.assertIn(code, test, code)


if __name__ == "__main__":
    unittest.main()
