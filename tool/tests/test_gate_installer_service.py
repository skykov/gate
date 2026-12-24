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
DISPLAY_NAME = "GateRoute Agent"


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
        # The arguments moved into AgentServiceArguments so both branches carry
        # --service (with or without the pinned signer).
        self.assertIn("--service", self.iss)
        self.assertIn("start= demand", line)
        self.assertIn(DISPLAY_NAME, line)

    def test_the_setup_passes_the_same_display_name_description_and_sddl(self) -> None:
        self.assertIn(f"description {SERVICE_NAME}", self.iss)
        self.assertIn("Least-privilege service for GateRoute network state.", self.iss)
        sdset = [line for line in self.iss.splitlines() if "sdset" in line]
        self.assertTrue(sdset, "the Setup install must mirror the MSI's service SDDL")
        self.assertIn(SERVICE_NAME, sdset[0])
        # Not just "some SDDL with SYSTEM and INTERACTIVE in it": the exact string
        # the MSI installs. A wrong mask here is silent — the service starts for
        # administrators and every standard-user connect fails with access denied.
        msi_sddl = re.search(r'Sddl="([^"]+)"', WIX.read_text(encoding="utf-8"))
        self.assertIsNotNone(msi_sddl, "Gate.wxs no longer carries a PermissionEx Sddl")
        assert msi_sddl is not None
        self.assertIn(
            msi_sddl.group(1),
            sdset[0],
            "gate.iss sdset must match Gate.wxs PermissionEx Sddl byte for byte",
        )
        install = re.search(r"<ServiceInstall\b.*?>", WIX.read_text(encoding="utf-8"), re.S)
        self.assertIsNotNone(install, "Gate.wxs no longer declares a ServiceInstall")
        assert install is not None
        msi_description = re.search(r'Description="([^"]+)"', install.group(0))
        self.assertIsNotNone(msi_description)
        assert msi_description is not None
        self.assertIn(msi_description.group(1), self.iss)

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


class TheServiceUnderstandsTheSignedEngine(unittest.TestCase):
    """The Agent refuses to start without a pinned signer fingerprint.

    ``crates/gate-agent/src/windows/auth.rs`` rejects a missing
    ``--signer-sha256`` with "a pinned signer fingerprint is required", so the
    Inno Setup service arguments must carry the cloud build's fingerprint and
    the workflow must sign the payload that produces it.
    """

    def setUp(self) -> None:
        self.iss = INNO.read_text(encoding="utf-8")
        self.workflow = (ROOT / ".github/workflows/gate-build.yml").read_text(
            encoding="utf-8"
        )

    def test_the_service_arguments_take_the_pinned_signer(self) -> None:
        self.assertIn("#ifdef SignerSha256", self.iss)
        self.assertRegex(
            self.iss, r'#define AgentServiceArguments "--service --signer-sha256 " \+ SignerSha256'
        )
        create = next(
            line for line in self.iss.splitlines() if "sc.exe" in line and "create" in line
        )
        self.assertIn("{#AgentServiceArguments}", create)

    def test_the_workflow_passes_the_fingerprint_to_iscc(self) -> None:
        self.assertIn('/DSignerSha256=$env:WINDOWS_SIGNER_SHA256', self.workflow)
        self.assertIn("WINDOWS_SIGNER_SHA256: ${{ vars.WINDOWS_SIGNER_SHA256 }}", self.workflow)
        self.assertIn("WINDOWS_SIGNING_PFX_BASE64: ${{ secrets.WINDOWS_SIGNING_PFX_BASE64 }}", self.workflow)
        self.assertIn(
            "WINDOWS_SIGNING_PFX_PASSWORD: ${{ secrets.WINDOWS_SIGNING_PFX_PASSWORD }}",
            self.workflow,
        )

    def test_the_workflow_signs_the_payload_but_never_wintun(self) -> None:
        self.assertIn("verify_windows_authenticode.ps1", self.workflow)
        self.assertIn("-AllowPinnedUntrustedRoot", self.workflow)
        self.assertIn('$officialWintun = [IO.Path]::GetFullPath((Join-Path $directory "wintun.dll"))', self.workflow)
        self.assertIn("Signing failed for $($binary.FullName).", self.workflow)


if __name__ == "__main__":
    unittest.main()
