"""Both Windows installers must register the Gate Agent service.

The engine refuses to connect when the demand-start service is missing
("the Gate Agent service is not installed" in
``crates/gate-engine/src/windows_agent.rs``). The MSI registered it from the
start; the Inno Setup script did not, so every Setup install — including the
1.0.29 one on the operator's machine — could never connect. This guard keeps the
two installers from drifting apart again.
"""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
INNO = ROOT / "packaging/windows/gate.iss"
WIX = ROOT / "packaging/windows/Gate.wxs"

SERVICE_NAME = "GateAgent"
DISPLAY_NAME = "Gate Agent"


class SetupRegistersTheAgentService(unittest.TestCase):
    def setUp(self) -> None:
        self.iss = INNO.read_text(encoding="utf-8")

    def test_the_setup_creates_the_service_with_the_msi_arguments(self) -> None:
        create = [
            line
            for line in self.iss.splitlines()
            if "sc.exe" in line and "create" in line and SERVICE_NAME in line
        ]
        self.assertTrue(create, "gate.iss never creates the Gate Agent service")
        line = create[0]
        self.assertIn("binPath=", line)
        self.assertIn("gate-agent.exe", line)
        self.assertIn("--service", line)
        self.assertIn("start= demand", line)
        self.assertIn(DISPLAY_NAME, line)

    def test_the_setup_passes_the_same_display_name_description_and_sddl(self) -> None:
        self.assertIn(f"description {SERVICE_NAME}", self.iss)
        self.assertIn("Least-privilege service for Gate network state.", self.iss)
        sdset = [line for line in self.iss.splitlines() if "sdset" in line]
        self.assertTrue(sdset, "the Setup install must mirror the MSI's service SDDL")
        self.assertIn(SERVICE_NAME, sdset[0])
        self.assertIn(";;;SY)", sdset[0])
        self.assertIn(";;;IU)", sdset[0])

    def test_the_uninstaller_stops_and_deletes_the_service(self) -> None:
        self.assertIn("[UninstallRun]", self.iss)
        uninstall = self.iss.split("[UninstallRun]", 1)[1]
        self.assertRegex(uninstall, rf"sc\.exe\S*\s*.*stop {SERVICE_NAME}")
        self.assertRegex(uninstall, rf"sc\.exe\S*\s*.*delete {SERVICE_NAME}")
        self.assertIn("RunOnceId:", uninstall)

    def test_the_msi_still_registers_the_same_service(self) -> None:
        wxs = WIX.read_text(encoding="utf-8")
        self.assertIn(f'Name="{SERVICE_NAME}"', wxs)
        self.assertIn(f'DisplayName="{DISPLAY_NAME}"', wxs)
        self.assertIn("--service", wxs)
        self.assertRegex(wxs, r'Start="demand"')
        self.assertRegex(wxs, r"<ServiceControl\b")


class TheInstallersAgree(unittest.TestCase):
    def test_both_installers_name_one_service(self) -> None:
        names = {
            match.group(1)
            for path in (INNO, WIX)
            for match in re.finditer(
                r"(?:sc\.exe\S*\s*.*|\bName=)\"?(Gate\w*Agent)\b",
                path.read_text(encoding="utf-8"),
            )
        }
        self.assertEqual(names, {SERVICE_NAME})


if __name__ == "__main__":
    unittest.main()
