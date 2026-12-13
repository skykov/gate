"""A version bump must not rewrite a third-party pin.

`webpki-roots = "1.0.12"` shares its digits with an app version. A blanket
string replace turned it into `"1.0.13"`, which offline resolution cannot
satisfy, and the failure only appears as a confusing "failed to select a
version" an hour later in CI. This test names the collision instead.
"""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
WORKSPACE = ROOT / "Cargo.toml"
APP_VERSION = re.compile(r'^version = "(\d+\.\d+\.\d+)"$', re.M)
DEPENDENCY = re.compile(r'^([a-z0-9_-]+) = "(\d+\.\d+\.\d+)"$', re.M)


class VersionBumpCollateralTest(unittest.TestCase):
    def test_a_dependency_is_not_pinned_to_the_app_version(self) -> None:
        text = WORKSPACE.read_text(encoding="utf-8")
        match = APP_VERSION.search(text)
        self.assertIsNotNone(match, "no workspace version line")
        version = match.group(1)
        collided = [
            name
            for name, pinned in DEPENDENCY.findall(text)
            # The workspace version line itself is a `key = "x.y.z"` match.
            if pinned == version and name != "version"
        ]
        self.assertEqual(
            collided,
            [],
            f"these dependencies are pinned to the app version {version}: "
            + ", ".join(collided)
            + " -- a blanket version bump rewrote a third-party constraint",
        )


if __name__ == "__main__":
    unittest.main()
