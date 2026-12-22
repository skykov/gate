"""Every README states which destinations Gate contacts and when."""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"

# heading inserted above the limits heading, then the limits heading itself
HEADINGS: dict[str, tuple[str, str]] = {
    "README.md": ("### Network destinations", "### Limits"),
    "README.zh-CN.md": ("### 联网去向", "### 限制"),
    "README.zh-Hant.md": ("### 連網去向", "### 限制"),
    "README.ja.md": ("### 通信先", "### 制限"),
    "README.ko.md": ("### 통신 대상", "### 제한 사항"),
    "README.ru.md": ("### Сетевые назначения", "### Ограничения"),
    "README.fa.md": (
        "### \u0645\u0642\u0635\u062f\u0647\u0627\u06cc \u0634\u0628\u06a9\u0647",
        "### \u0645\u062d\u062f\u0648\u062f\u06cc\u062a\u200c\u0647\u0627",
    ),
    "README.tr.md": ("### Ağ hedefleri", "### Sınırlar"),
}

DESTINATIONS = (
    "dl.903333.xyz",
    "ip.sb",
    "vpngate.net",
    "raw.githubusercontent.com",
    "cdn.jsdelivr.net",
    "UDP/53",
)
STORAGE = ("Keystore", "DPAPI", "config.json")


class PrivacyDisclosureTest(unittest.TestCase):
    def test_every_readme_names_each_network_destination(self) -> None:
        for name in HEADINGS:
            text = (ROOT / name).read_text(encoding="utf-8")
            for needle in DESTINATIONS:
                self.assertIn(needle, text, f"{name} missing {needle}")
            for needle in STORAGE:
                self.assertIn(needle, text, f"{name} missing {needle}")

    def test_the_disclosure_sits_before_the_limits_heading(self) -> None:
        for name, (disclosure, limits) in HEADINGS.items():
            text = (ROOT / name).read_text(encoding="utf-8")
            self.assertEqual(text.count(disclosure), 1, name)
            self.assertEqual(text.count(limits), 1, name)
            self.assertLess(text.index(disclosure), text.index(limits), name)
            # The table lives inside the disclosure, just before the limits.
            self.assertLess(text.index("ip.sb", text.index(disclosure)), text.index(limits), name)

    def test_the_english_readme_explains_what_is_and_is_not_sent(self) -> None:
        text = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("installation ID, advertising ID or account name", text)
        self.assertIn("`Gate/<version>` User-Agent", text)
        self.assertIn("an Android\nbackup exported without a password is not encrypted at all.", text)

    def test_ci_runs_the_guard(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn(
            "python3 -m unittest tool.tests.test_gate_privacy_disclosures",
            workflow,
        )


if __name__ == "__main__":
    unittest.main()
