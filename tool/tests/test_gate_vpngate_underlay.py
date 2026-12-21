"""Guards the grace window a chained VPN Gate session gets when its underlay blips.

A chained exit runs its OpenVPN session inside the underlay network (WARP).
When that underlay briefly reports Reconnecting, the driver used to tear the
established session down at once, turning every short underlay re-path into a
full VPN Gate redial even though the exit server stayed online. While the
session is connected the driver now withholds packet admission and keeps the
tunnel for `UNDERLAY_RECONNECT_GRACE` seconds; returning to Connected resumes
the same session, a Failed underlay or an expired window still ends it.

Two details keep that window honest: the deadline is opened once (later
health reports and retry counters never extend it), and an in-protocol
CONNECTED event that arrives during the window holds the session instead of
tearing it down behind the grace window's back.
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
        self.event = self.source[self.source.index("async fn event(") :]
        self.workflow = WORKFLOW.read_text(encoding="utf-8")

    def test_a_connected_session_holds_through_an_underlay_reconnect(self) -> None:
        self.assertIn(CONSTANT, self.source)
        self.assertIn("let mut underlay_grace = UnderlayGrace::default();", self.drive)
        self.assertIn("_ if self.connected || underlay_grace.is_open() => {", self.drive)
        hold = self.drive.index("_ if self.connected || underlay_grace.is_open() => {")
        body = self.drive[hold : hold + 420]
        self.assertIn("if self.connected {", body)
        self.assertIn("underlay_grace.open(Instant::now());", body)
        self.assertIn("self.publish_connected();", body)
        self.assertIn("self.publish_connected();", self.drive)

    def test_the_grace_deadline_is_opened_once(self) -> None:
        self.assertIn("struct UnderlayGrace {", self.source)
        self.assertIn("deadline: Option<Instant>,", self.source)
        self.assertIn("if self.deadline.is_none() {", self.source)
        self.assertIn(
            "self.deadline = Some(now + UNDERLAY_RECONNECT_GRACE);",
            self.source,
        )
        self.assertEqual(self.drive.count("underlay_grace.open("), 1)
        self.assertIn("fn underlay_grace_keeps_its_first_deadline()", self.source)

    def test_the_old_immediate_teardown_is_gone(self) -> None:
        self.assertNotIn(
            "if !matches!(*self.underlay_health.borrow(), RuntimeHealth::Connected { .. }) {",
            self.drive,
        )

    def test_returning_to_connected_resumes_the_same_session(self) -> None:
        connected = self.drive.index("RuntimeHealth::Connected { .. } => {")
        body = self.drive[connected : connected + 260]
        self.assertIn("if self.connected {", body)
        self.assertIn("underlay_grace.close();", body)
        self.assertIn("self.publish_connected();", body)
        self.assertNotIn("transport_failed", body)

    def test_connected_during_grace_holds_instead_of_tearing_down(self) -> None:
        self.assertIn(
            "async fn event(&mut self, event: Event, underlay_held: bool)",
            self.event,
        )
        self.assertIn("let underlay_held = underlay_grace.is_open();", self.drive)
        self.assertIn("})?, underlay_held).await?", self.drive)
        guard = self.event.index("if underlay_held {")
        held = self.event[guard : guard + 900]
        self.assertIn("self.connected = true;", held)
        self.assertIn("self.publish_connected();", held)
        self.assertIn("return Ok(());", held)
        self.assertLess(
            guard,
            self.event.index("self.reconnecting();", guard),
            "the grace branch must return before the redial",
        )

    def test_the_timer_reads_a_copied_deadline(self) -> None:
        self.assertIn("let grace_deadline = underlay_grace.deadline();", self.drive)
        self.assertIn("match grace_deadline {", self.drive)
        self.assertNotIn("match underlay_grace.deadline() {", self.drive)

    def test_a_failed_underlay_and_an_expired_window_still_end_the_session(self) -> None:
        self.assertIn(
            "RuntimeHealth::Failed { .. } => return Err(GateFailure::Transport),",
            self.drive,
        )
        expiry = self.drive.index("Some(deadline) => tokio::time::sleep_until(deadline).await,")
        tail = self.drive[expiry : expiry + 520]
        self.assertIn("underlay_grace.close();", tail)
        self.assertIn("self.reconnecting();", tail)
        self.assertNotIn("if self.connected {", tail)
        self.assertIn("connection.shutdown().await;", tail)
        self.assertIn("transport_failed(self.generation).await;", tail)

    def test_the_guard_and_unit_test_run_in_the_pipeline(self) -> None:
        self.assertIn(
            "python3 -m unittest tool.tests.test_gate_vpngate_underlay",
            self.workflow,
        )
        self.assertIn(
            "cargo +1.97.1 test --locked --release -p gate-transport --lib vpngate::tests::underlay_grace",
            self.workflow,
        )


if __name__ == "__main__":
    unittest.main()
