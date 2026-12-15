"""The VPN Gate pool the client reads must be the one this project publishes.

The pool used to come from another account's mirror. That is a runtime
dependency on somebody else's repository, so it is now pinned to our own origin
and our own mirror. This guard keeps a future edit from quietly pointing the
client back at a source we do not control.
"""
import pathlib
import re
import unittest

SOURCE = pathlib.Path("crates/gate-core/src/vpngate/download.rs")
TRANSFER = pathlib.Path("crates/gate-core/src/vpngate/transfer.rs")
ORIGIN = "https://dl.903333.xyz/vpngate/"
MIRROR = "skykov/gate-pool"


class PoolOriginTest(unittest.TestCase):
    def setUp(self):
        self.text = SOURCE.read_text(encoding="utf-8")

    def constant(self, name):
        match = re.search(r'pub const %s: &str = "([^"]+)"' % name, self.text)
        self.assertIsNotNone(match, "%s is not declared as a string constant" % name)
        return match.group(1)

    def test_the_index_comes_from_our_own_origin(self):
        self.assertEqual(self.constant("RAW_URL"), ORIGIN + "pool/latest.json")

    def test_the_pinned_tree_hangs_off_the_same_origin(self):
        self.assertEqual(self.constant("ORIGIN"), ORIGIN)

    def test_the_fallback_mirror_is_our_repository(self):
        self.assertEqual(self.constant("MIRROR_REPO"), MIRROR)
        self.assertEqual(self.constant("CDN_PATH"), "/gh/%s@latest/pool/latest.json" % MIRROR)

    def test_no_foreign_pool_host_survives_in_the_reader(self):
        # The retired mirror is only allowed in the legacy-cache recogniser,
        # which must still forget a cache fetched from it.
        legacy = self.text.split("fn legacy_cache_url")[1].split("\n}")[0]
        rest = self.text.replace(legacy, "")
        self.assertNotIn("vpngate-list-mirror", rest)
        self.assertNotIn("raw.githubusercontent.com/GeorgeXie2333", rest)

    def test_requests_identify_themselves(self):
        self.assertIn(".user_agent(USER_AGENT)", self.text)

    def test_a_pinned_read_uses_the_mirror_tag(self):
        # The digest the index names is the origin's own snapshot id, not a git
        # commit, so a raw-host path can never serve it. The mirror tags each
        # state it copies and jsdelivr resolves that tag, which is the only way a
        # pinned read survives the origin being unreachable.
        prefix = self.constant("TAG_PREFIX")
        self.assertEqual(prefix, "pool-")
        self.assertIn("reference.strip_prefix(TAG_PREFIX)", self.text)
        transfer = TRANSFER.read_text(encoding="utf-8")
        self.assertIn("@{TAG_PREFIX}{sha}/{path}", transfer)
        self.assertNotIn("raw.githubusercontent.com", transfer)


if __name__ == "__main__":
    unittest.main()
