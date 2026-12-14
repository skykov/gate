"""Guards the one string that has to agree across two languages.

The Dart client downloads an update package into a directory that the Rust
helper then re-checks before it installs anything: the helper rejects any
package whose parent is not its own private cache. Nothing at compile time
connects `desktop_engine_client.dart` to `crates/gate-update/src/windows.rs`,
and getting it wrong stays silent until a user clicks update -- 1.0.0 through
1.0.3 shipped with the two disagreeing, so every Windows in-app update failed
with "the MSI is outside Gate's private update cache". This test reads both
sources and fails when they drift apart again.
"""

from __future__ import annotations

import pathlib
import re
import unittest

from tool.tests.legacy import LEGACY_LOWER

ROOT = pathlib.Path(__file__).resolve().parents[2]
DART = ROOT / "apps/gate_gui/lib/services/desktop_engine_client.dart"
RUST = ROOT / "crates/gate-update/src/windows.rs"

DART_PATH = re.compile(
    r"return '\$localAppData\$\{Platform\.pathSeparator\}(\w+)'"
    r"\s*\n\s*'\$\{Platform\.pathSeparator\}(\w+)'"
)
RUST_FN = re.compile(r"fn update_cache_directory\(\)[^{]*\{(?P<body>.*?)\n\}", re.S)
RUST_JOIN = re.compile(r'\.join\("([^"]+)"\)')


def dart_cache_segments() -> list[str]:
    found = DART_PATH.search(DART.read_text(encoding="utf-8"))
    if found is None:
        raise AssertionError(
            "desktop_engine_client.dart no longer builds the update cache path from "
            "LOCALAPPDATA plus two literal segments; update this test with it"
        )
    return [found.group(1), found.group(2)]


def rust_cache_segments() -> list[str]:
    body = RUST_FN.search(RUST.read_text(encoding="utf-8"))
    if body is None:
        raise AssertionError("update_cache_directory() is missing from windows.rs")
    joins = RUST_JOIN.findall(body.group("body"))
    if not joins:
        raise AssertionError("update_cache_directory() no longer joins a literal path")
    return joins


class UpdateCacheContractTest(unittest.TestCase):
    def test_dart_and_rust_agree_on_the_cache_directory(self) -> None:
        dart = [segment.lower() for segment in dart_cache_segments()]
        rust = [segment.lower() for segment in rust_cache_segments()]
        self.assertEqual(
            dart,
            rust,
            "the Dart download directory and the Rust cache check disagree, so an "
            "update the app downloads would be rejected by the helper",
        )

    def test_the_cache_is_scoped_to_the_product(self) -> None:
        segments = [segment.lower() for segment in rust_cache_segments()]
        self.assertEqual(
            "gate",
            segments[0],
            "the helper's private cache left the product directory",
        )
        self.assertNotIn(
            LEGACY_LOWER,
            segments,
            "the helper keeps a pre-rename cache directory",
        )


if __name__ == "__main__":
    unittest.main()
