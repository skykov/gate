"""Guards the fill behind the home Connect dial.

The idle Connect button was painted with the light-theme primary green
(0xFF0B8042), the same deep green used for text links and focus rings, which
read as heavy in the middle of the home page. The dial now borrows the green
of a switched-on toggle track (0xFF83E2BA), so the button and the local proxy
SOCKS5 switch read as one family, with dark ink (0xFF06331A) on top. Text and
focus accents keep the deeper primary. `test/connect_dial_color_test.dart`
pins the contrast and the painted widget colour.
"""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
THEME = ROOT / "apps/gate_gui/lib/core/gate_theme.dart"
RING = ROOT / "apps/gate_gui/lib/widgets/connection_ring.dart"
TEST = ROOT / "apps/gate_gui/test/connect_dial_color_test.dart"
WORKFLOW = ROOT / ".github/workflows/gate-build.yml"


class ConnectDialColorTest(unittest.TestCase):
    def setUp(self) -> None:
        self.theme = THEME.read_text(encoding="utf-8")
        self.ring = RING.read_text(encoding="utf-8")
        self.test = TEST.read_text(encoding="utf-8")
        self.workflow = WORKFLOW.read_text(encoding="utf-8")

    def test_the_dial_fill_is_a_brighter_green_with_dark_ink(self) -> None:
        self.assertIn("static const Color toggleOn = Color(0xFF83E2BA);", self.theme)
        self.assertIn("static const Color onAction = Color(0xFF06331A);", self.theme)
        self.assertEqual(self.theme.count("actionFill: GateColors.toggleOn,"), 2)
        self.assertIn("actionOn: GateColors.onAction,", self.theme)
        self.assertNotIn("actionFill: GateColors.action,", self.theme)
        self.assertNotIn("actionFill: GateColors.emberLight,", self.theme)

    def test_the_deeper_primary_stays_on_text_and_focus(self) -> None:
        self.assertIn("primary: GateColors.ember,", self.theme)
        self.assertIn("static const Color ember = Color(0xFF0B8042);", self.theme)

    def test_the_power_button_paints_the_action_tokens(self) -> None:
        self.assertIn("? theme.colorScheme.surfaceContainerHigh\n        : tokens.actionFill;", self.ring)
        self.assertIn("? theme.colorScheme.onSurface\n        : tokens.actionOn;", self.ring)

    def test_the_widget_test_pins_the_contrast_and_painted_colours(self) -> None:
        for needle in (
            "tokens.actionFill, GateColors.toggleOn",
            "theme.switchTheme.trackColor?.resolve({",
            "expect(track, tokens.actionFill);",
            "theme.switchTheme.thumbColor?.resolve({",
            "expect(thumb, tokens.actionOn);",
            "_contrast(thumb!, track!), greaterThan(3)",
            "greaterThan(scheme.primary.computeLuminance())",
            "greaterThan(4.5)",
            "_powerButtonMaterial(tester).color, tokens.actionFill",
            "_powerButtonMaterial(tester).color,",
        ):
            self.assertIn(needle, self.test)
        self.assertIn("test/connect_dial_color_test.dart", self.workflow)

    def test_the_switched_on_thumb_uses_the_dark_ink(self) -> None:
        self.assertIn(
            "? GateColors.onAction\n              : null,",
            self.theme,
        )
        self.assertNotIn("? Colors.white\n              : null,", self.theme)


if __name__ == "__main__":
    unittest.main()
