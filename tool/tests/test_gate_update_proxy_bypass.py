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
import urllib.parse

ROOT = pathlib.Path(__file__).resolve().parents[2]
UPDATE = ROOT / "crates/gate-core/src/update.rs"
VPNGATE_DOWNLOAD = ROOT / "crates/gate-core/src/vpngate/download.rs"
ANDROID_MAINTENANCE = (
    ROOT / "apps/gate_gui/android/app/src/main/kotlin/xyz/gate/vpn/AndroidMaintenance.kt"
)
DOWNLOADER = ROOT / "apps/gate_gui/lib/services/update_downloader.dart"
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
    """The manifest's download URL is validated in exactly one place: the
    shared Dart downloader that actually fetches the file.

    Android's check step used to compare the URL against a hard-coded host (and
    then a hard-coded mirror prefix), so every time the publisher moved the
    package URL the Android check failed with UPDATE_CHECK_FAILED while the
    desktop downloader kept working. `parseUpdateResult` now checks only the
    shape it needs itself -- an HTTPS URL ending in the declared APK name --
    and leaves the host policy to `UpdateDownloader.acceptsAsset`, whose tests
    run in CI.
    """

    def test_android_leaves_the_download_host_to_the_shared_downloader(self) -> None:
        source = ANDROID_MAINTENANCE.read_text(encoding="utf-8")
        for host_lock in (
            "RELEASE_MIRROR_PREFIX",
            "RELEASE_DOWNLOAD_PREFIX",
            "RELEASE_URL_PREFIX",
            "expectedUrls",
            "github.com/skykov/gate-dist",
            "dl.903333.xyz/files",
        ):
            self.assertNotIn(
                host_lock,
                source,
                "AndroidMaintenance.kt must not pin a download host or mirror",
            )
        self.assertIn('private const val HTTPS_PREFIX = "https://"', source)
        for shape in (
            "name != expectedName",
            'downloadUrl.length !in 1..512',
            "!downloadUrl.startsWith(HTTPS_PREFIX)",
            '!downloadUrl.endsWith("/$name")',
        ):
            self.assertIn(
                shape,
                source,
                "parseUpdateResult must keep checking the download URL shape",
            )

        downloader = DOWNLOADER.read_text(encoding="utf-8")
        for anchor in (
            "'dl.903333.xyz'",
            "segments.length == 2",
            "segments[0] == 'files'",
            "segments[1] == package.name",
            "uri.host.toLowerCase() == 'github.com'",
            "segments.length == 6",
            "segments[2] == 'releases'",
            "segments[5] == package.name",
        ):
            self.assertIn(
                anchor,
                downloader,
                "the shared downloader must keep the single URL policy",
            )

        workflow = WORKFLOW.read_text(encoding="utf-8")
        match = re.search(r'--mirror-base "\$\{GATE_MIRROR_BASE:-([^"]+)\}"', workflow)
        self.assertIsNotNone(match, "the workflow no longer sets --mirror-base")
        template = match.group(1).replace("${GATE_VERSION#v}", "1.0.60")
        sample_name = "gate-1.0.60-android-arm64-v8a.apk"
        parsed = urllib.parse.urlparse(f"{template}/{sample_name}")
        segments = [part for part in parsed.path.split("/") if part]
        self.assertEqual("github.com", parsed.hostname)
        self.assertEqual(6, len(segments))
        self.assertEqual("releases", segments[2])
        self.assertEqual(sample_name, segments[5])
        self.assertIn(
            "test/update_downloader_test.dart",
            workflow,
            "the Flutter run must keep covering the single URL policy",
        )


if __name__ == "__main__":
    unittest.main()
