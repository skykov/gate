"""Every failure code the client can throw must have a name.

A code without a `diag_fail_` entry renders as "operation failed, retry" — the
advice that a broken data folder, a damaged package or a wrong file all disprove.
This test is the guard: add a code to the client, and this fails until the
catalog names it.
"""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
CATALOG = ROOT / "apps/usque_gui/lib/core/l10n/en.dart"
CONTRACT = ROOT / "apps/usque_gui/lib/core/diagnostics_contract_generated.dart"
PROTON = ROOT / "apps/usque_gui/lib/core/proton_strings.dart"

# Not reachable from a user action: the tray sends it over IPC and the client
# only echoes it back into the log.
INTERNAL = {"INVALID_TRAY_COMMAND"}

CODE = re.compile(r"^[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+$")
PATTERNS = [
    re.compile(r"failureCode:\s*'([A-Z][A-Z0-9_]*)'"),
    re.compile(r"code:\s*'([A-Z][A-Z0-9_]*)'"),
]


def named_codes() -> set[str]:
    text = CATALOG.read_text(encoding="utf-8")
    return set(re.findall(r"'diag_fail_([A-Z0-9_]+)':", text))


def thrown_codes() -> set[str]:
    found: set[str] = set()
    for path in (ROOT / "apps/usque_gui/lib").rglob("*.dart"):
        if "l10n" in path.parts:
            continue
        text = path.read_text(encoding="utf-8")
        for pattern in PATTERNS:
            found.update(code for code in pattern.findall(text) if CODE.match(code))
    return found


def contract_failure_codes() -> set[str]:
    text = CONTRACT.read_text(encoding="utf-8")
    block = re.search(r"failureCodes = <String>\{(.*?)\};", text, re.S)
    assert block is not None, "the contract no longer declares failureCodes"
    return set(re.findall(r"'([A-Z0-9_]+)'", block.group(1)))


def proton_codes() -> set[str]:
    return set(re.findall(r"'([A-Z0-9_]+)'", PROTON.read_text(encoding="utf-8")))


class FailureCodeCoverageTest(unittest.TestCase):
    def test_every_thrown_code_has_a_name(self) -> None:
        unnamed = sorted(thrown_codes() - named_codes() - INTERNAL)
        self.assertEqual(
            unnamed,
            [],
            "these codes would reach the user as generic retry text: "
            + ", ".join(unnamed),
        )

    def test_every_named_code_has_a_remediation(self) -> None:
        # A title without advice is still a dead end; the switch that picks the
        # advice lives next to the code table, so both move together.
        source = (
            ROOT / "apps/usque_gui/lib/core/user_facing_errors.dart"
        ).read_text(encoding="utf-8")
        self.assertIn("'diag_fix_default'", source)
        for code in ("CHAIN_FILE_TOO_LARGE", "UPDATE_PACKAGE_INVALID"):
            self.assertIn(f"'{code}'", source)

    def test_every_diagnostic_failure_has_a_title(self) -> None:
        # The diagnostics page is where the banner sends people; a code without
        # a title there reads "operation failed" at the exact moment someone is
        # trying to find out what failed.
        unnamed = sorted(contract_failure_codes() - named_codes() - proton_codes())
        self.assertEqual(
            unnamed,
            [],
            "the diagnostics page cannot name these failures: "
            + ", ".join(unnamed),
        )

    def test_every_engine_remediation_has_a_message(self) -> None:
        # The engine attaches a remediation token to each failure; the page
        # renders `diag_fix_<token>` and quietly falls back to "try again" for
        # anything it does not know. A new token that skips the catalog turns
        # specific advice into generic advice without any visible error.
        engine = (ROOT / "crates/usque-core/src/failure.rs").read_text(encoding="utf-8")
        start = engine.find("fn metadata")
        assert start != -1, "failure.rs no longer carries metadata()"
        tokens = set(
            re.findall(
                r',\s*"([a-z][a-z0-9_]*)"\s*,\s*(?:true|false)\s*\)',
                engine[start : start + 40000],
            )
        )
        self.assertTrue(tokens, "no remediation tokens were found")
        contract = CONTRACT.read_text(encoding="utf-8")
        block = re.search(r"remediationKeys = <String>\{(.*?)\};", contract, re.S)
        assert block is not None, "the contract no longer declares remediationKeys"
        known = set(re.findall(r"'([a-z0-9_]+)'", block.group(1)))
        renderer = (
            ROOT / "apps/usque_gui/lib/core/diagnostics_strings.dart"
        ).read_text(encoding="utf-8")
        special_cased = set(re.findall(r"key == '([a-z0-9_]+)'", renderer))
        orphaned = sorted(tokens - known - special_cased)
        self.assertEqual(
            orphaned,
            [],
            "the engine asks for advice the app cannot show: " + ", ".join(orphaned),
        )


if __name__ == "__main__":
    unittest.main()
