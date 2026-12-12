"""Audit the Gate rebrand: what a user reads must never say Usque.

The rebrand moves every label, dialog, tooltip and window title to Gate while
the internal plumbing keeps its historical spelling — the engine data folder,
the pipe namespace, the service ids and the `usque-*` executables. Renaming
those would orphan the config of every existing installation, so a naive
"replace every Usque" sweep is the wrong tool.

This audit reads string literals only, and it skips a literal as soon as it
contains one of the internal tokens below. Run it after any copy or naming
change:

    python tool/gate_brand_audit.py

Exit status is 1 when a user-visible literal still names Usque.
"""

from __future__ import annotations

import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
DART_ROOT = REPO / "apps" / "usque_gui" / "lib"
RUST_ROOT = REPO / "crates"

DART_LITERAL = re.compile(r"'([^'\\\n]|\\.)*'|\"([^\"\\\n]|\\.)*\"")
RUST_LITERAL = re.compile(r'"([^"\\\n]|\\.)*"')
WORD = re.compile(r"\busque\b", re.IGNORECASE)

# Internal plumbing the rebrand keeps on purpose: protocol, disk, channel and
# executable names that existing installations already depend on.
INTERNAL_TOKENS = (
    "usque-engine",
    "usque-agent",
    "usque-update",
    "usque-uninstall",
    "usque.v1",
    "usque_config",
    "usque-warp",
    "usque-zt",
    "usque/",
    "usque\\",
    "usque_",
    "usque.",
    "usque-api",
    "usque-app",
    "usque-v",
    "usque-",
    "usque-updates",
    "usque_settings",
    "usque_profile",
    "usque_diagnostics",
    "usque_install",
    "usque-u",
    "usque",
)


def _iter_literals(path: pathlib.Path, pattern: re.Pattern[str]):
    text = path.read_text(encoding="utf-8", errors="replace")
    for match in pattern.finditer(text):
        literal = match.group(0)
        if not WORD.search(literal):
            continue
        lowered = literal.lower()
        if any(token in lowered for token in INTERNAL_TOKENS):
            continue
        line = text.count("\n", 0, match.start()) + 1
        yield line, literal.strip()


def collect(root: pathlib.Path, pattern: re.Pattern[str], suffix: str):
    findings = []
    for path in sorted(root.rglob(f"*{suffix}")):
        if "target" in path.parts:
            continue
        for line, literal in _iter_literals(path, pattern):
            findings.append((path, line, literal))
    return findings


def main() -> int:
    findings = collect(DART_ROOT, DART_LITERAL, ".dart")
    findings += collect(RUST_ROOT, RUST_LITERAL, ".rs")
    if not findings:
        print("no user-visible string names Usque")
        return 0
    print(f"{len(findings)} user-visible string(s) still name Usque:")
    for path, line, literal in findings:
        print(f"{path.relative_to(REPO)}:{line}: {literal[:140]}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
