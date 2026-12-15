"""Nothing first-party may still carry the pre-rename product name.

The legacy spelling is assembled from two halves on purpose. Written as one
literal, this file would be the single place that trips its own scan — and the
same trick keeps accidental reintroduction obvious in review.

A line may name the old product on purpose when it deletes what the old
installer left behind. Those lines carry a ``legacy-sweep`` marker, so an
accidental mention still fails while the cleanup code stays readable.
"""

from __future__ import annotations

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LEGACY = "us" + "que"
MARKER = "legacy-sweep"

SKIP_DIRS = {".git", "target", "build", ".dart_tool", "node_modules", "__pycache__"}
BINARY = {".png", ".jpg", ".jpeg", ".ico", ".icns", ".so", ".dll", ".exe", ".zip",
          ".apk", ".aab", ".jar", ".bin", ".pdf", ".woff", ".woff2", ".ttf", ".otf",
          ".ttc", ".mp4", ".webp", ".gif"}


class NoLegacyBrandTests(unittest.TestCase):
    maxDiff = 400

    def test_first_party_files_never_mention_the_old_name(self):
        # Vendored trees used to be exempt. They are not any more: the copies we
        # carry are patched by us, so their identifiers, copyright lines and test
        # names are ours to spell. The only remaining exemption is the sweep code
        # that deliberately names what an older installer left on disk.
        offenders: list[str] = []
        for path in ROOT.rglob("*"):
            if not path.is_file():
                continue
            if any(part in SKIP_DIRS for part in path.relative_to(ROOT).parts):
                continue
            if path.suffix.lower() in BINARY or path.stat().st_size > 2_000_000:
                continue
            try:
                text = path.read_text(encoding="utf-8")
            except (UnicodeDecodeError, OSError):
                continue
            for number, line in enumerate(text.splitlines(), 1):
                if MARKER in line:
                    continue
                if LEGACY in line.lower():
                    offenders.append(f"{path.relative_to(ROOT).as_posix()}:{number}: {line.strip()[:120]}")
        self.assertEqual([], offenders, "files still name the previous product")


if __name__ == "__main__":
    unittest.main()
