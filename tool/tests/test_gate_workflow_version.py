"""The build must never stamp a version it was not told to.

A dispatch that leaves the version input alone used to inherit a hard-coded
default, so a 1.0.22 build produced artefact names, a manifest and mirror URLs
that all said 1.0.14. The default is now "auto" and every job resolves the
version from Cargo.toml, which is the only place the version is authored.
"""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"
CARGO = ROOT / "Cargo.toml"

BUILDING_JOBS = ("windows", "android")
VERSION_JOBS = BUILDING_JOBS + ("manifest",)


def _workflow() -> str:
    return WORKFLOW.read_text(encoding="utf-8")


def _workspace_version() -> str:
    for line in CARGO.read_text(encoding="utf-8").splitlines():
        match = re.match(r'^version = "(.*)"$', line)
        if match:
            return match.group(1)
    raise AssertionError("Cargo.toml has no workspace version")


def _job_block(text: str, name: str) -> str:
    lines = text.splitlines()
    start = None
    for index, line in enumerate(lines):
        if line == f"  {name}:":
            start = index
            break
    if start is None:
        raise AssertionError(f"workflow has no job {name!r}")
    block = [lines[start]]
    for line in lines[start + 1 :]:
        if line.startswith("  ") and not line.startswith("   ") and line.strip():
            break
        block.append(line)
    return "\n".join(block)


class BuildVersionTests(unittest.TestCase):
    def test_the_dispatch_default_is_not_a_literal_version(self) -> None:
        text = _workflow()
        self.assertEqual(
            re.findall(r'^\s+default: "[0-9]+\.[0-9]+\.[0-9]+"', text, re.MULTILINE),
            [],
            "a literal version default silently stamps stale artefact names",
        )
        input_block = text.split("      only:", 1)[0]
        self.assertIn('default: "auto"', input_block)

    def test_every_building_job_resolves_the_version_from_cargo(self) -> None:
        text = _workflow()
        for name in VERSION_JOBS:
            block = _job_block(text, name)
            self.assertIn(
                "name: Resolve version",
                block,
                f"{name} must resolve the version before it names anything",
            )
            self.assertIn("Cargo.toml", block, name)
            self.assertIn("GITHUB_ENV", block, name)
            self.assertIn('if [ -z "$version" ] || [ "$version" = "auto" ]', block, name)
            self.assertIn('version="${version#v}"', block, name)

    def test_the_resolved_version_matches_the_authored_one(self) -> None:
        """The sed in the workflow and this test must agree on where the version lives."""
        version = _workspace_version()
        self.assertRegex(version, r"^[0-9]+\.[0-9]+\.[0-9]+$")
        self.assertIn(f'version = "{version}"', CARGO.read_text(encoding="utf-8"))
        for name in VERSION_JOBS:
            self.assertIn(
                "sed -n 's/^version = \"\\(.*\\)\"$/\\1/p' Cargo.toml",
                _job_block(_workflow(), name).replace("\\\\", "\\"),
                f"{name} must read the same version line the tests read",
            )


if __name__ == "__main__":
    unittest.main()
