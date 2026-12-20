import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/screens/home_screen.dart';
import 'package:gate/state/app_controller.dart';
import 'package:gate/state/network_quality_controller.dart';

import 'app_test.dart' show FakeEngineClient;
import 'ui_workflow_test.dart' show workflowHost;

class _LatencyHarness {
  _LatencyHarness() {
    quality = NetworkQualityController(
      _engine,
      now: () => clock,
      autoTick: false,
    );
    app = AppController(_engine, qualityController: quality)
      ..localePreference = LocalePreference.english;
  }
  final FakeEngineClient _engine = FakeEngineClient();
  DateTime clock = DateTime.utc(2026, 12, 20, 2);
  late final NetworkQualityController quality;
  late final AppController app;

  Future<void> start(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'onboarding_complete': true,
      'update_checks_enabled': false,
    });
    await app.initialize();
    addTearDown(app.dispose);
  }

  /// Publishes one quality snapshot a second after the last, the way the
  /// engine's samples arrive.
  void publish(int? milliseconds) {
    clock = clock.add(const Duration(seconds: 1));
    app.networkQuality = NetworkQualitySnapshot(
      sampledAt: clock,
      connectionInstanceId: 'latency-test',
      metrics: NetworkConnectionMetrics(
        latestRttMilliseconds: milliseconds,
        latestRttAvailability: milliseconds == null
            ? MetricAvailability.unknown
            : MetricAvailability.available,
      ),
    );
  }
}

void main() {
  testWidgets(
    'desktop Home names the round-trip time and follows the latest sample',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      try {
        final harness = _LatencyHarness();
        await harness.start(tester);
        await tester.pumpWidget(
          workflowHost(
            harness.app,
            home: HomeScreen(controller: harness.app),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Round-trip time'), findsOneWidget);
        expect(find.text('42 ms'), findsNothing);

        harness.publish(42);
        await tester.pump();
        expect(find.text('42 ms'), findsOneWidget);

        harness.publish(null);
        await tester.pump();
        expect(find.text('42 ms'), findsNothing);
        expect(find.text('Round-trip time'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('phone Home appends a latency only when one is measured', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 860);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    try {
      final harness = _LatencyHarness();
      await harness.start(tester);
      harness.app.snapshot = EngineSnapshot(
        phase: ConnectionPhase.connected,
        connectedAt: DateTime.now().subtract(const Duration(minutes: 2)),
        transport: 'HTTP/3',
        addressFamily: 'IPv4',
        killSwitchState: 'active',
        exit: const ExitInfo(country: 'Singapore'),
      );
      await tester.pumpWidget(
        workflowHost(harness.app, home: HomeScreen(controller: harness.app)),
      );
      await tester.pumpAndSettle();

      expect(find.text('42 ms'), findsNothing);
      expect(find.text('Round-trip time'), findsNothing);

      harness.publish(42);
      await tester.pump();
      expect(find.text('42 ms'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
