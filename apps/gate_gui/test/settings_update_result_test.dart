import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/services/engine_client.dart';
import 'package:gate/state/app_controller.dart';

import 'ui_workflow_test.dart' show WorkflowEngine, pumpWorkflow;

void main() {
  Finder inlineResult() => find.byKey(const ValueKey('update-check-result'));

  Future<void> tapCheckNow(WidgetTester tester, AppController app) async {
    final button = find.widgetWithText(
      OutlinedButton,
      app.strings.get('check_now'),
    );
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Check now reports an up-to-date outcome inside the update card',
    (tester) async {
      final app = await pumpWorkflow(
        tester,
        WorkflowEngine(),
        section: AppSection.settings,
      );
      final upToDate = app.strings.get('already_latest');
      expect(inlineResult(), findsNothing);
      expect(find.text(upToDate), findsNothing);

      await tapCheckNow(tester, app);

      expect(inlineResult(), findsOneWidget);
      expect(
        find.descendant(of: inlineResult(), matching: find.text(upToDate)),
        findsOneWidget,
      );
      // One message, in the card; the page-level notice stays out of the way.
      expect(find.text(upToDate), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Check now names an available release inside the update card',
    (tester) async {
      final engine = WorkflowEngine()
        ..updateCheckResult = const UpdateCheckResult(
          available: true,
          version: 'v0.4.1',
          releaseUrl: 'https://github.com/skykov/gate/releases/tag/v0.4.1',
        );
      final app = await pumpWorkflow(
        tester,
        engine,
        section: AppSection.settings,
      );

      await tapCheckNow(tester, app);

      expect(inlineResult(), findsOneWidget);
      final expected = '${app.strings.get('update_available')} v0.4.1';
      expect(
        find.descendant(of: inlineResult(), matching: find.text(expected)),
        findsOneWidget,
      );
      expect(find.text('v0.4.1'), findsOneWidget);
      expect(find.text(expected), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a failed check clears the earlier inline result and shows the error',
    (tester) async {
      final engine = WorkflowEngine();
      final app = await pumpWorkflow(
        tester,
        engine,
        section: AppSection.settings,
      );

      await tapCheckNow(tester, app);
      expect(inlineResult(), findsOneWidget);

      engine.updateCheckError = const EngineException(
        'UPDATE_CHECK_NETWORK',
        'timed out',
      );
      await tapCheckNow(tester, app);

      expect(inlineResult(), findsNothing);
      expect(find.text(app.strings.get('already_latest')), findsNothing);
      expect(
        find.text(app.strings.get('update_check_network')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'dismissing the notice also drops the inline check result',
    (tester) async {
      final app = await pumpWorkflow(
        tester,
        WorkflowEngine(),
        section: AppSection.settings,
      );

      await tapCheckNow(tester, app);
      expect(inlineResult(), findsOneWidget);

      app.clearNotice();
      await tester.pumpAndSettle();

      expect(inlineResult(), findsNothing);
      expect(
        find.text(app.strings.get('already_latest')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
