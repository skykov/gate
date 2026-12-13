"""Check Gate's Android notification/tile branding without a local SDK."""
from pathlib import Path
import re
import unittest
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[2]
ANDROID = ROOT / "apps/usque_gui/android/app/src/main"
KOTLIN = ANDROID / "kotlin/xyz/gate/vpn"


class AndroidBrandTests(unittest.TestCase):
    maxDiff = 300

    def test_user_facing_messages_never_say_usque(self):
        # Error strings from these files reach the UI, the notification shade or
        # the installer dialog. Identifiers, wire codes and preference file names
        # stay as they are; only quoted product text has to say Gate.
        quoted = re.compile(r'"[^"\n]*\bUsque\b[^"\n]*"')
        for name in ["AndroidUpdateInstaller.kt", "AndroidEngineMethodHandler.kt", "MainActivity.kt"]:
            with self.subTest(file=name):
                source = (KOTLIN / name).read_text(encoding="utf-8")
                offenders = [
                    line.strip()
                    for line in source.splitlines()
                    if not line.strip().startswith("//") and quoted.search(line)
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
                self.assertNotIn('"Usque"', source)
                self.assertNotIn('"Usque,', source)
        self.assertIn('CHANNEL_ID = "gate_vpn"', sources["VpnNotificationController.kt"])
        self.assertIn("package xyz.gate.vpn", sources["MainActivity.kt"])

    def test_native_brand_text_says_gate_not_usque(self):
        # Three places can leak the old brand to a user: the per-locale resource
        # files behind the notification shade and tile subtitles, the manifest
        # labels that seed both before any Kotlin runs, and quoted Kotlin text
        # that lands on a dialog or notification. Identifiers keep the upstream
        # spelling on purpose, so the Kotlin scan is case-sensitive and the
        # resource scan is not.
        offenders = []
        for path in sorted((ANDROID / "res").glob("values*/strings.xml")):
            if re.search(r"(?i)\busque\b", path.read_text(encoding="utf-8")):
                offenders.append(f"res/{path.parent.name}/strings.xml")

        manifest = (ANDROID / "AndroidManifest.xml").read_text(encoding="utf-8")
        offenders.extend(
            f"AndroidManifest.xml: android:label={label!r}"
            for label in re.findall(r'android:label="([^"]*)"', manifest)
            if re.search(r"(?i)\busque\b", label)
        )

        literal = re.compile(r'"[^"\n]*\bUsque\b[^"\n]*"')
        for path in sorted(KOTLIN.glob("*.kt")):
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                code = line.split("//", 1)[0].strip()
                if not code or code.startswith(("*", "/*")):
                    continue
                if literal.search(code):
                    offenders.append(f"{path.name}:{number}: {line.strip()}")
        self.assertEqual([], offenders)

    def test_display_names_are_read_from_the_package_label(self):
        # A literal would drift again the next time the brand moves; the label
        # the platform shows must come from ApplicationInfo. Failures name the
        # file and the rule instead of dumping the whole source.
        notification = (KOTLIN / "VpnNotificationController.kt").read_text(encoding="utf-8")
        tile = (KOTLIN / "GateTileService.kt").read_text(encoding="utf-8")
        offenders = []
        if re.search(r'setContentTitle\(\s*"', notification):
            offenders.append("VpnNotificationController.kt: setContentTitle passes a literal")
        if not re.search(r"setContentTitle\(\s*context\.applicationInfo\.loadLabel\(", notification):
            offenders.append("VpnNotificationController.kt: title is not the package label")
        if re.search(r'\blabel\s*=\s*"', tile):
            offenders.append("GateTileService.kt: tile label is a literal")
        self.assertEqual([], offenders)

    def test_all_translated_status_strings_keep_keys_and_format_arguments(self):
        paths = sorted((ANDROID / "res").glob("values*/strings.xml"))
        self.assertEqual(21, len(paths))
        def strings(path):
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
                self.assertNotIn("Usque", path.read_text(encoding="utf-8"))
                self.assertIn("Gate", values["vpn_channel_name"])
                for key, value in values.items():
                    self.assertEqual(
                        re.findall(r"%\d+\$[sd]", baseline[key]),
                        re.findall(r"%\d+\$[sd]", value),
                        (path.parent.name, key),
                    )


if __name__ == "__main__":
    unittest.main()
