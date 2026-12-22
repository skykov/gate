"""A manual update check reports its outcome inside the update card."""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
CONTROLLER = ROOT / "apps" / "gate_gui" / "lib" / "state" / "app_controller.dart"
SETTINGS = ROOT / "apps" / "gate_gui" / "lib" / "screens" / "settings_screen.dart"
TEST = ROOT / "apps" / "gate_gui" / "test" / "settings_update_result_test.dart"
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"


class UpdateCheckResultInCard(unittest.TestCase):
    def test_the_controller_keeps_the_last_manual_check_outcome(self) -> None:
        source = CONTROLLER.read_text(encoding="utf-8")
        self.assertIn("String? updateCheckSummary;", source)
        self.assertEqual(source.count("updateCheckSummary = null;"), 6)
        self.assertIn("updateCheckSummary = lastNotice;", source)
        # Downloading, installing, finishing an install and dismissing the
        # notice each retire the earlier check outcome.
        self.assertIn(
            "    updateError = null;\n    updateCheckSummary = null;\n"
            "    lastError = null;",
            source,
        )
        self.assertIn(
            "  void clearNotice() {\n    lastNotice = null;\n"
            "    updateCheckSummary = null;",
            source,
        )
        self.assertIn(
            "    if (success) return;\n    downloadedUpdatePath = null;\n"
            "    updateDownloadedBytes = 0;\n    updateTotalBytes = 0;\n"
            "    updateCheckSummary = null;",
            source,
        )
        self.assertLess(
            source.index("updatePhase = UpdateOperationPhase.checking;\n"
                         "    updateError = null;\n    updateCheckSummary = null;"),
            source.index("updateCheckSummary = lastNotice;"),
        )

    def test_the_update_card_shows_the_outcome_and_drops_the_page_notice(self) -> None:
        source = SETTINGS.read_text(encoding="utf-8")
        self.assertIn(
            "controller.visibleNotice == controller.updateCheckSummary",
            source,
        )
        self.assertIn(
            "if (!controller.updateOperationActive && "
            "controller.updateError == null)\n"
            "          if (controller.updateCheckSummary case final summary?) "
            "...<Widget>[",
            source,
        )
        self.assertIn("key: const ValueKey('update-check-result'),", source)
        self.assertIn("? LucideIcons.packageCheck", source)
        self.assertIn(": LucideIcons.circleCheck,", source)

    def test_the_widget_test_covers_success_available_and_failure(self) -> None:
        source = TEST.read_text(encoding="utf-8")
        self.assertIn(
            "Check now reports an up-to-date outcome inside the update card",
            source,
        )
        self.assertIn(
            "Check now names an available release inside the update card",
            source,
        )
        self.assertIn(
            "a failed check clears the earlier inline result and shows the error",
            source,
        )
        self.assertIn(
            "dismissing the notice also drops the inline check result",
            source,
        )
        self.assertIn("app.clearNotice();", source)
        self.assertIn("const ValueKey('update-check-result')", source)
        self.assertIn("engine.updateCheckError = const EngineException(", source)
        self.assertIn("section: AppSection.settings,", source)

    def test_ci_runs_the_test_the_guard_and_the_analyzer(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn("test/settings_update_result_test.dart", workflow)
        self.assertIn("python3 -m unittest tool.tests.test_gate_update_result", workflow)
        self.assertIn("lib/screens/settings_screen.dart", workflow)


if __name__ == "__main__":
    unittest.main()
