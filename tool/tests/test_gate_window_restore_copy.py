"""The maximized titlebar button restores the window, not the window size.

The English label has always been ``Restore window``, but twenty translations
said "restore window size", which describes a resize rather than un-maximizing
the window. This guard pins the reviewed wording for every locale.
"""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
L10N = ROOT / "apps/gate_gui/lib/core/l10n"

EXPECTED = {
    "ar": "استعادة النافذة",
    "de": "Fenster wiederherstellen",
    "en": "Restore window",
    "es": "Restaurar ventana",
    "fa": "بازگرداندن پنجره",
    "fr": "Restaurer la fenêtre",
    "id": "Pulihkan jendela",
    "it": "Ripristina finestra",
    "ja": "ウィンドウを元に戻す",
    "ko": "창 복원",
    "nl": "Venster herstellen",
    "pl": "Przywróć okno",
    "pt": "Restaurar janela",
    "ru": "Восстановить окно",
    "th": "คืนค่าหน้าต่าง",
    "tr": "Pencereyi geri yükle",
    "uk": "Відновити вікно",
    "vi": "Khôi phục cửa sổ",
    "zh_cn": "还原窗口",
    "zh_hk": "還原視窗",
    "zh_tw": "還原視窗",
}

ENTRY = re.compile(r"'window_restore':\s*'([^']*)',")


class WindowRestoreCopyTest(unittest.TestCase):
    def test_every_locale_names_the_window_restore(self) -> None:
        found = {}
        for path in sorted(L10N.glob("*.dart")):
            match = ENTRY.search(path.read_text(encoding="utf-8"))
            if match is not None:
                found[path.stem] = match.group(1)
        self.assertEqual(sorted(found), sorted(EXPECTED))
        self.assertEqual(found, EXPECTED)

    def test_no_locale_restores_the_window_size(self) -> None:
        offenders = []
        for path in sorted(L10N.glob("*.dart")):
            match = ENTRY.search(path.read_text(encoding="utf-8"))
            if match and ("大小" in match.group(1) or "ขนาด" in match.group(1)):
                offenders.append(path.name)
        self.assertEqual(offenders, [])

    def test_the_titlebar_asks_for_window_restore(self) -> None:
        titlebar = (ROOT / "apps/gate_gui/lib/widgets/window_titlebar.dart").read_text(
            encoding="utf-8"
        )
        self.assertIn("'window_restore'", titlebar)


if __name__ == "__main__":
    unittest.main()
