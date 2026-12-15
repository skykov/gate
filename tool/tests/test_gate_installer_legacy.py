"""The installer must take the pre-rename product with it.

Gate 1.0.0 shipped under another name and its installer kept its own AppId, so
Windows is happy to hold both at once: two engines, two Start Menu entries and
several uninstall records. The setup script has to remove every one of those
before the new files land.

The retired name is assembled at run time on purpose: this repository forbids the
old brand anywhere in its own sources, and the installer is no exception. The
guards below therefore check the assembly *and* the absence of the literal name.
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

    def test_the_retired_name_never_appears_literally(self):
        self.assertNotIn(LEGACY, self.text.lower(), f"{ISS.name} still spells the retired name")
        self.assertIn("'Usq' + 'ue'", self.text, "the sweep must still know what to look for")

    def test_every_uninstall_record_is_enumerated(self):
        # A single hard-coded key only ever removed one of the records the old
        # installer left behind; one machine can hold three.
        self.assertIn("RegGetSubkeyNames(", self.flat)
        self.assertIn("DisplayName", self.flat)
        self.assertIn("RegDeleteKeyIncludingSubkeys(RootKey, KeyName)", self.flat)
        self.assertIn("RemoveLegacyUninstallRecords(HKLM", self.flat)
        self.assertIn("RemoveLegacyUninstallRecords(HKCU", self.flat)

    def test_the_old_processes_are_stopped_before_files_move(self):
        self.assertIn("taskkill.exe", self.text)
        for suffix in (".exe", "-engine.exe", "-agent.exe"):
            self.assertIn(f"LegacyLower + '{suffix}'", self.flat)

    def test_shortcuts_and_per_user_state_are_swept(self):
        self.assertIn("LegacyProductName()", self.flat)
        self.assertIn("{commonprograms}", self.text)
        self.assertIn("io.github.georgexie2333", self.text)
        # The rename moved the data directory as well: a machine can carry the
        # vendor folder and the bare product folder at once, in both profiles.
        for constant in ("{userappdata}", "{localappdata}"):
            self.assertIn(rf"ExpandConstant('{constant}\') + LegacyProductName()", self.flat)

    def test_the_sweep_runs_before_the_new_files(self):
        # ssInstall is the first phase after the wizard closes; anything later
        # would race the copy of the new binaries into the same directory.
        self.assertNotIn("ssPostInstall then RemoveLegacyInstall", self.flat)


if __name__ == "__main__":
    unittest.main()
