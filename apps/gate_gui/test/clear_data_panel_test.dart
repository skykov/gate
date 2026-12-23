import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate/core/gate_theme.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/state/app_controller.dart';
import 'package:gate/widgets/clear_data_panel.dart';

import 'app_test.dart' show FakeEngineClient;

void main() {
  testWidgets(
    'stale clear confirmation shows update-install reason instead of old error',
    (tester) async {
      final engine = FakeEngineClient();
      final app = AppController(engine)..lastError = 'stale clear failure';
      addTearDown(app.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: GateTheme.light(),
          home: Scaffold(
            body: ClearDataPanel(controller: app),
          ),
        ),
      );
      await tester.tap(find.widgetWithText(OutlinedButton, 'Clear all data'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Clear all data'), findsOneWidget);

      app.updatePhase = UpdateOperationPhase.installing;
      await tester.tap(find.widgetWithText(FilledButton, 'Clear all data'));
      await tester.pumpAndSettle();

      expect(
        find.text(app.strings.get('diag_fail_UPDATE_INSTALL_IN_PROGRESS')),
        findsOneWidget,
      );
      expect(find.text('stale clear failure'), findsNothing);
      expect(app.lastError, 'stale clear failure');
    },
  );

  testWidgets('cancelling clear confirmation does not show a failure', (
    tester,
  ) async {
    final app = AppController(FakeEngineClient());
    addTearDown(app.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: GateTheme.light(),
        home: Scaffold(
          body: ClearDataPanel(controller: app),
        ),
      ),
    );
    await tester.tap(find.widgetWithText(OutlinedButton, 'Clear all data'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(find.text(app.strings.get('operation_failed')), findsNothing);
  });
}
