"""The notes page must hand people a link, not a file name to assemble.

The page said "download from this page" while printing bare package names, so
the only way to get a build was to know the URL scheme. This keeps the links in.
"""

from __future__ import annotations

import importlib.util
import json
import pathlib
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
MODULE = ROOT / "tool/gate_release_notes.py"


def load_module():
    spec = importlib.util.spec_from_file_location("gate_release_notes", MODULE)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class ReleaseNotesLinkTest(unittest.TestCase):
    def test_every_package_is_a_link(self) -> None:
        module = load_module()
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            mirror = "https://github.com/skykov/gate-dist/releases/download/v1.0.14"
            (root / "latest.json").write_text(
                json.dumps(
                    {
                        "notes_url": "https://dl.903333.xyz/notes/1.0.14",
                        "artifacts": [
                            {
                                "variant": "x64-v2",
                                "url": f"{mirror}/Gate-1.0.14-windows-x64.zip",
                            },
                            {
                                "variant": "arm64-v8a",
                                "url": f"{mirror}/gate-1.0.14-android-arm64-v8a.apk",
                            },
                        ],
                    }
                ),
                encoding="utf-8",
            )
            (root / "Gate-1.0.14-windows-x64.zip").write_bytes(b"zip")
            (root / "Gate-Setup-1.0.14-x64.exe").write_bytes(b"setup")
            (root / "gate-1.0.14-android-arm64-v8a.apk").write_bytes(b"apk")

            windows = module.describe(root, "Gate-*-windows-x64.zip")
            setup = module.describe(root, "Gate-Setup-*-x64.exe")
            android = module.describe(root, "gate-*-android-arm64-v8a.apk")
            urls, mirror_base = module.published_urls(root)

            for described in (windows, setup, android):
                assert described is not None
                row = module.artefact_row("package", described, urls, mirror_base)
                self.assertIn('<a href="', row, f"{described[0]} is not a link")
            self.assertEqual(
                urls["Gate-1.0.14-windows-x64.zip"],
                f"{mirror}/Gate-1.0.14-windows-x64.zip",
            )
            # The installer is not a manifest artifact; it still lives on the mirror.
            setup_row = module.artefact_row("package", setup, urls, mirror_base)
            self.assertIn(f"{mirror}/Gate-Setup-1.0.14-x64.exe", setup_row)

    def test_origin_link_comes_first_and_mirror_stays_available(self) -> None:
        module = load_module()
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            mirror = "https://github.com/skykov/gate-dist/releases/download/v1.0.14"
            (root / "latest.json").write_text(
                json.dumps(
                    {
                        "notes_url": "https://dl.903333.xyz/notes/1.0.14",
                        "artifacts": [
                            {
                                "variant": "x64-v2",
                                "url": f"{mirror}/Gate-1.0.14-windows-x64.zip",
                            },
                        ],
                    }
                ),
                encoding="utf-8",
            )
            (root / "Gate-1.0.14-windows-x64.zip").write_bytes(b"zip")
            (root / "Gate-Setup-1.0.14-x64.exe").write_bytes(b"setup")

            windows = module.describe(root, "Gate-*-windows-x64.zip")
            setup = module.describe(root, "Gate-Setup-*-x64.exe")
            urls, mirror_base = module.published_urls(root)
            origin = module.origin_base(root)
            self.assertEqual(origin, "https://dl.903333.xyz")

            for described in (windows, setup):
                assert described is not None
                row = module.artefact_row("package", described, urls, mirror_base, origin)
                origin_href = f"https://dl.903333.xyz/files/{described[0]}"
                self.assertIn(f'<a href="{origin_href}">', row)
                self.assertIn(f'<a href="{mirror}/', row)
                mirror_index = row.index(f"{mirror_base}/")
                origin_index = row.index(origin_href)
                self.assertLess(origin_index, mirror_index)
                self.assertIn(">GitHub 镜像</a>", row)

            # Without an origin the row keeps the single manifest link.
            plain = module.artefact_row("package", windows, urls, mirror_base)
            self.assertNotIn("GitHub 镜像", plain)


if __name__ == "__main__":
    unittest.main()
