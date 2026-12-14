#!/usr/bin/env python3
"""Guard the diagnostics rule table against drift.

The table decides what Gate tells a user about a failure, so every row must
name things that exist: a title the catalogues carry, a repair the contract
publishes, checks that the report can produce, and facts the reasoner knows how
to read. A row that names anything else silently never matches, which is worse
than a test that fails here.
"""
from __future__ import annotations

import json
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
CONTRACT = ROOT / "proto/gate/diagnostics-contract.json"
RULES = ROOT / "apps/gate_gui/assets/diagnostics/rules.json"
CATALOG = ROOT / "apps/gate_gui/lib/core/l10n/en.dart"

PREFIXES = {
    "check",
    "code",
    "event",
    "evidence",
    "tok",
    "metric",
    "summary",
    "stage",
    "transport",
    "family",
    "retryable",
    "observation",
    "timeline",
    "duration",
    "plat",
    "mode",
}

TEST = re.compile(
    r"^([a-z]+):([A-Za-z0-9_.\-]+?)(>=|<=|!=|=|>|<)?(-?[0-9]+(?:\.[0-9]+)?)?$"
)
TOKEN = re.compile(r"^tok:([A-Za-z0-9_.\-]*)=([A-Za-z0-9_.\-]+)$")

MINIMUM_RULES = 50


def load() -> tuple[dict, dict]:
    return (
        json.loads(CONTRACT.read_text(encoding="utf-8")),
        json.loads(RULES.read_text(encoding="utf-8")),
    )


def catalogue_keys() -> set[str]:
    return set(re.findall(r"'([A-Za-z0-9_]+)':", CATALOG.read_text(encoding="utf-8")))


class DiagnosticRulesTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.contract, cls.table = load()
        cls.keys = catalogue_keys()
        cls.rule_ids = {rule["id"] for rule in cls.table["rules"]}
        cls.checks = {check["id"] for check in cls.contract["checks"]}
        cls.codes = set(cls.contract["failure_codes"])
        cls.events = set(cls.contract["event_types"])
        cls.evidence = set(cls.contract["evidence_keys"])
        cls.actions = set(cls.contract["remediation_keys"])

    def test_the_table_is_worth_calling_detailed(self):
        self.assertEqual(self.table["schema_version"], 1)
        self.assertGreaterEqual(
            len(self.table["rules"]),
            MINIMUM_RULES,
            "the table stopped being a catalogue of known failures",
        )

    def test_no_rule_id_repeats(self):
        ids = [rule["id"] for rule in self.table["rules"]]
        self.assertEqual(len(ids), len(set(ids)), "duplicate rule ids")

    def test_every_rule_names_a_title_that_exists(self):
        problems: list[str] = []
        for rule in self.table["rules"]:
            code = rule.get("title_code")
            key = rule.get("title_key")
            if code is None and key is None:
                problems.append(f"{rule['id']}: no title")
            if code is not None and f"diag_fail_{code}" not in self.keys:
                problems.append(f"{rule['id']}: no title for code {code}")
            if key is not None and key not in self.keys:
                problems.append(f"{rule['id']}: unknown title key {key}")
        self.assertEqual(problems, [])

    def test_every_repair_is_a_contract_token(self):
        problems = [
            f"{rule['id']}: {rule['action']}"
            for rule in self.table["rules"]
            if rule["action"] not in self.actions
        ]
        self.assertEqual(problems, [])

    def test_every_evidence_check_exists(self):
        problems: list[str] = []
        for rule in self.table["rules"]:
            for check in rule.get("checks", []):
                if check not in self.checks:
                    problems.append(f"{rule['id']}: unknown check {check}")
        self.assertEqual(problems, [])

    def test_every_test_names_a_fact_that_exists(self):
        problems: list[str] = []
        for rule in self.table["rules"]:
            for field in ("when", "any", "none"):
                for raw in rule.get(field, []):
                    entry = raw[1:] if raw.startswith("!") else raw
                    token = TOKEN.match(entry)
                    if token:
                        key = token.group(1)
                        if key and key not in self.evidence:
                            problems.append(
                                f"{rule['id']}: unknown evidence key {key}"
                            )
                        continue
                    match = TEST.match(entry)
                    if not match:
                        problems.append(f"{rule['id']}: unreadable test {raw}")
                        continue
                    prefix, name = match.group(1), match.group(2)
                    if prefix not in PREFIXES:
                        problems.append(f"{rule['id']}: unknown prefix {prefix}")
                    elif prefix == "check" and name not in self.checks:
                        problems.append(f"{rule['id']}: unknown check {name}")
                    elif prefix == "event" and name not in self.events:
                        problems.append(f"{rule['id']}: unknown event {name}")
                    elif prefix == "evidence" and name not in self.evidence:
                        problems.append(f"{rule['id']}: unknown evidence {name}")
        self.assertEqual(problems, [])

    def test_no_rule_matches_nothing_forever(self):
        """A rule whose two tests contradict each other can never fire."""
        problems: list[str] = []
        for rule in self.table["rules"]:
            bounds: dict[str, tuple[float, float]] = {}
            for raw in rule.get("when", []):
                if raw.startswith("!"):
                    continue
                match = TEST.match(raw)
                if not match or match.group(4) is None:
                    continue
                fact, op = f"{match.group(1)}:{match.group(2)}", match.group(3)
                value = float(match.group(4))
                low, high = bounds.get(fact, (float("-inf"), float("inf")))
                if op in (">", ">="):
                    low = max(low, value)
                elif op in ("<", "<="):
                    high = min(high, value)
                bounds[fact] = (low, high)
            for fact, (low, high) in bounds.items():
                if low > high:
                    problems.append(f"{rule['id']}: {fact} can never satisfy {low}..{high}")
        self.assertEqual(problems, [])


if __name__ == "__main__":
    unittest.main(verbosity=2)
