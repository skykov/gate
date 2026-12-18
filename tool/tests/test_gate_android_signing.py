"""Guard the Android release signing identity.

Every APK must be signed with the same key; a throwaway key forces users to
uninstall the app and lose their profiles. The workflow therefore refuses to
build without the repository keystore, and the release verifier pins the
certificate fingerprint.
"""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"
GRADLE = ROOT / "apps" / "gate_gui" / "android" / "app" / "build.gradle.kts"
VERIFIER = ROOT / "tool" / "gate_verify_release.py"


def prepare_step(workflow: str) -> str:
    match = re.search(
        r"- name: Prepare the signing identity\n(?P<body>.*?)(?:\n      - name: )",
        workflow,
        re.DOTALL,
    )
    assert match is not None, "the workflow no longer prepares a signing identity"
    return match.group("body")


class AndroidReleaseSigning(unittest.TestCase):
    def test_the_workflow_never_invents_a_throwaway_key(self):
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertNotIn("keytool -genkeypair", workflow)
        self.assertNotIn("gate-build-only", workflow)

    def test_the_workflow_refuses_to_build_without_the_keystore(self):
        step = prepare_step(WORKFLOW.read_text(encoding="utf-8"))
        self.assertIn("secrets.GATE_KEYSTORE_BASE64", step)
        self.assertIn("secrets.GATE_KEYSTORE_PASSWORD", step)
        self.assertIn("secrets.GATE_KEY_ALIAS", step)
        self.assertIn('base64 -d > "$RUNNER_TEMP/gate-build.jks"', step)
        self.assertIn("force every user to uninstall", step)
        self.assertIn("refusing to build", step)
        self.assertIn("exit 1", step)

    def test_the_apk_build_signs_with_the_prepared_keystore(self):
        workflow = WORKFLOW.read_text(encoding="utf-8")
        block = workflow.split("- name: Build the release APK", 1)[1].split("- name: ", 1)[0]
        for secret in (
            "secrets.GATE_KEYSTORE_PASSWORD",
            "secrets.GATE_KEY_ALIAS",
        ):
            self.assertIn(secret, block)
            self.assertNotIn(secret + " ||", block)
        self.assertIn("${{ runner.temp }}/gate-build.jks", block)
        gradle = GRADLE.read_text(encoding="utf-8")
        for variable in (
            "GATE_ANDROID_KEYSTORE",
            "GATE_ANDROID_STORE_PASSWORD",
            "GATE_ANDROID_KEY_ALIAS",
            "GATE_ANDROID_KEY_PASSWORD",
        ):
            self.assertIn(f'System.getenv("{variable}")', gradle)
        self.assertIn('signingConfig = signingConfigs.getByName("release")', gradle)

    def test_the_release_verifier_pins_the_release_certificate(self):
        verifier = VERIFIER.read_text(encoding="utf-8")
        match = re.search(r'ANDROID_SIGNING_CERT_SHA256 = "([0-9a-f]{64})"', verifier)
        self.assertIsNotNone(match, "the verifier lost its pinned certificate")
        self.assertIn("certificate_sha256 == ANDROID_SIGNING_CERT_SHA256", verifier)


if __name__ == "__main__":
    unittest.main()
