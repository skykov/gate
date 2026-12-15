"""Every guard module under tool/tests has to run in CI.

A guard that nobody runs catches nothing. The workflow lists its steps by
module name, so a new module can be added and silently left out; this test
compares the two sets and fails on either direction.
"""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"
TESTS = ROOT / "tool" / "tests"


def modules_on_disk() -> set[str]:
    return {path.stem for path in TESTS.glob("test_*.py")}


def modules_in_workflow() -> set[str]:
    text = WORKFLOW.read_text(encoding="utf-8")
    return set(re.findall(r"tool[./]tests[/.](test_[a-z0-9_]+)", text))


class EveryGuardRunsInCi(unittest.TestCase):
    def test_no_guard_is_left_out_of_the_pipeline(self):
        missing = modules_on_disk() - modules_in_workflow()
        self.assertEqual(
            missing,
            set(),
            "these guard modules never run in CI: " + ", ".join(sorted(missing)),
        )

    def test_the_pipeline_does_not_name_a_missing_guard(self):
        gone = modules_in_workflow() - modules_on_disk()
        self.assertEqual(
            gone,
            set(),
            "the workflow runs modules that no longer exist: "
            + ", ".join(sorted(gone)),
        )


if __name__ == "__main__":
    unittest.main()
