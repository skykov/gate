import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate/core/gate_theme.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/models/diagnostics_models.dart';
import 'package:gate/screens/diagnostics_screen.dart';
import 'package:gate/screens/settings_screen.dart';
import 'package:gate/screens/shell_screen.dart';
import 'package:gate/state/app_controller.dart';

import 'quality_test_support.dart';

void main() {
  Widget shell(AppController app) => MaterialApp(
    theme: GateTheme.light(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: child!,
    ),
    home: ShellScreen(controller: app),
  );

  for (final (name, size) in [
    ('desktop', const Size(1280, 900)),
    ('phone', const Size(390, 844)),
  ]) {
    testWidgets(
      'failed connection opens Diagnostics in Settings with a Standard run: $name',
      (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final engine = QualityEngineStub();
        final app = qualityApp(engine, state: 'disconnected');
        addTearDown(app.dispose);
        app.profileIdentityStates = {
          app.activeProfileId: ProfileIdentityState.ready,
        };
        // A connection failure reaches the banner through the snapshot, which
        // is what marks the message as belonging to the connection.
        app.snapshot = const EngineSnapshot(
          phase: ConnectionPhase.error,
          errorCode: 'ALL_TRANSPORTS_FAILED',
        );
        await tester.pumpWidget(shell(app));
        await tester.pumpAndSettle();

        expect(find.text(app.strings.get('error_generic')), findsNothing);
        final action = find.byKey(const ValueKey('home-error-diagnostics'));
        expect(action, findsOneWidget);
        expect(
          find.descendant(
            of: action,
            matching: find.text(app.strings.get('diag_start')),
          ),
          findsOneWidget,
        );
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        await tester.tap(action);
        await tester.pumpAndSettle();

        expect(app.section, AppSection.settings);
        expect(find.byType(DiagnosticsScreen), findsOneWidget);
        expect(engine.modes, [DiagnosticMode.standard]);

        // Back returns to the Settings list rather than leaving the section.
        await tester.tap(
          find.widgetWithText(TextButton, app.strings.get('back')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DiagnosticsScreen), findsNothing);
        expect(find.byType(SettingsScreen), findsOneWidget);
        expect(app.section, AppSection.settings);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('errors from other operations get no Diagnostics action', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final engine = QualityEngineStub();
    final app = qualityApp(engine, state: 'disconnected');
    addTearDown(app.dispose);
    app.lastError = 'Saved accounts were reset.';
    await tester.pumpWidget(shell(app));
    await tester.pumpAndSettle();
    expect(find.text('Saved accounts were reset.'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-error-diagnostics')), findsNothing);
    expect(engine.modes, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('another operation keeps its own title on a failed connection', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final engine = QualityEngineStub();
    final app = qualityApp(engine, state: 'disconnected');
    addTearDown(app.dispose);
    app.snapshot = const EngineSnapshot(
      phase: ConnectionPhase.error,
      errorCode: 'ALL_TRANSPORTS_FAILED',
    );
    app.lastError = 'Saved accounts were reset.';
    await tester.pumpWidget(shell(app));
    await tester.pumpAndSettle();
    expect(find.text('Saved accounts were reset.'), findsOneWidget);
    expect(find.text(app.strings.get('error_generic')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-error-diagnostics')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
