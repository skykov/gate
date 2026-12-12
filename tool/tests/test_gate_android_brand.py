"""Check Gate's Android notification/tile branding without a local SDK."""
from pathlib import Path
import re
import unittest
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[2]
ANDROID = ROOT / "apps/usque_gui/android/app/src/main"
KOTLIN = ANDROID / "kotlin/io/github/georgexie2333/usque"


class AndroidBrandTests(unittest.TestCase):
    maxDiff = 300

    def test_notification_and_tiles_use_application_label(self):
        sources = {
            name: (KOTLIN / name).read_text(encoding="utf-8")
            for name in ["VpnNotificationController.kt", "UsqueTileService.kt", "MainActivity.kt"]
        }
        for name, source in sources.items():
            with self.subTest(file=name):
                self.assertIn("applicationInfo.loadLabel(", source)
                self.assertNotIn('"Usque"', source)
                self.assertNotIn('"Usque,', source)
        self.assertIn('CHANNEL_ID = "usque_vpn"', sources["VpnNotificationController.kt"])
        self.assertIn("package io.github.georgexie2333.usque", sources["MainActivity.kt"])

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
