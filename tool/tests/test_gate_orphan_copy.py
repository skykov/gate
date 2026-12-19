"""Android refusals without a Gate prompt in front none the user can act on."""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
L10N = ROOT / "apps" / "gate_gui" / "lib" / "core" / "l10n"
CORE = ROOT / "apps" / "gate_gui" / "lib" / "core"
ANDROID = ROOT / "apps" / "gate_gui" / "android" / "app" / "src" / "main" / "kotlin" / "xyz" / "gate" / "vpn"
TEST = ROOT / "apps" / "gate_gui" / "test" / "user_facing_errors_test.dart"
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"

LOCALES = (
    "ar", "de", "en", "es", "fa", "fr", "id", "it", "ja", "ko", "nl",
    "pl", "pt", "ru", "th", "tr", "uk", "vi", "zh_cn", "zh_hk", "zh_tw",
)
CODES = (
    "CONFIRMATION_REQUIRED",
    "INVALID_PROFILE",
    "PROTON_RESULT_UNCONFIRMED",
    "TERMS_NOT_ACCEPTED",
    "WARP_IDENTITY_REQUIRED",
)
REMEDIES = {
    "CONFIRMATION_REQUIRED": "diag_fix_confirm_action",
    "TERMS_NOT_ACCEPTED": "diag_fix_accept_terms",
    "PROTON_RESULT_UNCONFIRMED": "diag_fix_retry",
    "WARP_IDENTITY_REQUIRED": "diag_fix_refresh_or_replace_identity",
}
FIX_KEYS = ("diag_fix_confirm_action", "diag_fix_accept_terms")
EMITTERS = {
    "AndroidEngineMethodHandler.kt": ("CONFIRMATION_REQUIRED", "TERMS_NOT_ACCEPTED", "INVALID_PROFILE"),
    "GateVpnService.kt": ("CONFIRMATION_REQUIRED", "INVALID_PROFILE", "WARP_IDENTITY_REQUIRED"),
    "VpnControlClient.kt": ("PROTON_RESULT_UNCONFIRMED",),
}


class OrphanCodeCopy(unittest.TestCase):
    def test_every_locale_names_the_unnamed_android_refusals(self) -> None:
        for locale in LOCALES:
            source = (L10N / f"{locale}.dart").read_text(encoding="utf-8")
            for code in CODES:
                key = f"diag_fail_{code}"
                match = re.search(
                    rf"'{key}':\s*\n?\s*'((?:[^'\\]|\\.)*)'", source
                )
                self.assertIsNotNone(match, f"{locale}/{key}")
                self.assertTrue(match.group(1).strip(), f"{locale}/{key} is empty")
            for key in FIX_KEYS:
                match = re.search(
                    rf"'{key}':\s*\n?\s*'((?:[^'\\]|\\.)*)'", source
                )
                self.assertIsNotNone(match, f"{locale}/{key}")
                self.assertTrue(match.group(1).strip(), f"{locale}/{key} is empty")

    def test_the_remediation_switch_names_them(self) -> None:
        source = (CORE / "user_facing_errors.dart").read_text(encoding="utf-8")
        for code, key in REMEDIES.items():
            self.assertIn(f"'{code}' => '{key}'", source, code)
        self.assertIn("_ => 'diag_fix_default'", source)

    def test_android_shell_still_emits_them(self) -> None:
        for name, codes in EMITTERS.items():
            source = (ANDROID / name).read_text(encoding="utf-8")
            for code in codes:
                self.assertIn(f'"{code}"', source, f"{name}/{code}")

    def test_the_flutter_test_pins_the_codes(self) -> None:
        source = TEST.read_text(encoding="utf-8")
        for code in CODES:
            self.assertIn(f"'{code}'", source, code)
        for key in FIX_KEYS:
            self.assertIn(f"'{key}'", source, key)
        self.assertIn(
            "Android refusals that never reach a prompt still name their cause",
            source,
        )

    def test_ci_runs_the_guard(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn("python3 -m unittest tool.tests.test_gate_orphan_copy", workflow)


if __name__ == "__main__":
    unittest.main()
