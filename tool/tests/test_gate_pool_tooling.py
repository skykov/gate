"""Guards for the pool tooling we run on the origin host.

The scripts under ``tool/gate_pool`` never run in CI — they run as systemd units
on the host that serves the client. That is exactly why the pieces that the
client will judge have to be pinned here: the provenance label must match a
value the client accepts, the index must stay inside the size the client allows,
and the tooling must not reach for anyone else's repository.
"""

import importlib.util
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
        self.assertIn('["ip", "netns", "exec", target', self.probe)
        setup = (POOL / "setup_probe_ns.sh").read_text(encoding="utf-8")
        self.assertIn("iptables -I FORWARD 1", setup)

    def test_each_worker_namespace_gets_its_own_subnet(self):
        setup = (POOL / "setup_probe_ns.sh").read_text(encoding="utf-8")
        self.assertIn('ns="${1:-gateprobe}"', setup)
        self.assertIn('subnet="10.${octet}.0.0/24"', setup)
        self.assertIn('octet=$((200 + index))', setup)
        self.assertIn("veth_host=\"vp$index\"", setup)
        self.assertIn('ip link del "$veth_host"', setup)
        self.assertIn('grep -Fxq "$ns"', setup)

    def test_the_tooling_does_not_point_at_another_account(self):
        retired = "George" + "Xie2333"
        for name in ("pool_sync.py", "vpn_probe.py", "setup_probe_ns.sh", "README.md"):
            text = (POOL / name).read_text(encoding="utf-8")
            self.assertNotIn(retired, text, name)


class ProbeBatchTest(unittest.TestCase):
    def test_a_pass_sweeps_the_whole_listed_set(self):
        # The client shows a remote check as fresh for fifteen minutes, so the
        # sweep has to cover every node inside one timer slot, not a slice of it.
        spec = importlib.util.spec_from_file_location(
            'vpn_probe_under_test', POOL / 'vpn_probe.py'
        )
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        self.assertEqual(module.batch_size(99, 99), 99)
        self.assertEqual(module.batch_size(500, 500), module.MAX_SWEEP)
        self.assertEqual(module.EXTRA_NAMESPACES, ('gateprobe1', 'gateprobe2', 'gateprobe3'))
        source = (POOL / 'vpn_probe.py').read_text(encoding='utf-8')
        self.assertIn('ThreadPoolExecutor', source)
        # Parallel workers share one PID namespace: a broad pkill would kill
        # every other worker's in-flight tunnel. The word may only appear in
        # the comment that explains why it is gone.
        self.assertNotIn('"pkill"', source)
        self.assertNotIn('--limit 4', (POOL / 'README.md').read_text(encoding='utf-8'))
        service = (POOL / 'gate-pool-probe.service').read_text(encoding='utf-8')
        self.assertIn('TimeoutStartSec=1800', service)
        for namespace in ('gateprobe', 'gateprobe1', 'gateprobe2', 'gateprobe3'):
            self.assertIn(
                f'ExecStartPre=/opt/gate-pool/setup_probe_ns.sh {namespace}',
                service,
            )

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


class MirrorDispatchTest(unittest.TestCase):
    def test_dispatch_only_when_the_published_commit_has_no_mirror_tag(self):
        source = (POOL / 'mirror_dispatch.py').read_text(encoding='utf-8')
        self.assertIn('/srv/gate-dist/vpngate/pool/latest.json', source)
        self.assertIn('f"{API}/repos/{REPO}/git/ref/tags/pool-{commit}"', source)
        self.assertIn('if status == 200:', source)
        self.assertIn('if status != 404:', source)
        self.assertIn('actions/workflows/{WORKFLOW}/dispatches', source)
        self.assertIn('skykov/gate-pool', source)
        self.assertIn('gate-pool-mirror.token', source)

    def test_the_timer_runs_after_the_pool_sync(self):
        timer = (POOL / 'gate-pool-mirror.timer').read_text(encoding='utf-8')
        service = (POOL / 'gate-pool-mirror.service').read_text(encoding='utf-8')
        self.assertIn('OnCalendar=*:2/10', timer)
        self.assertIn('/usr/bin/python3 /opt/gate-pool/mirror_dispatch.py', service)


if __name__ == "__main__":
    unittest.main()
