"""Account rows that switch the active account on tap carry a trailing chevron."""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
PROFILES = ROOT / "apps" / "gate_gui" / "lib" / "screens" / "profiles_screen.dart"
TEST = ROOT / "apps" / "gate_gui" / "test" / "profile_row_chevron_test.dart"
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"


class ProfileRowChevron(unittest.TestCase):
    def test_only_the_row_that_activates_an_account_shows_the_chevron(self) -> None:
        source = PROFILES.read_text(encoding="utf-8")
        guard = source.index("if (!selected) ...<Widget>[")
        chevron = source.index("LucideIcons.chevronRightDir,")
        self.assertLess(guard, chevron)
        self.assertIn("ExcludeSemantics(", source)
        self.assertIn("color: theme.colorScheme.onSurfaceVariant,", source)
        self.assertIn("key: selected ? null : ValueKey('profile-activate-${profile.id}'),", source)

    def test_the_widget_test_covers_the_activating_row(self) -> None:
        source = TEST.read_text(encoding="utf-8")
        self.assertIn(
            "only the account row that can be made active shows a chevron",
            source,
        )
        self.assertIn("LucideIcons.chevronRightDir", source)
        self.assertIn("profile-activate-work", source)
        self.assertIn("debugDefaultTargetPlatformOverride = null;", source)

    def test_ci_runs_the_test_and_the_guard(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn("test/profile_row_chevron_test.dart", workflow)
        self.assertIn(
            "python3 -m unittest tool.tests.test_gate_profile_row_chevron",
            workflow,
        )


if __name__ == "__main__":
    unittest.main()
