"""The update checker has to reach the distribution host by every route the
machine offers.

reqwest enables the ambient proxy configuration by default
(`auto_sys_proxy`), so a user-level `HTTPS_PROXY`/`HTTP_PROXY` left behind by
another tool -- or pointing at a local port nothing listens on any more --
silently turns `https://dl.903333.xyz/latest.json` into a network error and
the check reports `UPDATE_CHECK_NETWORK`. The direct client is therefore
built with `.no_proxy()` (as the VPN Gate directory client already is). The
direct route itself can stall (a dead IPv6 edge answers the TCP handshake and
then goes silent), so the same manifest is then requested once more through
the proxy the machine already exports. Nothing at compile time holds the
three pieces together.
"""

from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
UPDATE = ROOT / "crates/gate-core/src/update.rs"
VPNGATE_DOWNLOAD = ROOT / "crates/gate-core/src/vpngate/download.rs"
ANDROID_MAINTENANCE = (
    ROOT / "apps/gate_gui/android/app/src/main/kotlin/xyz/gate/vpn/AndroidMaintenance.kt"
)
WORKFLOW = ROOT / ".github/workflows/gate-build.yml"

NEW_BODY = re.compile(r"pub fn new\(\) -> Result<Self, UpdateError> \{(?P<body>.*?)\n    \}", re.S)
BUILDER = re.compile(r"Client::builder\(\)(?P<tail>.*?)\.build\(\)", re.S)
DIRECT_CLIENT = re.compile(
    r"let client = update_client_builder\(headers\.clone\(\)\)(?P<tail>.*?)\.build\(\)", re.S
)
PROXY_CLIENT = re.compile(
    r"let proxy_client = update_client_builder\(headers\)(?P<tail>.*?)\.build\(\)", re.S
)
SHARED_BUILDER = re.compile(
    r"fn update_client_builder\(headers: HeaderMap\) -> ClientBuilder \{(?P<body>.*?)\n\}\n", re.S
)


class UpdateCheckerProxyTest(unittest.TestCase):
    def test_the_update_client_is_built_without_the_system_proxy(self) -> None:
        source = UPDATE.read_text(encoding="utf-8")
        new = NEW_BODY.search(source)
        self.assertIsNotNone(new, "UpdateChecker::new() is missing from update.rs")
        builder = DIRECT_CLIENT.search(new.group("body"))
        self.assertIsNotNone(builder, "UpdateChecker::new() no longer builds its direct client")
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

    def test_the_second_client_keeps_the_ambient_proxy(self) -> None:
        source = UPDATE.read_text(encoding="utf-8")
        new = NEW_BODY.search(source)
        self.assertIsNotNone(new)
        fallback = PROXY_CLIENT.search(new.group("body"))
        self.assertIsNotNone(
            fallback,
            "UpdateChecker::new() no longer builds the proxy fallback client",
        )
        self.assertNotIn(
            ".no_proxy()",
            fallback.group("tail"),
            "the fallback client must keep the proxy the machine exports",
        )

    def test_the_shared_builder_keeps_the_timeouts_and_redirect_policy(self) -> None:
        source = UPDATE.read_text(encoding="utf-8")
        shared = SHARED_BUILDER.search(source)
        self.assertIsNotNone(shared, "update_client_builder is missing from update.rs")
        body = shared.group("body")
        for anchor in (
            ".connect_timeout(UPDATE_CONNECT_TIMEOUT)",
            ".timeout(UPDATE_REQUEST_TIMEOUT)",
            "approved_update_url(attempt.url())",
        ):
            self.assertIn(anchor, body)
        self.assertIn("const UPDATE_CONNECT_TIMEOUT: Duration = Duration::from_secs(5);", source)
        self.assertIn("const UPDATE_REQUEST_TIMEOUT: Duration = Duration::from_secs(10);", source)

    def test_a_failed_direct_check_falls_back_to_the_ambient_proxy(self) -> None:
        source = UPDATE.read_text(encoding="utf-8")
        check = re.search(r"async fn check_manifest\(.*?\n    \}\n", source, re.S)
        self.assertIsNotNone(check, "check_manifest is missing from update.rs")
        body = check.group(0)
        self.assertIn("fetch_manifest(&self.client, &self.endpoint)", body)
        self.assertRegex(body, r"fetch_bounded\(\s*&self\.proxy_client,")
        self.assertIn("Err(_) => return Err(direct)", body)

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
        self.assertIn("error.is_connect() || error.is_timeout() || error.is_body()", body)
        self.assertGreaterEqual(
            body.count("fetch_bounded("),
            2,
            "a failed TLS handshake to the distribution edge should get one more attempt",
        )


class AndroidUpdateManifestTest(unittest.TestCase):
    """The Android updater validates the manifest's package URL itself before
    handing it to the shared downloader.

    Since the release workflow writes `--mirror-base` pointing at the GitHub
    release assets, a validator that only accepts the self-hosted
    `dl.903333.xyz/files/` address turns every newer manifest into
    `UPDATE_CHECK_FAILED` -- the user only ever sees "the update check failed".
    """

    def test_android_accepts_the_release_mirror_url_the_workflow_writes(self) -> None:
        source = ANDROID_MAINTENANCE.read_text(encoding="utf-8")
        prefix = re.search(
            r'RELEASE_MIRROR_PREFIX\s*=\s*"([^"]+)"',
            source,
        )
        self.assertIsNotNone(prefix, "RELEASE_MIRROR_PREFIX is missing from AndroidMaintenance.kt")
        mirror = prefix.group(1)
        self.assertEqual(
            "https://github.com/skykov/gate-dist/releases/download/",
            mirror,
        )
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn(
            mirror + "v${GATE_VERSION#v}",
            workflow,
            "the workflow no longer builds mirror URLs the Android updater accepts",
        )
        self.assertIn(
            '"$RELEASE_DOWNLOAD_PREFIX$name"',
            source,
            "the self-hosted URL must keep working for older manifests",
        )
        self.assertIn(
            '"$RELEASE_MIRROR_PREFIX" + "v$version/$name"',
            source,
            "the Android validator no longer accepts the pinned release mirror URL",
        )
        self.assertIn(
            "downloadUrl !in expectedUrls",
            source,
            "parseUpdateResult must compare the URL against every accepted form",
        )


if __name__ == "__main__":
    unittest.main()
