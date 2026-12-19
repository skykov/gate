"""Android control requests that overlap or close mid-flight say what stopped."""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
CORE = ROOT / "apps" / "gate_gui" / "lib" / "core"
L10N = CORE / "l10n"
ANDROID = ROOT / "apps" / "gate_gui" / "android" / "app" / "src" / "main" / "kotlin" / "xyz" / "gate" / "vpn"
TEST = ROOT / "apps" / "gate_gui" / "test"

LOCALES = (
    "ar", "de", "en", "es", "fa", "fr", "id", "it", "ja", "ko", "nl",
    "pl", "pt", "ru", "th", "tr", "uk", "vi", "zh_cn", "zh_hk", "zh_tw",
)

CODES = (
    "DISCONNECT_IN_PROGRESS",
    "RECONFIGURE_IN_PROGRESS",
    "CLEAR_ALL_IN_PROGRESS",
    "CLEAR_ALL_CANCELLED",
    "SENSITIVE_OUTPUT_IN_PROGRESS",
    "SENSITIVE_OUTPUT_CANCELLED",
)

# The screen that was closed before saving the diagnostic bundle used the
# plural spelling; the catalogue entry for it is singular.
ALIASES = {
    "DIAGNOSTICS_CANCELLED": "DIAGNOSTIC_CANCELLED",
}


class ControlRequestCopy(unittest.TestCase):
    def test_every_catalogue_names_each_control_failure(self):
        entry = re.compile(r"'([A-Za-z0-9_]+)':\s*\n?\s*'((?:[^'\\]|\\.)*)'")
        for locale in LOCALES:
            path = L10N / f"{locale}.dart"
            self.assertTrue(path.is_file(), locale)
            entries = dict(entry.findall(path.read_text(encoding="utf-8")))
            for code in CODES:
                key = f"diag_fail_{code}"
                self.assertIn(key, entries, f"{locale}/{key}")
                self.assertTrue(entries[key].strip(), f"{locale}/{key} is empty")
            self.assertIn("diag_fail_DIAGNOSTIC_CANCELLED", entries, locale)

    def test_each_control_failure_asks_for_a_retry(self):
        source = (CORE / "user_facing_errors.dart").read_text(encoding="utf-8")
        anchor = "final remediation = switch (resolved)"
        self.assertIn(anchor, source)
        block = source[source.index(anchor):]
        for code in CODES:
            self.assertIn(f"'{code}'", block, code)
        self.assertIn("=> 'diag_fix_retry'", block)

    def test_the_android_shell_sends_each_code_and_the_diagnostics_alias(self):
        shell = "\n".join(
            (ANDROID / name).read_text(encoding="utf-8")
            for name in ("MainActivity.kt", "VpnControlClient.kt")
        )
        for code in CODES:
            self.assertIn(f'"{code}"', shell, code)
        for code in ALIASES:
            self.assertIn(f'"{code}"', shell, code)
        aliases = (CORE / "engine_code_aliases.dart").read_text(encoding="utf-8")
        for code, canonical in ALIASES.items():
            self.assertIn(f"'{code}': '{canonical}'", aliases)

    def test_the_flutter_test_pins_the_codes(self):
        errors_test = (TEST / "user_facing_errors_test.dart").read_text(encoding="utf-8")
        for code in (*CODES, *ALIASES):
            self.assertIn(code, errors_test, code)


if __name__ == "__main__":
    unittest.main()
