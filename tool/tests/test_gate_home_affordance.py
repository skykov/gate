"""Home readouts that open another view carry a trailing chevron on desktop."""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
HERO = ROOT / "apps" / "gate_gui" / "lib" / "widgets" / "home" / "home_hero.dart"
SCENARIO = ROOT / "apps" / "gate_gui" / "lib" / "widgets" / "home" / "home_scenario.dart"
ENDPOINT = (
    ROOT
    / "apps"
    / "gate_gui"
    / "lib"
    / "widgets"
    / "home"
    / "home_endpoint_subscription.dart"
)
TEST = ROOT / "apps" / "gate_gui" / "test" / "home_affordance_test.dart"
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"


class HomeReadoutAffordance(unittest.TestCase):
    def test_the_account_eyebrow_shows_a_menu_chevron(self) -> None:
        source = HERO.read_text(encoding="utf-8")
        self.assertIn(
            "Icon(LucideIcons.chevronDown, size: 16, color: muted),",
            source,
        )
        self.assertIn("key: const ValueKey('home-active-account'),", source)

    def test_the_scene_and_subscription_rows_end_with_a_chevron(self) -> None:
        for path in (SCENARIO, ENDPOINT):
            source = path.read_text(encoding="utf-8")
            self.assertIn("LucideIcons.chevronRightDir,", source, path.name)
            self.assertIn("size: 16,", source, path.name)
            self.assertIn("color: muted,", source, path.name)

    def test_the_widget_test_covers_desktop_and_phone(self) -> None:
        source = TEST.read_text(encoding="utf-8")
        self.assertIn(
            "desktop Home marks the account and scene readouts as openers",
            source,
        )
        self.assertIn(
            "phone Home keeps its plain readout rows without arrows",
            source,
        )
        self.assertIn("LucideIcons.chevronDown", source)
        self.assertIn("LucideIcons.chevronRightDir", source)
        self.assertIn("debugDefaultTargetPlatformOverride = null;", source)

    def test_ci_runs_the_test_and_the_guard(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn("test/home_affordance_test.dart", workflow)
        self.assertIn("python3 -m unittest tool.tests.test_gate_home_affordance", workflow)


if __name__ == "__main__":
    unittest.main()
