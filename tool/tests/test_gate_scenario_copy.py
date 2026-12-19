"""Scene failures keep distinct copy instead of one generic save label."""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
CORE = ROOT / "apps" / "gate_gui" / "lib" / "core"
TEST = ROOT / "apps" / "gate_gui" / "test"
SCENARIO_FILES = ("scenarios.dart", "scenarios_asia.dart", "scenarios_europe.dart")

NEW_KEYS = (
    "scenario_busy",
    "scenario_stale_revision",
    "scenario_preview_stale",
    "scenario_not_found",
    "scenario_storage_failed",
    "scenario_operation_reused",
    "scenario_restore_unavailable",
    "scenario_query_failed",
)

LABELS = {
    "SCENARIO_BUSY": "scenario_busy",
    "SCENARIO_STALE_REVISION": "scenario_stale_revision",
    "SCENARIO_PREVIEW_STALE": "scenario_preview_stale",
    "SCENARIO_NOT_FOUND": "scenario_not_found",
    "SCENARIO_STORAGE_UNAVAILABLE": "scenario_storage_failed",
    "SCENARIO_SAVE_FAILED": "scenario_storage_failed",
    "SCENARIO_OPERATION_REUSED": "scenario_operation_reused",
    "SCENARIO_RESTORE_UNAVAILABLE": "scenario_restore_unavailable",
    "SCENARIO_QUERY_FAILED": "scenario_query_failed",
    "SCENARIO_INVALID_NAME": "scenario_validation_name",
}


def _catalogs() -> dict[str, str]:
    blocks: dict[str, str] = {}
    for name in SCENARIO_FILES:
        source = (CORE / "l10n" / name).read_text(encoding="utf-8")
        pattern = re.compile(
            r"const kScenario(\w+) = <String, String>\{(.*?)\n\};", re.S
        )
        for match in pattern.finditer(source):
            blocks[match.group(1)] = match.group(2)
    return blocks


class ScenarioErrorCopy(unittest.TestCase):
    def test_every_locale_names_busy_stale_and_unconfirmed_scenes(self):
        blocks = _catalogs()
        self.assertEqual(len(blocks), 21)
        for name, block in blocks.items():
            for key in NEW_KEYS:
                match = re.search(
                    rf"'{key}':\s*\n?\s*(['\"])(.*?)\1,", block
                )
                self.assertIsNotNone(match, f"{name}/{key}")
                self.assertTrue(match.group(2).strip(), f"{name}/{key} is empty")

    def test_each_code_maps_to_its_own_label(self):
        source = (CORE / "scenario_errors.dart").read_text(encoding="utf-8")
        for code, key in LABELS.items():
            self.assertIn(f"'{code}'", source, code)
            self.assertIn(f"'{key}'", source, code)
        self.assertIn("_ => 'scenario_save_failed'", source)

    def test_the_controller_and_test_name_the_codes(self):
        controller = (
            ROOT / "apps" / "gate_gui" / "lib" / "state" / "scenarios_controller.dart"
        ).read_text(encoding="utf-8")
        test = (TEST / "user_facing_errors_test.dart").read_text(encoding="utf-8")
        for code in LABELS:
            if code == "SCENARIO_INVALID_NAME":
                continue
            self.assertIn(f"'{code}'", controller, code)
            self.assertIn(f"'{code}'", test, code)


if __name__ == "__main__":
    unittest.main()
