"""The window placement key has one owner and one spelling.

The GUI writes its remembered window size under this key and the uninstaller
deletes the whole company branch. If the two spell it differently the size
survives an uninstall, and nothing fails loudly — the registry just keeps a
stale preference forever.
"""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
HEADER = ROOT / "apps/usque_gui/windows/runner/window_placement.h"
UNINSTALL = ROOT / "crates/usque-uninstall/src/windows.rs"


def _header_key() -> str:
    source = HEADER.read_text(encoding="utf-8")
    match = re.search(r'kSettingsKey\[\]\s*=\s*\n?\s*L"([^"]+)"', source)
    if match is None:
        raise AssertionError("window_placement.h no longer defines kSettingsKey")
    return match.group(1).replace("\\\\", "\\")


def _uninstall_key() -> str:
    source = UNINSTALL.read_text(encoding="utf-8")
    match = re.search(r'WINDOW_PLACEMENT_KEY:\s*&str\s*=\s*r"([^"]+)"', source)
    if match is None:
        raise AssertionError("the uninstaller no longer names a window key")
    return match.group(1).replace("\\\\", "\\")


class WindowPlacementKeyTest(unittest.TestCase):
    def test_the_gui_and_the_uninstaller_name_the_same_key(self) -> None:
        self.assertEqual(
            _header_key(),
            _uninstall_key(),
            "the GUI and the uninstaller disagree about where the window size lives",
        )

    def test_the_company_segment_is_the_one_the_app_uses(self) -> None:
        company, product = _header_key().split("\\")[1:]
        self.assertEqual(product, "Gate")
        self.assertEqual(
            company,
            "xyz.gate",
            "the company segment must match %APPDATA%\\xyz.gate",
        )


if __name__ == "__main__":
    unittest.main()
