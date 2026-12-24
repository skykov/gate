"""Check Gate's Android notification/tile branding without a local SDK."""

from __future__ import annotations

import re
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ANDROID = ROOT / "apps/gate_gui/android/app/src/main"
KOTLIN = ANDROID / "kotlin/xyz/gate/vpn"

APP_NAME = "GateRoute"
# Assembled from halves so this guard never becomes an offender of the very scan
# the rest of the suite runs.
LEGACY = "us" + "que"
LEGACY_ANY_CASE = re.compile(rf"(?i)\b{LEGACY}\b")
LEGACY_LITERAL = re.compile(rf'"[^"\n]*\b{LEGACY}\b[^"\n]*"')


class AndroidBrandTests(unittest.TestCase):
    maxDiff = 300

    def test_user_facing_messages_never_say_the_old_name(self):
        # Error strings from these files reach the UI, the notification shade or
        # the installer dialog. Identifiers, wire codes and preference file names
        # keep their spelling; only quoted product text has to be clean.
        for name in ["AndroidUpdateInstaller.kt", "AndroidEngineMethodHandler.kt", "MainActivity.kt"]:
            with self.subTest(file=name):
                source = (KOTLIN / name).read_text(encoding="utf-8")
                offenders = [
                    line.strip()
                    for line in source.splitlines()
                    if not line.strip().startswith("//") and LEGACY_ANY_CASE.search(line)
                ]
                self.assertEqual([], offenders)

    def test_notification_and_tiles_use_application_label(self):
        sources = {
            name: (KOTLIN / name).read_text(encoding="utf-8")
            for name in ["VpnNotificationController.kt", "GateTileService.kt", "MainActivity.kt"]
        }
        for name, source in sources.items():
            with self.subTest(file=name):
                self.assertIn("applicationInfo.loadLabel(", source)
                # A hardcoded display name would drift the next time branding moves.
                self.assertNotIn(f'"{APP_NAME}"', source)
                self.assertNotIn(f'"{APP_NAME},', source)
        self.assertIn('CHANNEL_ID = "gate_vpn"', sources["VpnNotificationController.kt"])
        self.assertIn("package xyz.gate.vpn", sources["MainActivity.kt"])

    def test_native_brand_text_names_gate_only(self):
        # Three places can carry a product name into the notification shade: the
        # per-locale resource files, the manifest labels that seed them before any
        # Kotlin runs, and quoted Kotlin text shown on a dialog or notification.
        offenders: list[str] = []
        for path in sorted((ANDROID / "res").glob("values*/strings.xml")):
            if LEGACY_ANY_CASE.search(path.read_text(encoding="utf-8")):
                offenders.append(f"res/{path.parent.name}/strings.xml")

        manifest = (ANDROID / "AndroidManifest.xml").read_text(encoding="utf-8")
        offenders.extend(
            f"AndroidManifest.xml: android:label={label!r}"
            for label in re.findall(r'android:label="([^"]*)"', manifest)
            if LEGACY_ANY_CASE.search(label)
        )

        for path in sorted(KOTLIN.glob("*.kt")):
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                code = line.split("//", 1)[0].strip()
                if not code or code.startswith(("*", "/*")):
                    continue
                if LEGACY_LITERAL.search(code):
                    offenders.append(f"{path.name}:{number}: {line.strip()}")
        self.assertEqual([], offenders)

    def test_every_locale_names_gate(self):
        paths = sorted((ANDROID / "res").glob("values*/strings.xml"))

        def strings(path: Path) -> dict[str, str]:
            return {
                item.attrib["name"]: "".join(item.itertext())
                for item in ET.parse(path).getroot().findall("string")
                if item.attrib.get("translatable") != "false"
            }

        baseline = strings(ANDROID / "res/values/strings.xml")
        for path in paths:
            with self.subTest(locale=path.parent.name):
                values = strings(path)
                self.assertEqual(set(baseline), set(values))
                self.assertNotIn(LEGACY, path.read_text(encoding="utf-8").lower())
                self.assertIn(APP_NAME, values["vpn_channel_name"])
                for key, value in values.items():
                    self.assertEqual(
                        re.findall(r"%\d+\$[sd]", baseline[key]),
                        re.findall(r"%\d+\$[sd]", value),
                        (path.parent.name, key),
                    )


if __name__ == "__main__":
    unittest.main()
