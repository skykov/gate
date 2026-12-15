"""Guard the release helpers that only ever run by hand.

`tool/release` is not exercised by CI, so the pieces a release depends on are
pinned here: the mirror repository, the note URL that the client follows, and
the fact that the published manifest is assembled rather than typed.
"""

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
RELEASE = ROOT / "tool" / "release"


class ReleaseHelpersTest(unittest.TestCase):
    def test_the_mirror_is_our_own_repository(self):
        text = (RELEASE / "publish_release.py").read_text(encoding="utf-8")
        self.assertIn('REPO = "skykov/gate-dist"', text)
        self.assertIn("uploads.github.com", text)

    def test_the_helpers_do_not_reach_for_another_account(self):
        retired = "George" + "Xie2333"
        for name in ("publish_release.py", "stage_release.sh", "verify_release.sh", "README.md"):
            text = (RELEASE / name).read_text(encoding="utf-8")
            self.assertNotIn(retired, text, name)

    def test_staging_downloads_exactly_what_the_manifest_promises(self):
        text = (RELEASE / "stage_release.sh").read_text(encoding="utf-8")
        for name in (
            "Gate-${VERSION}-windows-x64.zip",
            "gate-${VERSION}-android-arm64-v8a.apk",
            "Gate-Setup-${VERSION}-x64.exe",
            "latest.json",
            "notes-${VERSION}.html",
        ):
            self.assertIn(name, text)
        self.assertIn("sha256sum", text)

    def test_verification_looks_at_both_the_manifest_and_the_pool(self):
        text = (RELEASE / "verify_release.sh").read_text(encoding="utf-8")
        self.assertIn("/latest.json", text)
        self.assertIn("/vpngate/pool/latest.json", text)
        self.assertIn("sha_match=", text)
        self.assertIn("cf-cache-status", text)


if __name__ == "__main__":
    unittest.main()
