"""The Android engine exports must be named after the class that declares them.

Static JNI binding looks a symbol up by the declaring class's binary name:
a method on `xyz.gate.vpn.NativeEngine` resolves to
`Java_xyz_gate_vpn_NativeEngine_<method>`. Renaming the Kotlin package without
renaming the Rust exports leaves every native call unresolved at runtime, and
nothing else in the build catches it — the APK still compiles and passes tests
that never touch the device.
"""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
KOTLIN = ROOT / "apps/usque_gui/android/app/src/main/kotlin/xyz/gate/vpn"
NATIVE_ENGINE = KOTLIN / "NativeEngine.kt"
RUST_ROOT = ROOT / "crates/usque-android/src"


def _declaring_class() -> tuple[str, str]:
    source = NATIVE_ENGINE.read_text(encoding="utf-8")
    package = re.search(r"^package\s+([\w.]+)", source, re.MULTILINE)
    object_name = re.search(r"(?:object|class)\s+(NativeEngine)\b", source)
    if package is None or object_name is None:
        raise AssertionError("NativeEngine.kt no longer declares a package and a class")
    return package.group(1), object_name.group(1)


def _kotlin_externals() -> set[str]:
    source = NATIVE_ENGINE.read_text(encoding="utf-8")
    return set(re.findall(r"external\s+fun\s+(native\w+)", source))


def _rust_exports() -> dict[str, list[str]]:
    exports: dict[str, list[str]] = {}
    for path in sorted(RUST_ROOT.rglob("*.rs")):
        text = path.read_text(encoding="utf-8")
        for symbol in re.findall(r"\bJava_[A-Za-z0-9_]+", text):
            exports.setdefault(symbol, []).append(path.name)
    return exports


class JniSymbolNamingTest(unittest.TestCase):
    def test_every_export_is_named_after_the_kotlin_package(self) -> None:
        package, class_name = _declaring_class()
        prefix = f"Java_{package.replace('.', '_')}_{class_name}_"
        foreign = sorted(
            symbol for symbol in _rust_exports() if not symbol.startswith(prefix)
        )
        self.assertEqual(
            foreign,
            [],
            f"these JNI exports are not reachable from {package}.{class_name}",
        )

    def test_every_native_method_has_an_export(self) -> None:
        package, class_name = _declaring_class()
        prefix = f"Java_{package.replace('.', '_')}_{class_name}_"
        exports = _rust_exports()
        missing = sorted(
            method for method in _kotlin_externals() if prefix + method not in exports
        )
        self.assertEqual(
            missing,
            [],
            "the Kotlin side declares native methods the engine does not export",
        )

    def test_the_proguard_rules_keep_the_declaring_class(self) -> None:
        package, class_name = _declaring_class()
        rules = (ROOT / "apps/usque_gui/android/app/proguard-rules.pro").read_text(
            encoding="utf-8"
        )
        self.assertIn(
            f"-keep class {package}.{class_name}",
            rules,
            "shrinking renames the class, which breaks the static JNI lookup",
        )


if __name__ == "__main__":
    unittest.main()
