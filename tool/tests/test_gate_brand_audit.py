"""Fails when a label, dialog or tooltip still says Usque.

The rebrand is a copy change, so nothing fails to compile when a string is
missed: it simply shows up in a window. This test runs the audit as an
assertion so a stray `Usque` cannot ship, while the internal names the audit
skips (engine folder, pipe namespace, `usque-*` executables) stay untouched.
"""

from __future__ import annotations

import importlib.util
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
AUDIT = ROOT / "tool/gate_brand_audit.py"


def _load_audit():
    spec = importlib.util.spec_from_file_location("gate_brand_audit", AUDIT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class VisibleBrandTest(unittest.TestCase):
    def test_no_user_visible_string_names_usque(self):
        audit = _load_audit()
        findings = audit.collect(audit.DART_ROOT, audit.DART_LITERAL, ".dart")
        findings += audit.collect(audit.RUST_ROOT, audit.RUST_LITERAL, ".rs")
        self.assertEqual(
            [],
            [
                f"{path.relative_to(ROOT)}:{line}: {literal}"
                for path, line, literal in findings
            ],
        )


if __name__ == "__main__":
    unittest.main()
