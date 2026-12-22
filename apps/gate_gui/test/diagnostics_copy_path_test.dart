import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate/core/gate_theme.dart';
import 'package:gate/state/app_controller.dart';
import 'package:gate/widgets/diagnostics/diagnostic_export_panel.dart';

import 'app_test.dart' show FakeEngineClient;

void main() {
  testWidgets('the saved bundle path is one tap away from the clipboard', (
    tester,
  ) async {
    final copies = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final arguments = call.arguments as Map<Object?, Object?>;
        copies.add(arguments['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final app = AppController(FakeEngineClient());
    addTearDown(app.dispose);
    const path = r'C:\Users\demo\AppData\Local\Temp\gate-diagnostics.zip';
    app.diagnostics.lastExportPath = path;
    await tester.pumpWidget(
      MaterialApp(
        theme: GateTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: DiagnosticExportPanel(controller: app),
          ),
        ),
      ),
    );
    final copy = find.byKey(const ValueKey('diagnostics-copy-path'));
    expect(copy, findsOneWidget);
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(copies, <String>[path]);
    expect(find.text(app.strings.get('path_copied')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
