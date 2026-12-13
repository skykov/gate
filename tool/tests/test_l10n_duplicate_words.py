"""Localised strings must not repeat the same word twice in a row.

A generator that pastes "chain file" into a template produced
"ملف ملف السلسلة" (file file chain) in Arabic, which reads like a typo and
shipped in 1.0.13. Exact duplicates are always a mistake; a pair that only
differs in case ("Wählen Sie ... sie ...") is normal German and is ignored.
"""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
L10N = ROOT / "apps/usque_gui/lib/core/l10n"

ENTRY = re.compile(r"'([A-Za-z0-9_]+)':\s*\n?\s*'((?:[^'\\]|\\.)*)'")

# Vietnamese is written in syllables: "bắt đầu đầu dò" (started the probe) is
# correct, so adjacency alone does not indicate a typo there.
SYLLABIC = {"vi"}

# Dutch reflexive pronouns legitimately double: "wanneer je je aanmeldt".
ALLOWED = {("nl", "je je")}


def entries(path: pathlib.Path) -> dict[str, str]:
    return dict(ENTRY.findall(path.read_text(encoding="utf-8")))


class DuplicateWordTest(unittest.TestCase):
    def test_no_string_repeats_a_word(self) -> None:
        offenders: list[str] = []
        for path in sorted(L10N.glob("*.dart")):
            if path.stem in SYLLABIC:
                continue
            for key, value in entries(path).items():
                words = value.split()
                for first, second in zip(words, words[1:]):
                    if (path.stem, f"{first} {second}") in ALLOWED:
                        continue
                    if first == second and len(first) > 1:
                        offenders.append(f"{path.stem}:{key} repeats {first!r} in {value!r}")
        self.assertEqual(offenders, [], "\n".join(offenders))

    def test_the_arabic_chain_file_titles_name_the_file_once(self) -> None:
        arabic = entries(L10N / "ar.dart")
        for key in (
            "diag_fail_CHAIN_FILE_BUSY",
            "diag_fail_CHAIN_FILE_TOO_LARGE",
            "diag_fail_CHAIN_FILE_UNAVAILABLE",
            "diag_fix_choose_chain_file",
        ):
            value = arabic[key]
            words = value.split()
            for first, second in zip(words, words[1:]):
                self.assertNotEqual(first, second, f"{key} repeats {first!r}")
            self.assertIn("سلسلة", value, f"{key} should name the chain, not just the file")


if __name__ == "__main__":
    unittest.main()
