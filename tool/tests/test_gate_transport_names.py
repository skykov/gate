"""Names that cross a process boundary cannot be type-checked.

The desktop app finds its engine through a Named Pipe, the Android app finds its
host through a MethodChannel, and each side spells the name as its own string
literal. Dart and Kotlin/Rust never see each other, so a rename that touches one
side compiles, tests green, and only fails on a user's machine.
"""

from __future__ import annotations

import pathlib
import re
import unittest

from tool.tests.legacy import LEGACY_LOWER

ROOT = pathlib.Path(__file__).resolve().parents[2]
RUST_IPC = ROOT / "crates/gate-engine/src/windows_ipc.rs"
DART_TRANSPORT = ROOT / "apps/gate_gui/lib/services/desktop_engine_transport.dart"
KOTLIN_ROOT = ROOT / "apps/gate_gui/android/app/src/main/kotlin/xyz/gate/vpn"


def _read(path: pathlib.Path) -> str:
    return path.read_text(encoding="utf-8")


class PipeNamespaceTest(unittest.TestCase):
    def test_the_engine_and_the_app_share_one_pipe_namespace(self) -> None:
        engine = re.search(r'PIPE_PREFIX:\s*&str\s*=\s*r"([^"]+)"', _read(RUST_IPC))
        app = re.search(r'_pipePrefix\s*=\s*\n?\s*r\'([^\']+)\'', _read(DART_TRANSPORT))
        if engine is None or app is None:
            self.fail("one side stopped declaring its pipe prefix")
        self.assertTrue(
            app.group(1).startswith(engine.group(1)),
            f"{app.group(1)!r} is not inside the engine's {engine.group(1)!r}",
        )

    def test_the_pipe_namespace_names_the_new_application(self) -> None:
        engine = re.search(r'PIPE_PREFIX:\s*&str\s*=\s*r"([^"]+)"', _read(RUST_IPC))
        assert engine is not None
        self.assertIn("xyz.gate.vpn", engine.group(1))
        self.assertNotIn(LEGACY_LOWER, engine.group(1).lower())


class AndroidChannelTest(unittest.TestCase):
    def test_dart_channels_match_the_kotlin_registrations(self) -> None:
        kotlin = set()
        for path in KOTLIN_ROOT.glob("*.kt"):
            kotlin |= set(
                re.findall(r'"(xyz\.gate\.vpn/[a-z_]+)"', _read(path))
            )
        self.assertTrue(kotlin, "the Android host no longer declares a channel name")
        dart = set()
        for path in (ROOT / "apps/gate_gui/lib").rglob("*.dart"):
            dart |= set(
                re.findall(
                    r"""(?:Method|Event)Channel\(\s*['"]([^'"]+)['"]""",
                    path.read_text(encoding="utf-8", errors="ignore"),
                )
            )
        desktop_only = {"xyz.gate.vpn/window_frame"}
        self.assertEqual(
            sorted(dart - desktop_only - kotlin),
            [],
            "Dart talks on channels the Android host does not register",
        )
        self.assertEqual(
            sorted(kotlin - dart),
            [],
            "the Android host registers channels Dart never opens",
        )


if __name__ == "__main__":
    unittest.main()
