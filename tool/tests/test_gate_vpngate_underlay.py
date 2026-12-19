"""Guards the grace window a chained VPN Gate session gets when its underlay blips.

A chained exit runs its OpenVPN session inside the underlay network (WARP).
When that underlay briefly reports Reconnecting, the driver used to tear the
established session down at once, turning every short underlay re-path into a
full VPN Gate redial even though the exit server stayed online. While the
session is connected the driver now withholds packet admission and keeps the
tunnel for `UNDERLAY_RECONNECT_GRACE` seconds; returning to Connected resumes
the same session, a Failed underlay or an expired window still ends it.
"""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
DRIVER = ROOT / "crates/gate-transport/src/vpngate.rs"
WORKFLOW = ROOT / ".github/workflows/gate-build.yml"
CONSTANT = (
    "const UNDERLAY_RECONNECT_GRACE: Duration = Duration::from_secs(12);"
)


class VpnGateUnderlayGraceTest(unittest.TestCase):
    def setUp(self) -> None:
        self.source = DRIVER.read_text(encoding="utf-8")
        self.drive = self.source[self.source.index("async fn drive(") :]
        self.drive = self.drive[: self.drive.index("async fn event(")]
        self.workflow = WORKFLOW.read_text(encoding="utf-8")

    def test_a_connected_session_holds_through_an_underlay_reconnect(self) -> None:
        self.assertIn(CONSTANT, self.source)
        self.assertIn("let mut underlay_grace: Option<Instant> = None;", self.drive)
        self.assertIn("_ if self.connected => {", self.drive)
        self.assertIn(
            "underlay_grace = Some(Instant::now() + UNDERLAY_RECONNECT_GRACE);",
            self.drive,
        )
        self.assertIn("self.publish_connected();", self.drive)

    def test_the_old_immediate_teardown_is_gone(self) -> None:
        self.assertNotIn(
            "if !matches!(*self.underlay_health.borrow(), RuntimeHealth::Connected { .. }) {",
            self.drive,
        )

    def test_returning_to_connected_resumes_the_same_session(self) -> None:
        connected = self.drive.index("RuntimeHealth::Connected { .. } => {")
        body = self.drive[connected : connected + 260]
        self.assertIn("if self.connected {", body)
        self.assertIn("underlay_grace = None;", body)
        self.assertIn("self.publish_connected();", body)
        self.assertNotIn("transport_failed", body)

    def test_a_failed_underlay_and_an_expired_window_still_end_the_session(self) -> None:
        self.assertIn(
            "RuntimeHealth::Failed { .. } => return Err(GateFailure::Transport),",
            self.drive,
        )
        expiry = self.drive.index("Some(deadline) => tokio::time::sleep_until(deadline).await,")
        tail = self.drive[expiry : expiry + 520]
        self.assertIn("underlay_grace = None;", tail)
        self.assertIn("self.reconnecting();", tail)
        self.assertIn("connection.shutdown().await;", tail)
        self.assertIn("transport_failed(self.generation).await;", tail)

    def test_the_guard_runs_in_the_pipeline(self) -> None:
        self.assertIn(
            "python3 -m unittest tool.tests.test_gate_vpngate_underlay",
            self.workflow,
        )


if __name__ == "__main__":
    unittest.main()
