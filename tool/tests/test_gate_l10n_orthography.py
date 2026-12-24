"""German and Turkish strings use their real letters, not ASCII stand-ins."""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
L10N = ROOT / "apps" / "gate_gui" / "lib" / "core" / "l10n"
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"

GERMAN_STANDINS = (
    "Bestaetigen",
    "Bestaetigung",
    "Geraet",
    "Geraets",
    "Identitaet",
    "Identitaeten",
    "Passwoerter",
    "Waehle",
    "aendert",
    "benoetigt",
    "bestaetigen",
    "enthaelt",
    "geaenderte",
    "geschuetzte",
    "geschuetzten",
    "geschuetzt",
    "gewaehlte",
    "gueltige",
    "laesst",
    "oeffnen",
    "rueckgaengig",
    "schuetzen",
    "ueberein",
    "verfuegbar",
    "verschluesselte",
    "verschluesselt",
    "zurueck",
)
TURKISH_STANDINS = (
    "ihtiyac",
    "onayiniza",
    "icin",
    "onaylayin",
    "Islemi",
    "yeniden acin",
    "kapatin",
)


def _values(path: pathlib.Path) -> list[str]:
    text = path.read_text(encoding="utf-8")
    return [m.group(2) for m in re.finditer(r"'([a-zA-Z0-9_]+)':\s*'((?:[^'\\]|\\.)*)'", text)]


class L10nOrthographyTest(unittest.TestCase):
    def test_german_uses_umlauts_and_sharp_s(self) -> None:
        values = _values(L10N / "de.dart")
        joined = "\n".join(values)
        for word in GERMAN_STANDINS:
            self.assertIsNone(
                re.search(rf"\b{word}\b", joined),
                f"de.dart still writes {word}",
            )
        self.assertIn("Wähle", joined)
        self.assertIn("Passwörter", joined)
        self.assertIn("rückgängig", joined)

    def test_turkish_uses_dotted_and_dotless_i(self) -> None:
        values = _values(L10N / "tr.dart")
        joined = "\n".join(values)
        for word in TURKISH_STANDINS:
            self.assertIsNone(
                re.search(rf"\b{word}\b", joined),
                f"tr.dart still writes {word}",
            )
        self.assertIn("Devam etmek için GateRoute onayınıza ihtiyaç duyuyor", joined)
        self.assertIn("İşlemi GateRoute isteminde onaylayın, sonra yeniden deneyin.", joined)
        self.assertIn("yeniden açın veya önce sistem vekil sunucusunu kapatın.", joined)

    def test_ci_runs_the_guard(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn(
            "python3 -m unittest tool.tests.test_gate_l10n_orthography",
            workflow,
        )


if __name__ == "__main__":
    unittest.main()
