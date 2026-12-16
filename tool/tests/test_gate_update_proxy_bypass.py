"""The update checker has to reach the distribution host on its own.

reqwest enables the ambient proxy configuration by default
(`auto_sys_proxy`), so a user-level `HTTPS_PROXY`/`HTTP_PROXY` left behind by
another tool -- or pointing at a local port nothing listens on any more --
silently turns `https://dl.903333.xyz/latest.json` into a network error and
the check reports `UPDATE_CHECK_NETWORK`. The VPN Gate directory client
already builds its client with `.no_proxy()`; this guard keeps the update
checker on the same footing. Nothing at compile time holds the two together.
"""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
UPDATE = ROOT / "crates/gate-core/src/update.rs"
VPNGATE_DOWNLOAD = ROOT / "crates/gate-core/src/vpngate/download.rs"

NEW_BODY = re.compile(r"pub fn new\(\) -> Result<Self, UpdateError> \{(?P<body>.*?)\n    \}", re.S)
BUILDER = re.compile(r"Client::builder\(\)(?P<tail>.*?)\.build\(\)", re.S)


class UpdateCheckerProxyTest(unittest.TestCase):
    def test_the_update_client_is_built_without_the_system_proxy(self) -> None:
        source = UPDATE.read_text(encoding="utf-8")
        new = NEW_BODY.search(source)
        self.assertIsNotNone(new, "UpdateChecker::new() is missing from update.rs")
        builder = BUILDER.search(new.group("body"))
        self.assertIsNotNone(builder, "UpdateChecker::new() no longer builds a reqwest client")
        self.assertIn(
            ".no_proxy()",
            builder.group("tail"),
            "the update client falls back to an ambient HTTPS_PROXY, so a stale proxy "
            "variable breaks the update check",
        )
        self.assertIn(
            ".dns_resolver(Arc::new(Ipv4FirstResolver))",
            builder.group("tail"),
            "the update client races IPv6 against IPv4 and loses to a stalling IPv6 edge",
        )
        self.assertIn("impl Resolve for Ipv4FirstResolver", source)

    def test_the_directory_client_keeps_the_same_choice(self) -> None:
        source = VPNGATE_DOWNLOAD.read_text(encoding="utf-8")
        builder = BUILDER.search(source)
        self.assertIsNotNone(builder, "the VPN Gate directory client builder moved")
        self.assertIn(".no_proxy()", builder.group("tail"))

    def test_the_manifest_fetch_asks_the_same_host_once_more(self) -> None:
        source = UPDATE.read_text(encoding="utf-8")
        fetch = re.search(r"async fn fetch_manifest\(.*?\n\}\n", source, re.S)
        self.assertIsNotNone(fetch, "fetch_manifest is missing from update.rs")
        body = fetch.group(0)
        self.assertIn("error.is_connect() || error.is_timeout()", body)
        self.assertGreaterEqual(
            body.count("fetch_bounded("),
            2,
            "a failed TLS handshake to the distribution edge should get one more attempt",
        )


if __name__ == "__main__":
    unittest.main()
