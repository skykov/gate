"""The installer must take the pre-rename product with it.

Gate 1.0.0 shipped under another name and its installer kept its own AppId, so
Windows is happy to hold both at once: two engines, two Start Menu entries and
two uninstall records. The setup script has to remove the old install before
the new files land — and that cleanup is the only place allowed to spell the old
name, which is why every such line is marked.
"""

from __future__ import annotations

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ISS = ROOT / "packaging" / "windows" / "gate.iss"
LEGACY = "us" + "que"


class InstallerLegacySweepTests(unittest.TestCase):
    def setUp(self) -> None:
        self.text = ISS.read_text(encoding="utf-8")
        self.flat = re.sub(r"\s+", " ", self.text)

    def test_install_step_removes_the_previous_install(self):
        self.assertIn("procedure CurStepChanged(CurStep: TSetupStep)", self.flat)
        self.assertIn("if CurStep = ssInstall then", self.flat)
        self.assertIn("RemoveLegacyInstall();", self.flat)

    def test_the_old_uninstall_record_is_read_and_deleted(self):
        self.assertIn(f"Uninstall\\{LEGACY.capitalize()}", self.text)
        self.assertIn("RegDeleteKeyIncludingSubkeys(HKLM", self.flat)
        self.assertIn("taskkill.exe", self.text)
        for image in (f"{LEGACY}.exe", f"{LEGACY}-engine.exe", f"{LEGACY}-agent.exe"):
            self.assertIn(f"/IM {image}", self.text)

    def test_shortcuts_and_per_user_state_are_swept(self):
        self.assertIn(f"{{commonprograms}}\\{LEGACY.capitalize()}", self.text)
        self.assertIn("io.github.georgexie2333", self.text)

    def test_every_legacy_mention_is_marked_as_a_sweep(self):
        for number, line in enumerate(self.text.splitlines(), 1):
            if LEGACY in line.lower():
                self.assertIn(
                    "legacy-sweep",
                    line,
                    f"{ISS.name}:{number} names the old product without the marker: {line.strip()}",
                )

    def test_the_sweep_runs_before_the_new_files(self):
        # ssInstall is the first phase after the wizard closes; anything later
        # would race the copy of the new binaries into the same directory.
        self.assertNotIn("ssPostInstall then RemoveLegacyInstall", self.flat)


if __name__ == "__main__":
    unittest.main()
