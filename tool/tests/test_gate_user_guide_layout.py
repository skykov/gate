"""Guards the reading layout of the in-app user guide.

The manual was drawn with the same `ContentGroup`/`ContentList` widgets as the
settings lists, so every paragraph, list and note was separated by a hairline
divider and the headings were 13 px list captions. It now reads as a document:
an 880 px column, display-face headings, measured definition columns that stack
on a phone, numbered step badges and toned note boxes. `test/user_guide_test.dart`
pins the same behaviour at desktop and phone widths.
"""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SCREEN = ROOT / "apps/gate_gui/lib/screens/user_guide_screen.dart"
TEST = ROOT / "apps/gate_gui/test/user_guide_test.dart"


class UserGuideLayoutTest(unittest.TestCase):
    def setUp(self) -> None:
        self.screen = SCREEN.read_text(encoding="utf-8")
        self.test = TEST.read_text(encoding="utf-8")

    def test_sections_use_heading_type_not_list_rows(self) -> None:
        self.assertIn("const double _guideWidth = 880;", self.screen)
        self.assertIn("contentWidth: _guideWidth,", self.screen)
        self.assertIn("style: theme.textTheme.headlineSmall", self.screen)
        self.assertNotIn("ContentGroup(", self.screen)
        self.assertNotIn("ContentList(", self.screen)
        self.assertNotIn("ContentSection(", self.screen)

    def test_reading_text_uses_the_body_face_with_open_leading(self) -> None:
        self.assertIn(
            "theme.textTheme.bodyLarge?.copyWith(height: 1.7)", self.screen
        )

    def test_definition_rows_measure_their_label_column_and_stack_when_narrow(
        self,
    ) -> None:
        self.assertIn("static const double _stackBelow = 560;", self.screen)
        self.assertIn(".clamp(120.0, 184.0)", self.screen)
        self.assertIn("LayoutBuilder(", self.screen)

    def test_notes_and_steps_carry_a_tone(self) -> None:
        self.assertIn("tokens.caution", self.screen)
        self.assertIn("LucideIcons.info", self.screen)
        self.assertIn("LucideIcons.triangleAlert", self.screen)
        self.assertIn("shape: BoxShape.circle", self.screen)

    def test_the_settings_entry_is_localised(self) -> None:
        screen = (ROOT / "apps/gate_gui/lib/screens/settings_screen.dart").read_text(
            encoding="utf-8"
        )
        catalog = (
            ROOT / "apps/gate_gui/lib/core/l10n/en.dart"
        ).read_text(encoding="utf-8")
        self.assertIn("title: strings.get('guide_title')", screen)
        self.assertIn("subtitle: strings.get('guide_subtitle')", screen)
        self.assertIn("'guide_title': 'User guide'", catalog)
        self.assertIn("'guide_subtitle'", catalog)

    def test_the_widget_tests_pin_the_reading_layout(self) -> None:
        for needle in (
            "the manual reads as titled sections, not settings rows",
            "find.byType(Divider), findsNothing",
            "definition rows share one label column on a wide screen",
            "definition rows stack on a phone without overflowing",
            "notes carry an icon that matches their tone",
        ):
            self.assertIn(needle, self.test)

    def test_navigation_names_match_the_current_shell(self) -> None:
        nav = (
            ROOT / "apps/gate_gui/lib/core/l10n/zh_cn.dart"
        ).read_text(encoding="utf-8")
        self.assertIn("'nav_proxy': '本机代理',", nav)
        self.assertIn("'nav_profiles': '配置',", nav)
        self.assertNotIn("「代理 → 链式代理」", self.screen)
        self.assertNotIn("「代理」页", self.screen)
        self.assertIn("「本机代理 → 链式代理」", self.screen)
        self.assertIn("「本机代理」页", self.screen)
        self.assertNotIn("两个标签页，管的是", self.screen)
        self.assertIn("页头「管理账号」进入账号页", self.screen)
        self.assertNotIn("不走 GitHub", self.screen)
        self.assertIn("gate-dist", self.screen)


if __name__ == "__main__":
    unittest.main()
