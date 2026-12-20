"""Home session readouts show the latest round-trip time from quality samples."""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
HERO = ROOT / "apps" / "gate_gui" / "lib" / "widgets" / "home" / "home_hero.dart"
TEST = ROOT / "apps" / "gate_gui" / "test" / "home_latency_test.dart"
QUALITY = ROOT / "apps" / "gate_gui" / "lib" / "core" / "l10n" / "network_quality.dart"
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"


class HomeLatencyReadout(unittest.TestCase):
    def test_the_hero_reads_the_latest_available_round_trip(self) -> None:
        source = HERO.read_text(encoding="utf-8")
        self.assertIn("import '../../models/network_quality_models.dart';", source)
        self.assertIn("import '../listenable_selector.dart';", source)
        self.assertIn("_LatencyReading _latencyReading(AppController app) {", source)
        self.assertIn("final metrics = app.quality.latest?.metrics;", source)
        self.assertIn("availableMetric(", source)
        self.assertIn("metrics?.latestRttMilliseconds,", source)
        self.assertIn(
            "metrics?.latestRttAvailability ?? MetricAvailability.unknown,",
            source,
        )
        self.assertEqual(source.count("ListenableSelector<_LatencyReading>("), 2)
        self.assertEqual(
            source.count("listenables: [controller, controller.quality],"),
            2,
        )

    def test_desktop_keeps_the_metric_and_phone_shows_it_when_measured(self) -> None:
        source = HERO.read_text(encoding="utf-8")
        self.assertEqual(source.count("strings.get('nq_rtt')"), 2)
        self.assertIn("? const EmptyValue(label: '—')", source)
        self.assertIn(": reading('${latency.milliseconds} ms'),", source)
        self.assertIn(
            "if (milliseconds == null) return const SizedBox.shrink();",
            source,
        )
        self.assertIn("'$milliseconds ms',", source)

    def test_the_label_exists_in_the_quality_catalog(self) -> None:
        source = QUALITY.read_text(encoding="utf-8")
        self.assertIn("'nq_rtt': 'Round-trip time',", source)
        self.assertIn("'nq_rtt': '往返延迟',", source)

    def test_the_widget_test_covers_desktop_and_phone(self) -> None:
        source = TEST.read_text(encoding="utf-8")
        self.assertIn(
            "desktop Home names the round-trip time and follows the latest sample",
            source,
        )
        self.assertIn("phone Home appends a latency only when one is measured", source)
        self.assertIn("harness.publish(42);", source)
        self.assertIn("harness.publish(null);", source)
        self.assertIn("expect(find.text('42 ms'), findsOneWidget);", source)

    def test_ci_runs_the_test_and_the_guard(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn("test/home_latency_test.dart", workflow)
        self.assertIn("python3 -m unittest tool.tests.test_gate_home_latency", workflow)


if __name__ == "__main__":
    unittest.main()
