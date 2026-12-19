import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate/core/app_strings.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/services/desktop_engine_transport.dart';
import 'package:gate/services/engine_client.dart';
import 'package:gate/state/diagnostics_controller.dart';
import 'package:gate/widgets/external_link.dart';
import 'diagnostics_controller_test.dart' show DiagnosticsEngineStub;

class ExportFailureEngine extends DiagnosticsEngineStub {
  Object? failure;
  @override
  Future<String?> exportDiagnostics({String? diagnosticSessionId}) async {
    final error = failure;
    if (error != null) throw error;
    return null;
  }
}

void main() {
  testWidgets(
    'native destination errors use the EngineException contract; cancel remains null',
    (tester) async {
      const channel = MethodChannel('xyz.gate.vpn/engine');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'selectDiagnosticsDestination');
        throw PlatformException(
          code: 'DIAGNOSTICS_DESTINATION_FAILED',
          message: 'private platform details',
        );
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final transport = DesktopEngineTransport();
      addTearDown(transport.dispose);
      await expectLater(
        transport.selectDiagnosticsDestination(),
        throwsA(
          isA<EngineException>().having(
            (error) => error.code,
            'code',
            'DIAGNOSTICS_DESTINATION_FAILED',
          ),
        ),
      );
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      expect(await transport.selectDiagnosticsDestination(), isNull);
    },
  );

  testWidgets(
    'every export failure leaves localized feedback and releases busy state',
    (tester) async {
      final engine = ExportFailureEngine();
      final controller = DiagnosticsController(engine);
      final strings = AppStrings(LocalePreference.english);
      controller.resolveStrings = () => strings;
      addTearDown(controller.dispose);
      // Localized title and remedy the banner must show for each native code.
      const expected = <String, List<String>>{
        'DIAGNOSTICS_DESTINATION_FAILED': [
          'diag_fail_DIAGNOSTICS_DESTINATION_FAILED',
          'diag_fix_export_bundle',
        ],
        'DIAGNOSTICS_IN_PROGRESS': [
          'diag_fail_DIAGNOSTICS_IN_PROGRESS',
          'diag_fix_retry',
        ],
        'DIAGNOSTICS_SESSION_MISMATCH': [
          'diag_fail_DIAGNOSTIC_SESSION_MISMATCH',
          'diag_fix_none',
        ],
      };
      for (final error in <Object>[
        PlatformException(
          code: 'DIAGNOSTICS_DESTINATION_FAILED',
          message: 'private path',
        ),
        const EngineException('DIAGNOSTICS_DESTINATION_FAILED', 'private path'),
        const EngineException('DIAGNOSTICS_IN_PROGRESS', 'private path'),
        const EngineException('DIAGNOSTICS_SESSION_MISMATCH', 'private path'),
        const FormatException('private path'),
      ]) {
        engine.failure = error;
        expect(await controller.export(), isNull);
        expect(controller.exporting, isFalse);
        expect(controller.lastError, isNotNull);
        expect(controller.lastError, isNot(contains('private')));
        final texts = error is EngineException ? expected[error.code] : null;
        if (texts != null) {
          expect(
            controller.lastError,
            '${strings.get(texts[0])}\n${strings.get(texts[1])}',
          );
        }
      }
      engine.failure = null;
      expect(await controller.export(), isNull);
      expect(controller.exporting, isFalse);
      expect(controller.lastError, isNull);
    },
  );

  for (final outcome in ['success', 'false', 'exception', 'disposed']) {
    testWidgets('external link feedback handles $outcome', (tester) async {
      final strings = AppStrings(LocalePreference.english);
      final delayed = Completer<bool>();
      Future<bool>? operation;
      Uri? requested;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  operation = openExternalLink(
                    context,
                    strings,
                    'https://example.invalid/release',
                    launcher: (uri) async {
                      requested = uri;
                      if (outcome == 'disposed') return delayed.future;
                      if (outcome == 'exception') {
                        throw PlatformException(
                          code: 'OPEN_FAILED',
                          message: 'private path',
                        );
                      }
                      return outcome == 'success';
                    },
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      if (outcome == 'disposed') {
        await tester.pumpWidget(const SizedBox());
        delayed.complete(false);
      }
      expect(await operation, outcome == 'success');
      await tester.pumpAndSettle();
      expect(requested.toString(), 'https://example.invalid/release');
      expect(
        find.text(strings.get('zero_trust_browser_failed')),
        outcome == 'false' || outcome == 'exception'
            ? findsOneWidget
            : findsNothing,
      );
      expect(find.textContaining('private'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
