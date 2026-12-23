"""The clear-data panel explains the update-install guard in its own context."""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
PANEL = ROOT / "apps" / "gate_gui" / "lib" / "widgets" / "clear_data_panel.dart"
TEST = ROOT / "apps" / "gate_gui" / "test" / "clear_data_panel_test.dart"
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"


class ClearInstallFeedback(unittest.TestCase):
    def test_the_panel_prefers_install_reason_only_for_installing_state(self) -> None:
        source = PANEL.read_text(encoding="utf-8")
        self.assertIn(
            "controller.updatePhase == UpdateOperationPhase.installing",
            source,
        )
        self.assertIn(
            "controller.strings.get('diag_fail_UPDATE_INSTALL_IN_PROGRESS')",
            source,
        )
        self.assertIn(
            "controller.lastError ?? controller.strings.get('operation_failed')",
            source,
        )

    def test_widget_tests_cover_stale_confirmation_and_cancel(self) -> None:
        source = TEST.read_text(encoding="utf-8")
        self.assertIn(
            "stale clear confirmation shows update-install reason instead of old error",
            source,
        )
        self.assertIn("app.updatePhase = UpdateOperationPhase.installing;", source)
        self.assertIn("expect(app.lastError, 'stale clear failure');", source)
        self.assertIn("cancelling clear confirmation does not show a failure", source)

    def test_ci_runs_the_widget_regression(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn("test/clear_data_panel_test.dart", workflow)
        self.assertIn("tool.tests.test_gate_clear_install_feedback", workflow)


if __name__ == "__main__":
    unittest.main()
