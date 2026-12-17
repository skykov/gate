import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate/core/gate_theme.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/state/app_controller.dart';
import 'package:gate/widgets/profiles_status.dart';

import 'app_test.dart' show FakeEngineClient;

Widget _banner(AppController app) => MaterialApp(
  theme: GateTheme.light(),
  home: Scaffold(
    body: ListenableBuilder(
      listenable: app,
      builder: (context, _) =>
          profilesOperationBanner(app) ?? const SizedBox(),
    ),
  ),
);

void main() {
  testWidgets('a connection failure hides the notice the profiles stack', (
    tester,
  ) async {
    final app = AppController(FakeEngineClient());
    addTearDown(app.dispose);
    const notice = 'Copied the license key.';
    app.lastNotice = notice;
    await tester.pumpWidget(_banner(app));
    expect(find.text(app.strings.get('notice')), findsOneWidget);
    expect(find.text(notice), findsOneWidget);

    // The snapshot setter itself does not notify listeners.
    app.snapshot = const EngineSnapshot(
      phase: ConnectionPhase.error,
      errorCode: 'ALL_TRANSPORTS_FAILED',
    );
    await tester.pumpWidget(_banner(app));
    final message = app.lastError;
    expect(message, isNotNull);
    expect(find.text(message!), findsOneWidget);
    expect(find.text(notice), findsNothing);

    app.clearError();
    await tester.pump();
    expect(find.text(message), findsNothing);
    expect(find.text(notice), findsOneWidget);
  });
}
