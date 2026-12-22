"""The export panel hands the bundle path over in one tap.

Support workflows ask people to paste where the diagnostic bundle landed.
The path was already selectable text next to the export button, but a
desktop user copying it had to drag-select a mono-spaced line first; the
review asked for a copy affordance and a confirmation.
"""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
PANEL = ROOT / "apps/gate_gui/lib/widgets/diagnostics/diagnostic_export_panel.dart"
UX = ROOT / "apps/gate_gui/lib/core/l10n/ux_refinements.dart"
WIDGET_TEST = ROOT / "apps/gate_gui/test/diagnostics_copy_path_test.dart"
WORKFLOW = ROOT / ".github/workflows/gate-build.yml"

LOCALES = [
    "en", "zh_CN", "zh_TW", "zh_HK", "ja", "ko", "es", "pt", "fr", "de",
    "nl", "it", "ru", "uk", "pl", "fa", "ar", "id", "vi", "tr", "th",
]

COPY_PATH = {
    "en": "Copy path",
    "zh_CN": "复制路径",
    "zh_TW": "複製路徑",
    "zh_HK": "複製路徑",
    "ja": "パスをコピー",
    "ko": "경로 복사",
    "es": "Copiar ruta",
    "pt": "Copiar caminho",
    "fr": "Copier le chemin",
    "de": "Pfad kopieren",
    "nl": "Pad kopiëren",
    "it": "Copia percorso",
    "ru": "Скопировать путь",
    "uk": "Скопіювати шлях",
    "pl": "Kopiuj ścieżkę",
    "fa": "کپی مسیر",
    "ar": "نسخ المسار",
    "id": "Salin jalur",
    "vi": "Sao chép đường dẫn",
    "tr": "Yolu kopyala",
    "th": "คัดลอกพาธ",
}
PATH_COPIED = {
    "en": "Path copied",
    "zh_CN": "路径已复制",
    "zh_TW": "路徑已複製",
    "zh_HK": "路徑已複製",
    "ja": "パスをコピーしました",
    "ko": "경로를 복사했습니다",
    "es": "Ruta copiada",
    "pt": "Caminho copiado",
    "fr": "Chemin copié",
    "de": "Pfad kopiert",
    "nl": "Pad gekopieerd",
    "it": "Percorso copiato",
    "ru": "Путь скопирован",
    "uk": "Шлях скопійовано",
    "pl": "Skopiowano ścieżkę",
    "fa": "مسیر کپی شد",
    "ar": "تم نسخ المسار",
    "id": "Jalur disalin",
    "vi": "Đã sao chép đường dẫn",
    "tr": "Yol kopyalandı",
    "th": "คัดลอกพาธแล้ว",
}


def _locale_blocks() -> dict[str, str]:
    text = UX.read_text(encoding="utf-8")
    blocks: dict[str, str] = {}
    for match in re.finditer(
        r"^  '([A-Za-z_]+)': \{\n(.*?)^  \},$", text, re.MULTILINE | re.DOTALL
    ):
        blocks[match.group(1)] = match.group(2)
    return blocks


class DiagnosticCopyPathTest(unittest.TestCase):
    def setUp(self) -> None:
        self.panel = PANEL.read_text(encoding="utf-8")

    def test_the_panel_offers_a_copy_button_next_to_the_path(self) -> None:
        self.assertIn("import 'package:flutter/services.dart';", self.panel)
        self.assertIn("Clipboard.setData(ClipboardData(text: path))", self.panel)
        self.assertIn("ValueKey('diagnostics-copy-path')", self.panel)
        self.assertIn("strings.get('copy_path')", self.panel)
        self.assertIn("strings.get('path_copied')", self.panel)
        self.assertIn("if (!context.mounted) return;", self.panel)
        self.assertIn("Tooltip(", self.panel)
        self.assertIn("icon: const Icon(LucideIcons.copy, size: 18)", self.panel)

    def test_every_locale_names_the_copy_action_and_its_confirmation(self) -> None:
        blocks = _locale_blocks()
        self.assertEqual(sorted(blocks), sorted(LOCALES))
        for locale in LOCALES:
            body = blocks[locale]
            self.assertIn(f"'copy_path': '{COPY_PATH[locale]}',", body, locale)
            self.assertIn(f"'path_copied': '{PATH_COPIED[locale]}',", body, locale)
            self.assertIn("'nq_attention_hint':", body, locale)

    def test_the_workflow_runs_this_guard(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn(
            "python3 -m unittest tool.tests.test_gate_diagnostic_copy_path",
            workflow,
        )
        self.assertIn("test/diagnostics_copy_path_test.dart", workflow)

    def test_the_widget_test_taps_the_button_and_reads_the_clipboard(self) -> None:
        widget_test = WIDGET_TEST.read_text(encoding="utf-8")
        self.assertIn("ValueKey('diagnostics-copy-path')", widget_test)
        self.assertIn("Clipboard.setData", widget_test)
        self.assertIn("app.diagnostics.lastExportPath = path;", widget_test)
        self.assertIn("strings.get('path_copied')", widget_test)


if __name__ == "__main__":
    unittest.main()
