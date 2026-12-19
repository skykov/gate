"""Android diagnostics export failures keep their own titles and remedies."""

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
    "DIAGNOSTICS_DESTINATION_FAILED",
    "DIAGNOSTICS_IN_PROGRESS",
)

REMEDIES = {
    "DIAGNOSTICS_DESTINATION_FAILED": "diag_fix_export_bundle",
    "DIAGNOSTICS_IN_PROGRESS": "diag_fix_retry",
}

# The diagnostics coordinator sends the plural prefix; the catalogue entry is
# singular. The alias keeps both spellings on the one title.
ALIASES = {
    "DIAGNOSTICS_SESSION_MISMATCH": "DIAGNOSTIC_SESSION_MISMATCH",
}


class DiagnosticsExportCopy(unittest.TestCase):
    def test_every_catalogue_names_each_diagnostics_export_failure(self):
        entry = re.compile(r"'([A-Za-z0-9_]+)':\s*\n?\s*'((?:[^'\\]|\\.)*)'")
        for locale in LOCALES:
            path = L10N / f"{locale}.dart"
            self.assertTrue(path.is_file(), locale)
            entries = dict(entry.findall(path.read_text(encoding="utf-8")))
            for code in CODES:
                key = f"diag_fail_{code}"
                self.assertIn(key, entries, f"{locale}/{key}")
                self.assertTrue(entries[key].strip(), f"{locale}/{key} is empty")
            self.assertIn("diag_fail_DIAGNOSTIC_SESSION_MISMATCH", entries, locale)

    def test_each_diagnostics_export_failure_gets_its_own_remediation(self):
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
                "AndroidDiagnosticsCoordinator.kt",
                "AndroidEngineMethodHandler.kt",
                "MainActivity.kt",
            )
        )
        for code in (*CODES, *ALIASES):
            self.assertIn(f'"{code}"', shell, code)

    def test_the_flutter_tests_pin_the_codes(self):
        errors_test = (TEST / "user_facing_errors_test.dart").read_text(encoding="utf-8")
        for code in (*CODES, *ALIASES):
            self.assertIn(code, errors_test, code)
        feedback_test = (TEST / "audit_platform_feedback_test.dart").read_text(encoding="utf-8")
        for code in (*CODES, *ALIASES):
            self.assertIn(code, feedback_test, code)


if __name__ == "__main__":
    unittest.main()
