import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate/core/gate_theme.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/screens/backup_screen.dart';
import 'package:gate/services/engine_client.dart';
import 'package:gate/state/app_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_test.dart' show FakeEngineClient;
import 'diagnostics_controller_test.dart' show DiagnosticsEngineStub;

class _BackupEngine extends DiagnosticsEngineStub implements BackupClient {
  String? exportPath;
  BackupPreview? importPreview;
  Object? importError;
  String? importSecret;
  int exportCalls = 0;
  int importCalls = 0;
  int restoreCalls = 0;
  int discardCalls = 0;
  String? restoreNotice;
  final List<String?> exportPasswords = <String?>[];
  final List<String?> importPasswords = <String?>[];

  @override
  Future<String?> exportBackup({String? password}) async {
    exportCalls += 1;
    exportPasswords.add(password);
    return exportPath;
  }

  @override
  Future<BackupPreview?> importBackup({String? password}) async {
    importCalls += 1;
    importPasswords.add(password);
    final error = importError;
    if (error != null) throw error;
    final secret = importSecret;
    if (secret != null) {
      if (password == null) {
        throw const EngineException(
          'BACKUP_PASSWORD_REQUIRED',
          'The backup is protected by a password.',
        );
      }
      if (password != secret) {
        throw const EngineException(
          'BACKUP_PASSWORD_WRONG',
          'The backup password is wrong.',
        );
      }
    }
    return importPreview;
  }

  @override
  Future<BackupPreview> restoreBackup() async {
    restoreCalls += 1;
    return const BackupPreview(configFiles: 1, policyFiles: 1, identities: 1);
  }

  @override
  Future<void> discardBackup() async {
    discardCalls += 1;
  }

  @override
  Future<String?> takeBackupRestoreResult() async => restoreNotice;
}

class _StartupBackupEngine extends FakeEngineClient implements BackupClient {
  String? restoreResult;
  int takeRestoreCalls = 0;

  @override
  Future<String?> exportBackup({String? password}) async => null;

  @override
  Future<BackupPreview?> importBackup({String? password}) async => null;

  @override
  Future<BackupPreview> restoreBackup() async =>
      const BackupPreview(configFiles: 1, policyFiles: 1, identities: 1);

  @override
  Future<void> discardBackup() async {}

  @override
  Future<String?> takeBackupRestoreResult() async {
    takeRestoreCalls += 1;
    final result = restoreResult;
    restoreResult = null;
    return result;
  }
}

Widget _host(Widget home) => MaterialApp(
  theme: GateTheme.light(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: true),
    child: child!,
  ),
  home: Scaffold(body: home),
);

Future<AppController> _open(WidgetTester tester, _BackupEngine engine) async {
  await tester.binding.setSurfaceSize(const Size(390, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final app = AppController(engine)..localePreference = LocalePreference.english;
  addTearDown(app.dispose);
  await tester.pumpWidget(_host(BackupScreen(controller: app)));
  await tester.pumpAndSettle();
  return app;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('an exported backup says it was saved', (tester) async {
    final engine = _BackupEngine()..exportPath = '/storage/backup.json';
    final app = await _open(tester, engine);
    final s = app.strings;
    await tester.tap(find.byKey(const ValueKey('backup-export')));
    await tester.pumpAndSettle();
    expect(find.text(s.get('backup_export_password_title')), findsOneWidget);
    expect(engine.exportCalls, 0);
    await tester.tap(find.byKey(const ValueKey('backup-export-confirm')));
    await tester.pumpAndSettle();
    expect(engine.exportCalls, 1);
    expect(engine.exportPasswords, <String?>[null]);
    expect(find.text(s.get('backup_export_done')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an exported backup can be sealed with a password', (
    tester,
  ) async {
    final engine = _BackupEngine()..exportPath = '/storage/backup.json';
    final app = await _open(tester, engine);
    final s = app.strings;
    await tester.tap(find.byKey(const ValueKey('backup-export')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('backup-password')),
      'short',
    );
    await tester.tap(find.byKey(const ValueKey('backup-export-confirm')));
    await tester.pumpAndSettle();
    expect(find.text(s.get('backup_password_too_short')), findsOneWidget);
    expect(engine.exportCalls, 0);
    await tester.enterText(
      find.byKey(const ValueKey('backup-password')),
      'correct horse',
    );
    await tester.enterText(
      find.byKey(const ValueKey('backup-password-confirm')),
      'correct horse ',
    );
    await tester.tap(find.byKey(const ValueKey('backup-export-confirm')));
    await tester.pumpAndSettle();
    expect(find.text(s.get('backup_password_mismatch')), findsOneWidget);
    expect(engine.exportCalls, 0);
    await tester.enterText(
      find.byKey(const ValueKey('backup-password-confirm')),
      'correct horse',
    );
    await tester.tap(find.byKey(const ValueKey('backup-export-confirm')));
    await tester.pumpAndSettle();
    expect(engine.exportCalls, 1);
    expect(engine.exportPasswords, <String?>['correct horse']);
    expect(find.text(s.get('backup_export_done')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a password-protected backup asks for its password before previewing', (
    tester,
  ) async {
    final engine = _BackupEngine()
      ..importSecret = 'correct horse'
      ..importPreview = const BackupPreview(
        configFiles: 2,
        policyFiles: 1,
        identities: 3,
      );
    final app = await _open(tester, engine);
    final s = app.strings;
    await tester.tap(find.byKey(const ValueKey('backup-restore')));
    await tester.pumpAndSettle();
    expect(engine.importCalls, 1);
    expect(engine.importPasswords, <String?>[null]);
    expect(find.text(s.get('backup_unlock_title')), findsOneWidget);
    expect(find.text(s.get('backup_confirm_title')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('backup-unlock-submit')));
    await tester.pumpAndSettle();
    expect(find.text(s.get('backup_password_required')), findsOneWidget);
    expect(engine.importCalls, 1);
    await tester.enterText(
      find.byKey(const ValueKey('backup-unlock-password')),
      'wrong horse',
    );
    await tester.tap(find.byKey(const ValueKey('backup-unlock-submit')));
    await tester.pumpAndSettle();
    expect(find.text(s.get('backup_password_wrong')), findsOneWidget);
    expect(engine.importCalls, 2);
    expect(find.text(s.get('backup_unlock_title')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('backup-unlock-password')),
      'correct horse',
    );
    await tester.tap(find.byKey(const ValueKey('backup-unlock-submit')));
    await tester.pumpAndSettle();
    expect(engine.importCalls, 3);
    expect(engine.importPasswords, <String?>[
      null,
      'wrong horse',
      'correct horse',
    ]);
    expect(find.text(s.get('backup_confirm_title')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('backup-confirm-restore')));
    await tester.pumpAndSettle();
    expect(engine.restoreCalls, 1);
    expect(find.text(s.get('backup_restoring')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('giving up on the password drops the picked file', (tester) async {
    final engine = _BackupEngine()
      ..importSecret = 'correct horse'
      ..importPreview = const BackupPreview(
        configFiles: 2,
        policyFiles: 1,
        identities: 3,
      );
    final app = await _open(tester, engine);
    final s = app.strings;
    await tester.tap(find.byKey(const ValueKey('backup-restore')));
    await tester.pumpAndSettle();
    expect(find.text(s.get('backup_unlock_title')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('backup-unlock-cancel')));
    await tester.pumpAndSettle();
    expect(engine.discardCalls, 1);
    expect(engine.restoreCalls, 0);
    expect(find.text(s.get('backup_confirm_title')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a restore previews the backup and waits for confirmation', (
    tester,
  ) async {
    final engine = _BackupEngine()
      ..importPreview = const BackupPreview(
        configFiles: 2,
        policyFiles: 1,
        identities: 3,
      );
    final app = await _open(tester, engine);
    final s = app.strings;
    await tester.tap(find.byKey(const ValueKey('backup-restore')));
    await tester.pumpAndSettle();
    expect(engine.importCalls, 1);
    expect(find.text(s.get('backup_confirm_title')), findsOneWidget);
    expect(
      find.text(
        s
            .get('backup_preview')
            .replaceAll('{config}', '2')
            .replaceAll('{policy}', '1')
            .replaceAll('{identities}', '3'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text(s.get('cancel')));
    await tester.pumpAndSettle();
    expect(engine.restoreCalls, 0);
    // A cancelled preview must not leave a staged file that could be applied
    // by a later start.
    expect(engine.discardCalls, 1);
    await tester.tap(find.byKey(const ValueKey('backup-restore')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('backup-confirm-restore')));
    await tester.pumpAndSettle();
    expect(engine.restoreCalls, 1);
    expect(engine.discardCalls, 1);
    expect(find.text(s.get('backup_restoring')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a rejected restore file names what to pick instead', (
    tester,
  ) async {
    final engine = _BackupEngine()
      ..importError = const EngineException(
        'BACKUP_INVALID',
        'The selected file is not a valid GateRoute backup.',
      );
    final app = await _open(tester, engine);
    final s = app.strings;
    await tester.tap(find.byKey(const ValueKey('backup-restore')));
    await tester.pumpAndSettle();
    expect(find.textContaining(s.get('diag_fail_BACKUP_INVALID')), findsOneWidget);
    expect(find.textContaining(s.get('diag_fix_choose_backup_file')), findsOneWidget);
    expect(engine.restoreCalls, 0);
    expect(tester.takeException(), isNull);
  });

  test('a finished restore reports success on the next start', () async {
    SharedPreferences.setMockInitialValues({
      'onboarding_complete': true,
      'update_checks_enabled': false,
    });
    final engine = _StartupBackupEngine()..restoreResult = 'ok';
    final app = AppController(engine)..localePreference = LocalePreference.english;
    addTearDown(app.dispose);
    await app.initialize();
    expect(engine.takeRestoreCalls, 1);
    expect(app.lastNotice, app.strings.get('backup_restored'));
    expect(app.lastError, isNull);
  });

  test('a failed restore says so on the next start', () async {
    SharedPreferences.setMockInitialValues({
      'onboarding_complete': true,
      'update_checks_enabled': false,
    });
    final engine = _StartupBackupEngine()..restoreResult = 'failed';
    final app = AppController(engine)..localePreference = LocalePreference.english;
    addTearDown(app.dispose);
    await app.initialize();
    expect(engine.takeRestoreCalls, 1);
    expect(app.lastError, app.strings.get('backup_restore_failed'));
    expect(app.lastNotice, isNull);
  });
}
