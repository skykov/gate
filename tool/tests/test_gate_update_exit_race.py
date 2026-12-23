"""Quitting must retire an in-flight update operation, not leave it running."""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
CONTROLLER = ROOT / "apps" / "gate_gui" / "lib" / "state" / "app_controller.dart"
TEST = ROOT / "apps" / "gate_gui" / "test" / "audit_cleanup_test.dart"
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"


class UpdateExitRace(unittest.TestCase):
    def test_download_admits_exit_cleanup(self) -> None:
        source = CONTROLLER.read_text(encoding="utf-8")
        start = source.index("Future<void> downloadUpdate() async {")
        guard_end = source.index("final generation = ++_updateOperationGeneration;", start)
        guard = source[start:guard_end]
        self.assertIn("_exitCleanup != null", guard)

    def test_exit_cleanup_cancels_and_retires_the_download_generation(self) -> None:
        source = CONTROLLER.read_text(encoding="utf-8")
        start = source.index("Future<void> _disconnectForExit() async {")
        drain = source.index("await Future.wait(_pendingOperations.map", start)
        cleanup = source[start:drain]
        self.assertIn("_updateCancellation?.cancel();", cleanup)
        self.assertIn("_updateOperationGeneration++;", cleanup)

    def test_quit_download_regression_runs_in_ci(self) -> None:
        test_source = TEST.read_text(encoding="utf-8")
        self.assertIn(
            "quit cancels an in-flight update download before engine disconnect",
            test_source,
        )
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn("tool.tests.test_gate_update_exit_race", workflow)


if __name__ == "__main__":
    unittest.main()
