"""The home chain shortcut says why it opens the chain page."""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
L10N = ROOT / "apps" / "gate_gui" / "lib" / "core" / "l10n"
CONTROLS = ROOT / "apps" / "gate_gui" / "lib" / "widgets" / "home_desktop_controls.dart"
TEST = ROOT / "apps" / "gate_gui" / "test" / "home_desktop_controls_test.dart"
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"

KEYS = ("home_chain_needs_exit", "home_chain_source_unavailable")
LOCALES = (
    "ar", "de", "en", "es", "fa", "fr", "id", "it", "ja", "ko", "nl",
    "pl", "pt", "ru", "th", "tr", "uk", "vi", "zh_cn", "zh_hk", "zh_tw",
)


class ChainHintCopy(unittest.TestCase):
    def test_every_locale_explains_why_the_chain_page_opens(self) -> None:
        for locale in LOCALES:
            source = (L10N / f"{locale}.dart").read_text(encoding="utf-8")
            for key in KEYS:
                self.assertIn(f"'{key}':", source, f"{locale}/{key}")
            for key in KEYS:
                start = source.index(f"'{key}':")
                line = source[start : source.index("\n", start)]
                self.assertNotIn("''", line, f"{locale}/{key} is empty")

    def test_the_home_shortcut_explains_before_opening(self) -> None:
        source = CONTROLS.read_text(encoding="utf-8")
        self.assertIn("selected ? 'home_chain_source_unavailable' : 'home_chain_needs_exit'", source)
        hint = source.index("home_chain_needs_exit")
        open_call = source.index("widget.onOpenChainProxy();", hint)
        self.assertLess(hint, open_call)
        self.assertLess(open_call - hint, 400)
        self.assertIn("_saveFailure = app.strings.get(", source)
        self.assertIn("home-controls-error", source)

    def test_the_widget_test_pins_both_messages(self) -> None:
        source = TEST.read_text(encoding="utf-8")
        self.assertIn("turning the chain on without an exit explains why the chain page opens", source)
        for key in KEYS:
            self.assertIn(key, source)

    def test_ci_runs_the_guard(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn("python3 -m unittest tool.tests.test_gate_chain_hint_copy", workflow)


if __name__ == "__main__":
    unittest.main()
