"""Endpoint subscription failures keep distinct copy instead of one state label."""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
CORE = ROOT / "apps" / "gate_gui" / "lib" / "core"
LIB = ROOT / "apps" / "gate_gui" / "lib"
ANDROID = ROOT / "apps" / "gate_gui" / "android" / "app" / "src" / "main" / "kotlin" / "xyz" / "gate" / "vpn"
TEST = ROOT / "apps" / "gate_gui" / "test"

LOCALES = (
    "en", "zh_CN", "zh_HK", "zh_TW", "ja", "ko", "es", "pt", "fr", "nl",
    "tr", "ru", "fa", "ar", "de", "id", "it", "pl", "th", "uk", "vi",
)

LABELS = {
    "SUBSCRIPTION_BUSY": "sub_err_busy",
    "SUBSCRIPTION_STORAGE_UNAVAILABLE": "sub_err_storage",
    "SUBSCRIPTION_INVALID_REQUEST": "sub_err_invalid_request",
    "SUBSCRIPTION_PROBE_UNAVAILABLE": "sub_err_probe_unavailable",
    "SUBSCRIPTION_RESULT_UNKNOWN": "sub_err_result_unknown",
}

EMITTERS = (
    ANDROID / "GateVpnService.kt",
    ANDROID / "VpnControlClient.kt",
    ANDROID / "AndroidEngineMethodHandler.kt",
    LIB / "services" / "engine_client.dart",
    LIB / "services" / "desktop_engine_client.dart",
    LIB / "state" / "endpoint_subscriptions_controller.dart",
)


def _locale_blocks() -> dict[str, str]:
    source = (CORE / "l10n" / "endpoint_subscriptions.dart").read_text(encoding="utf-8")
    parts = re.split(r"^  '([A-Za-z_]+)': \{$", source, flags=re.MULTILINE)
    return {parts[i]: parts[i + 1] for i in range(1, len(parts) - 1, 2)}


class SubscriptionErrorCopy(unittest.TestCase):
    def test_every_locale_names_busy_storage_and_unconfirmed_results(self):
        blocks = _locale_blocks()
        for locale in LOCALES:
            self.assertIn(locale, blocks, locale)
            block = blocks[locale]
            for key in LABELS.values():
                match = re.search(
                    rf"'{key}':\s*\n?\s*'((?:[^'\\]|\\.)*)'", block
                )
                self.assertIsNotNone(match, f"{locale}/{key}")
                self.assertTrue(match.group(1).strip(), f"{locale}/{key} is empty")

    def test_each_code_maps_to_its_own_label(self):
        source = (CORE / "app_strings.dart").read_text(encoding="utf-8")
        anchor = "String subscriptionErrorLabel(String code)"
        self.assertIn(anchor, source)
        block = source[source.index(anchor):]
        for code, key in LABELS.items():
            self.assertIn(f"'{code}' => get('{key}')", block)
        self.assertIn("_ => get('sub_err_unavailable')", block)

    def test_the_engine_and_clients_emit_the_named_codes(self):
        text = "\n".join(path.read_text(encoding="utf-8") for path in EMITTERS)
        for code in LABELS:
            self.assertIn(code, text, code)

    def test_the_flutter_test_pins_the_codes(self):
        test = (TEST / "user_facing_errors_test.dart").read_text(encoding="utf-8")
        for code in LABELS:
            self.assertIn(f"'{code}'", test, code)


if __name__ == "__main__":
    unittest.main()
