"""A network save takes its data generation before it first awaits.

While a save waits on the capability query the user can switch accounts or
clear data. The save must re-check the generation and the account it was
prepared for before it reaches the engine queue.
"""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
CONTROLLER = ROOT / "apps" / "gate_gui" / "lib" / "state" / "app_controller.dart"
TEST = ROOT / "apps" / "gate_gui" / "test" / "network_save_generation_test.dart"
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"


def save_network_body() -> str:
    source = CONTROLLER.read_text(encoding="utf-8")
    start = source.index("  Future<bool> saveNetwork(")
    end = source.index("  void setActiveProfile(", start)
    return source[start:end]


class NetworkSaveGeneration(unittest.TestCase):
    def test_the_generation_is_captured_before_the_first_await(self) -> None:
        body = save_network_body()
        self.assertEqual(body.count("final generation = _dataGeneration;"), 1)
        self.assertLess(
            body.index("final generation = _dataGeneration;"),
            body.index("await _refreshCapabilities()"),
        )
        self.assertLess(
            body.index("final generation = _dataGeneration;"),
            body.index("await networkSettings.save("),
        )

    def test_the_queue_recheck_covers_generation_and_account(self) -> None:
        body = save_network_body()
        self.assertIn(
            "generation != _dataGeneration ||\n        updated.id != activeProfileId",
            body,
        )
        self.assertIn("if (!profileWritesAllowed ||\n        _disposed ||\n        _clearing ||", body)

    def test_the_widget_test_holds_capabilities_and_switches_account(self) -> None:
        source = TEST.read_text(encoding="utf-8")
        self.assertIn("class _HeldCapabilitiesEngine extends FakeEngineClient", source)
        self.assertIn("final Completer<void> capabilitiesGate = Completer<void>();", source)
        self.assertIn(
            "const EngineCapabilities(\n      networkSettingsApplication: true,",
            source,
        )
        self.assertIn("tlsFingerprints: TlsFingerprint.values,", source)
        self.assertIn(
            "a network save held on capabilities does not land on the next account",
            source,
        )
        self.assertIn(
            "a network save held on capabilities still lands for the active account",
            source,
        )
        self.assertIn("app.setActiveProfile(other.id);", source)
        self.assertIn("expect(await saving, isFalse);", source)
        self.assertIn("expect(engine.settingsSequence, 0);", source)

    def test_ci_runs_the_test_and_the_guard(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn("test/network_save_generation_test.dart", workflow)
        self.assertIn(
            "python3 -m unittest tool.tests.test_gate_network_save_guard",
            workflow,
        )


if __name__ == "__main__":
    unittest.main()
