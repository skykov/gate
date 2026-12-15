"""Nothing Gate ships may depend on an account or repository we do not run.

Both the VPN list and the release manifest used to be read from a personal
account's repositories. The list and the manifest now live on our own origin,
with a mirror we control as the fallback, and this test keeps it that way: a
stray constant would silently reintroduce a dependency that can disappear.
"""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]

UPDATE = ROOT / "crates/gate-core/src/update.rs"
EXIT_PROBE = ROOT / "crates/gate-core/src/exit_probe.rs"
DOWNLOAD = ROOT / "crates/gate-core/src/vpngate/download.rs"

OUR_ORIGIN = "dl.903333.xyz"
OUR_MIRROR = "skykov/gate-dist"
RETIRED_ACCOUNT = "GeorgeXie2333"


def _text(path: pathlib.Path) -> str:
    return path.read_text(encoding="utf-8")


class SelfHostedDependencyTest(unittest.TestCase):
    def test_the_release_manifest_is_asked_from_our_origin_first(self) -> None:
        text = _text(UPDATE)
        self.assertIn(f'"https://{OUR_ORIGIN}/latest.json"', text)
        self.assertIn(OUR_MIRROR, text)
        self.assertIn(
            "endpoint: UPDATE_ENDPOINT.to_owned()",
            text,
            "a fresh checker must start at our own manifest, not at the mirror",
        )

    def test_no_constants_point_at_the_retired_account(self) -> None:
        for path in (UPDATE, EXIT_PROBE):
            for line in _text(path).splitlines():
                stripped = line.strip()
                if not stripped.startswith("const ") and "user_agent(" not in stripped:
                    continue
                self.assertNotIn(
                    RETIRED_ACCOUNT, stripped, f"{path.name}: {stripped}"
                )

    def test_the_engine_user_agent_names_a_repository_we_run(self) -> None:
        self.assertIn(OUR_MIRROR, _text(EXIT_PROBE))

    def test_the_pool_is_read_from_our_origin_and_our_mirror(self) -> None:
        text = _text(DOWNLOAD)
        self.assertIn(f'pub const ORIGIN: &str = "https://{OUR_ORIGIN}/vpngate/"', text)
        self.assertIn(f'pub const RAW_URL: &str = "https://{OUR_ORIGIN}/vpngate/pool/latest.json"', text)
        self.assertIn('pub const MIRROR_REPO: &str = "skykov/gate-pool"', text)
        self.assertIn("/gh/skykov/gate-pool@latest/pool/latest.json", text)

    def test_the_retired_account_only_survives_as_a_recognised_stale_cache(self) -> None:
        text = _text(DOWNLOAD)
        occurrences = text.count(RETIRED_ACCOUNT)
        self.assertGreaterEqual(occurrences, 1, "the legacy cache check was removed")
        start = text.index("fn legacy_cache_url")
        end = text.index("fn pinned_path")
        self.assertEqual(
            occurrences,
            text[start:end].count(RETIRED_ACCOUNT),
            "an old-account URL is accepted outside the legacy cache check",
        )


if __name__ == "__main__":
    unittest.main()
