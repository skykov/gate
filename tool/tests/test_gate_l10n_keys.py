"""Every key the widgets ask for must exist, and no key may map to an empty string.

`strings.get('x')` falls back to the raw key when no map defines `x`, so a typo or
a forgotten translation ships as ``gate_vpn_untested`` in the middle of a Chinese
sentence. 1.0.27 shipped exactly that shape: the node row asked for
``gate_vpn_untested`` while only the English map had it.

The map literals live spread over ``apps/gate_gui/lib/core/l10n`` (one file per
feature, 21 locales per file), so the check is deliberately file-agnostic: a key
counts as defined when any l10n file declares it. Keys that are built at runtime
(``'endpoint_preset_$value'``) are skipped — they cannot be checked statically.
"""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
LIB = ROOT / "apps/gate_gui/lib"
L10N = LIB / "core/l10n"

DEFINITION = re.compile(r"""['"]([A-Za-z0-9_]+)['"]\s*:\s*(['"])""")
LOOKUP = re.compile(r"""strings\.get\(\s*'([^']+)'\s*\)""")
EMPTY = re.compile(r"""['"]([A-Za-z0-9_]+)['"]\s*:\s*(['"])\2""")


def definitions() -> dict[str, list[str]]:
    found: dict[str, list[str]] = {}
    for path in sorted(L10N.rglob("*.dart")):
        text = path.read_text(encoding="utf-8")
        for match in DEFINITION.finditer(text):
            found.setdefault(match.group(1), []).append(path.name)
    return found


def lookups() -> dict[str, list[str]]:
    found: dict[str, list[str]] = {}
    for path in sorted(LIB.rglob("*.dart")):
        if L10N in path.parents:
            continue
        text = path.read_text(encoding="utf-8")
        for match in LOOKUP.finditer(text):
            key = match.group(1)
            if "$" in key:
                continue
            found.setdefault(key, []).append(path.relative_to(LIB).as_posix())
    return found


class LocalisationKeyTest(unittest.TestCase):
    def test_every_lookup_resolves_to_a_definition(self) -> None:
        defined = definitions()
        missing = {
            key: sorted(files)
            for key, files in lookups().items()
            if key not in defined
        }
        report = "\n".join(f"{key} used in {files}" for key, files in sorted(missing.items()))
        self.assertEqual(missing, {}, f"keys with no l10n definition:\n{report}")

    def test_no_key_maps_to_an_empty_string(self) -> None:
        offenders: list[str] = []
        for path in sorted(L10N.rglob("*.dart")):
            text = path.read_text(encoding="utf-8")
            for match in EMPTY.finditer(text):
                offenders.append(f"{path.name}:{match.group(1)}")
        self.assertEqual(offenders, [], "\n".join(offenders))

    def test_the_node_row_state_keys_are_all_present(self) -> None:
        defined = definitions()
        for key in (
            "gate_vpn_verified",
            "gate_vpn_failed",
            "gate_vpn_untested",
            "gate_vpn_unknown",
            "gate_remote_probe_stale",
        ):
            self.assertTrue(key in defined, f"{key} is what the VPN Gate row renders")


if __name__ == "__main__":
    unittest.main()
