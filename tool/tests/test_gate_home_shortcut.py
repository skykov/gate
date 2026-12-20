"""Ctrl+Enter on Home drives the dial, and navigation tooltips name the shortcut."""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
HERO = ROOT / "apps" / "gate_gui" / "lib" / "widgets" / "home" / "home_hero.dart"
SHELL = ROOT / "apps" / "gate_gui" / "lib" / "screens" / "shell_screen.dart"
TEST = ROOT / "apps" / "gate_gui" / "test" / "home_connect_shortcut_test.dart"
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"


class HomeConnectShortcut(unittest.TestCase):
    def test_the_dial_shortcut_shares_the_dial_handler(self) -> None:
        source = HERO.read_text(encoding="utf-8")
        self.assertIn("import '../desktop_shortcuts.dart';", source)
        self.assertIn(
            "activator: primaryDesktopShortcut(LogicalKeyboardKey.enter),",
            source,
        )
        self.assertIn("onInvoke: _activate(context, view),", source)
        self.assertIn("VoidCallback? _activate(BuildContext context, _HeroView view)", source)
        self.assertEqual(source.count("onPressed: _activate(context, view),"), 1)
        self.assertNotIn("? controller.disconnect\n            : primaryRetry", source)
        handler = source.index("VoidCallback? _activate(")
        for step in (
            "if (!view.canAct) return null;",
            "if (pendingStart || retryCleanup) return controller.disconnect;",
            "if (primaryRetry) return controller.retry;",
            "return () => _connectOrRepairIdentity(context);",
        ):
            self.assertGreater(source.index(step), handler, step)

    def test_navigation_tooltips_name_the_working_shortcut(self) -> None:
        source = SHELL.read_text(encoding="utf-8")
        self.assertIn("final shortcutPrefix = desktopShortcutModifier;", source)
        self.assertIn("'${fullLabels[index]} · $shortcutPrefix${index + 1}',", source)
        self.assertIn("message: tips[index],", source)
        self.assertEqual(source.count("message: tips[index],"), 3)
        self.assertNotIn("message: fullLabels[index],", source)
        rail = source.index("LogicalKeyboardKey.digit")
        self.assertGreater(rail, 0)
        helper = (ROOT / "apps" / "gate_gui" / "lib" / "widgets" / "desktop_shortcuts.dart").read_text(encoding="utf-8")
        self.assertIn("String? get desktopShortcutModifier {", helper)
        self.assertIn("defaultTargetPlatform == TargetPlatform.macOS ? '⌘' : 'Ctrl+'", helper)

    def test_the_dial_tooltip_names_the_same_toggle(self) -> None:
        source = (ROOT / "apps" / "gate_gui" / "lib" / "widgets" / "connection_ring.dart").read_text(encoding="utf-8")
        self.assertIn("import 'desktop_shortcuts.dart';", source)
        self.assertIn("final String? modifier = desktopShortcutModifier;", source)
        self.assertIn("if (modifier == null || widget.label.isEmpty) return dial;", source)
        self.assertIn("message: '${widget.label} · ${modifier}Enter',", source)

    def test_the_widget_test_covers_desktop_and_touch(self) -> None:
        source = TEST.read_text(encoding="utf-8")
        self.assertIn("Ctrl+Enter on Home drives the same connect and disconnect as the dial", source)
        self.assertIn("the navigation tooltips show the shortcut the rail listens for", source)
        self.assertIn("Android and TV keep plain navigation tooltips", source)
        self.assertIn("'Home · Ctrl+1',", source)
        self.assertIn("LogicalKeyboardKey.controlLeft", source)
        self.assertIn("'Connect · Ctrl+Enter'", source)

    def test_the_save_bar_tooltip_names_the_apply_shortcut(self) -> None:
        source = (ROOT / "apps" / "gate_gui" / "lib" / "widgets" / "save_changes_bar.dart").read_text(encoding="utf-8")
        self.assertIn("final saveText = saving", source)
        self.assertIn("final String? modifier = desktopShortcutModifier;", source)
        self.assertIn("final saveControl = modifier == null || saving", source)
        self.assertIn("message: '$saveText · ${modifier}S',", source)
        self.assertIn("? saveControl", source)
        self.assertIn("?secondaryAction,\n                              saveControl,", source)
        widget = TEST.read_text(encoding="utf-8")
        self.assertIn("the save bar tooltip names the apply shortcut on desktop", widget)
        self.assertIn("expect(find.byTooltip('$label · Ctrl+S'), findsOneWidget);", widget)
        self.assertIn("Android keeps a plain save button", widget)
        self.assertIn("package:gate/widgets/save_changes_bar.dart", widget)

    def test_ci_runs_the_test_and_the_guard(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn("test/home_connect_shortcut_test.dart", workflow)
        self.assertIn("python3 -m unittest tool.tests.test_gate_home_shortcut", workflow)


if __name__ == "__main__":
    unittest.main()
