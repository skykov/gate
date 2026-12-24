"""The navigation calls the local proxy and per-app VPN by their own names."""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
L10N = ROOT / "apps" / "gate_gui" / "lib" / "core" / "l10n"
REFINEMENTS = L10N / "ux_refinements.dart"
APP_TEST = ROOT / "apps" / "gate_gui" / "test" / "app_test.dart"
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"

LOCALES = (
    "ar", "de", "en", "es", "fa", "fr", "id", "it", "ja", "ko", "nl",
    "pl", "pt", "ru", "th", "tr", "uk", "vi", "zh_cn", "zh_hk", "zh_tw",
)


def value(source: str, key: str) -> str:
    match = re.search(r"'" + re.escape(key) + r"':\s*'([^']*)',", source)
    if not match:
        raise AssertionError(f"{key} is missing")
    return match.group(1)


class ProxyNames(unittest.TestCase):
    def test_each_locale_separates_the_local_proxy_from_per_app_vpn(self) -> None:
        for locale in LOCALES:
            source = (L10N / f"{locale}.dart").read_text(encoding="utf-8")
            nav = value(source, "nav_proxy")
            title = value(source, "proxy")
            per_app = value(source, "per_app_proxy")
            self.assertTrue(nav, f"{locale}/nav_proxy is empty")
            self.assertEqual(nav, title, f"{locale} nav and title disagree")
            self.assertTrue(per_app, f"{locale}/per_app_proxy is empty")
            self.assertNotEqual(nav, per_app, f"{locale} reuses one name for both")
            self.assertNotIn("proxy", per_app.lower(), f"{locale}/per_app_proxy still says proxy")
            self.assertIn("{count}", value(source, "per_app_proxy_on"), f"{locale}/per_app_proxy_on")
            self.assertTrue(value(source, "per_app_proxy_enable"), f"{locale}/per_app_proxy_enable")

    def test_english_and_chinese_names_are_pinned(self) -> None:
        english = (L10N / "en.dart").read_text(encoding="utf-8")
        chinese = (L10N / "zh_cn.dart").read_text(encoding="utf-8")
        self.assertEqual(value(english, "nav_proxy"), "Local proxy")
        self.assertEqual(value(english, "per_app_proxy"), "Per-app VPN")
        self.assertEqual(value(chinese, "nav_proxy"), "本机代理")
        self.assertEqual(value(chinese, "per_app_proxy"), "分应用 VPN")

    def test_chinese_route_actions_through_gate_no_longer_say_proxy(self) -> None:
        source = REFINEMENTS.read_text(encoding="utf-8")
        self.assertEqual(source.count("'routing_action_proxy': '经 GateRoute',"), 3)
        self.assertNotIn("'routing_action_proxy': '代理',", source)

    def test_widget_tests_follow_the_new_names(self) -> None:
        source = APP_TEST.read_text(encoding="utf-8")
        for literal in (
            "'Home', 'Profiles', 'Local proxy', 'Settings'",
            "'Per-app VPN'",
            "'VPN only selected apps'",
            "'分应用 VPN'",
            "'وكيل محلي'",
        ):
            self.assertIn(literal, source)

    def test_ci_runs_the_guard(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn("python3 -m unittest tool.tests.test_gate_proxy_name", workflow)


if __name__ == "__main__":
    unittest.main()
