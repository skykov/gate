import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate/core/gate_theme.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/models/diagnostics_models.dart';
import 'package:gate/screens/diagnostics_screen.dart';
import 'package:gate/state/app_controller.dart';

import 'diagnostics_controller_test.dart' show DiagnosticsEngineStub;

Widget _host(Widget home) => MaterialApp(
  theme: GateTheme.light(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: true),
    child: child!,
  ),
  home: Scaffold(body: home),
);

DiagnosticSession _completed(List<DiagnosticFinding> findings) =>
    DiagnosticSession(
      sessionId: 'conclusion-session',
      state: DiagnosticSessionState.completed,
      startedAt: DateTime.utc(2026, 9, 2, 12),
      completedAt: DateTime.utc(2026, 9, 2, 12, 0, 12),
      mode: DiagnosticMode.standard,
      progressPercent: 100,
      findings: findings,
      summary: DiagnosticSummary(
        passed: findings
            .where((finding) => finding.status == DiagnosticCheckStatus.passed)
            .length,
        failed: findings
            .where((finding) => finding.status == DiagnosticCheckStatus.failed)
            .length,
        skipped: findings
            .where((finding) => finding.status == DiagnosticCheckStatus.skipped)
            .length,
      ),
    );

const _passed = [
  DiagnosticFinding(
    checkId: 'engine.control_channel',
    category: DiagnosticCategory.localComponent,
    status: DiagnosticCheckStatus.passed,
  ),
  DiagnosticFinding(
    checkId: 'engine.configuration',
    category: DiagnosticCategory.localComponent,
    status: DiagnosticCheckStatus.passed,
  ),
];

DiagnosticFinding _skipped(String checkId) => DiagnosticFinding(
  checkId: checkId,
  category: DiagnosticCategory.transport,
  status: DiagnosticCheckStatus.skipped,
);

Future<AppController> _diagnostics(
  WidgetTester tester,
  DiagnosticSession session,
) async {
  await tester.binding.setSurfaceSize(const Size(390, 1800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final app = AppController(DiagnosticsEngineStub()..recovered = session)
    ..localePreference = LocalePreference.english;
  addTearDown(app.dispose);
  await tester.pumpWidget(_host(DiagnosticsScreen(controller: app)));
  await tester.pumpAndSettle();
  return app;
}

void main() {
  testWidgets('a run that skipped nearly everything is not called clean', (
    tester,
  ) async {
    final app = await _diagnostics(
      tester,
      _completed([
        ..._passed,
        _skipped('transport.h3_connect'),
        _skipped('transport.h2_connect'),
        _skipped('dns.direct_encrypted_reachability'),
      ]),
    );
    final s = app.strings;
    expect(
      find.text(
        s.get('diag_conclusion_skipped').replaceAll('{count}', '3'),
      ),
      findsOneWidget,
    );
    expect(find.text(s.get('diag_conclusion_clear')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a clean run with a couple of skips still reads as clear', (
    tester,
  ) async {
    final app = await _diagnostics(
      tester,
      _completed([
        ..._passed,
        _skipped('transport.h3_connect'),
        _skipped('dns.direct_encrypted_reachability'),
      ]),
    );
    final s = app.strings;
    expect(find.text(s.get('diag_conclusion_clear')), findsOneWidget);
    expect(find.textContaining('diag_conclusion_skipped'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
