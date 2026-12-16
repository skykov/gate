"""Guards for the pool tooling we run on the origin host.

The scripts under ``tool/gate_pool`` never run in CI — they run as systemd units
on the host that serves the client. That is exactly why the pieces that the
client will judge have to be pinned here: the provenance label must match a
value the client accepts, the index must stay inside the size the client allows,
and the tooling must not reach for anyone else's repository.
"""

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
POOL = ROOT / "tool" / "gate_pool"


class PoolToolingTest(unittest.TestCase):
    def setUp(self):
        self.sync = (POOL / "pool_sync.py").read_text(encoding="utf-8")
        self.probe = (POOL / "vpn_probe.py").read_text(encoding="utf-8")

    def test_the_provenance_label_is_one_the_client_accepts(self):
        # crates/gate-core/src/vpngate/probe.rs compares probe_source against
        # SCHEDULED_SOURCE, so the two spellings have to agree.
        probe_rs = (ROOT / "crates" / "gate-core" / "src" / "vpngate" / "probe.rs").read_text(
            encoding="utf-8"
        )
        self.assertIn('SCHEDULED_SOURCE: &str = "render_warp"', probe_rs)
        self.assertIn('"render_warp"', self.probe)

    def test_the_index_lists_only_the_two_documents_the_client_downloads(self):
        # Listing every configuration would blow through MAX_DIRECTORY_BYTES
        # (16 MiB) long before the pool is full.
        self.assertIn('"pool/servers.json"', self.sync)
        self.assertIn('"pool/countries.json"', self.sync)
        self.assertNotIn('"files": configs', self.sync)

    def test_probe_results_are_only_attached_to_the_configuration_they_measured(self):
        self.assertIn("def attach_vpn_probes(", self.sync)
        self.assertIn('record.get("config_sha256")', self.sync)
        self.assertIn('record.get("protocol")', self.sync)

    def test_the_probe_never_runs_in_the_host_network_namespace(self):
        # Every command that touches the network is wrapped, so an OpenVPN run
        # cannot install routes on the host.
        self.assertIn('["ip", "netns", "exec", NAMESPACE', self.probe)
        setup = (POOL / "setup_probe_ns.sh").read_text(encoding="utf-8")
        self.assertIn("iptables -I FORWARD 1", setup)

    def test_the_tooling_does_not_point_at_another_account(self):
        retired = "George" + "Xie2333"
        for name in ("pool_sync.py", "vpn_probe.py", "setup_probe_ns.sh", "README.md"):
            text = (POOL / name).read_text(encoding="utf-8")
            self.assertNotIn(retired, text, name)


if __name__ == "__main__":
    unittest.main()

class ProbeBatchTest(unittest.TestCase):
    def test_the_batch_grows_while_the_pool_is_uncoloured(self):
        source = (ROOT / 'tool' / 'gate_pool' / 'vpn_probe.py').read_text(encoding='utf-8')
        body = source.split('def batch_size(', 1)[1].split('\ndef ', 1)[0]
        self.assertIn('remaining > 200', body)
        self.assertIn('return 24', body)
        self.assertIn('return 16', body)
        self.assertIn('return 8', body)
        self.assertNotIn('--limit 4', (ROOT / 'tool' / 'gate_pool' / 'README.md').read_text(encoding='utf-8'))
        service = (ROOT / 'tool' / 'gate_pool' / 'gate-pool-probe.service').read_text(encoding='utf-8')
        self.assertIn('TimeoutStartSec=1200', service)

class RetentionTest(unittest.TestCase):
    def test_unproven_nodes_are_dropped_long_before_proven_ones(self):
        source = (ROOT / 'tool' / 'gate_pool' / 'pool_sync.py').read_text(encoding='utf-8')
        self.assertIn('RETENTION_DAYS = 2', source)
        self.assertIn('UNPROVEN_RETENTION_HOURS = 6', source)
        body = source.split('UNPROVEN_RETENTION_HOURS * 3600', 1)[1]
        self.assertIn('probe.get("status") != "verified"', body)
        self.assertIn('gone_since < unproven', body)

class PinnedConfigCacheTest(unittest.TestCase):
    def test_a_pinned_config_is_served_as_immutable(self):
        source = (ROOT / 'tool' / 'gate_pool' / 'serve.py').read_text(encoding='utf-8')
        self.assertIn('def _is_pinned_pool_config', source)
        self.assertIn('return self._is_pinned_pool_config(path)', source)
        body = source.split('def _is_pinned_pool_config', 1)[1]
        self.assertIn('any(ch not in "0123456789abcdef" for ch in commit)', body)
        self.assertIn('(pool, configs) != ("pool", "configs")', body)

