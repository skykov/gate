import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/models/diagnostics_models.dart';
import 'package:gate/services/engine_client.dart';
import 'package:gate/services/update_downloader.dart';
import 'package:gate/state/app_controller.dart';

import 'app_test.dart' show FakeEngineClient;

const package = UpdatePackage(
  name: 'gate-v0.4.1-windows-x64-v2.msi',
  downloadUrl:
      'https://github.com/skykov/gate/releases/download/v0.4.1/gate-v0.4.1-windows-x64-v2.msi',
  size: 1,
  sha256: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  platform: 'windows',
  variant: 'x64-v2',
);
const available = UpdateCheckResult(
  available: true,
  version: '0.4.1',
  package: package,
);
const androidPackage = UpdatePackage(
  name: 'gate-1.0.52-android-universal.apk',
  downloadUrl:
      'https://github.com/skykov/gate/releases/download/v1.0.52/'
      'gate-1.0.52-android-universal.apk',
  size: 1,
  sha256: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  platform: 'android',
  variant: 'universal',
);
const androidAvailable = UpdateCheckResult(
  available: true,
  version: '1.0.52',
  package: androidPackage,
);

class HeldCleanupEngine extends FakeEngineClient {
  Completer<NetworkSettingsState>? settingsReply;
  Completer<DiagnosticSession?>? diagnosticReply;
  @override
  Future<NetworkSettingsState> getNetworkSettingsState() =>
      settingsReply?.future ?? super.getNetworkSettingsState();
  @override
  Future<DiagnosticSession?> getDiagnostics() =>
      diagnosticReply?.future ?? super.getDiagnostics();
}

class HeldPublisher extends UpdateDownloader {
  HeldPublisher(super.engine);
  final entered = Completer<void>();
  final release = Completer<void>();
  final actions = <String>[];
  int downloads = 0;
  UpdateDownloadCancellation? lastCancellation;
  @override
  Future<String> download(
    UpdatePackage package, {
    required UpdateProgressCallback onProgress,
    required UpdateDownloadCancellation cancellation,
  }) async {
    actions.add('download-${++downloads}');
    lastCancellation = cancellation;
    return 'test-update.msi.part';
  }

  @override
  Future<String> publish(String path, UpdatePackage package) async {
    actions.add('publish-$downloads');
    if (downloads == 1) {
      entered.complete();
      await release.future;
    }
    return 'test-update.msi';
  }

  @override
  Future<void> discard(String? path) async {
    if (path != null) actions.add('discard');
  }
}

class FailingVerify extends FakeEngineClient {
  @override
  Future<void> verifyUpdatePackage({
    required String path,
    required String version,
    required UpdatePackage package,
  }) async {
    throw const EngineException('ENGINE_REQUEST_TIMEOUT', 'primary');
  }
}

class InstantPublisher extends HeldPublisher {
  InstantPublisher(super.engine);
  @override
  Future<String> publish(String path, UpdatePackage package) async {
    actions.add('publish-$downloads');
    return 'test-update.msi';
  }
}

class RefusingDownload extends UpdateDownloader {
  RefusingDownload(super.engine);
  @override
  Future<String> download(
    UpdatePackage package, {
    required UpdateProgressCallback onProgress,
    required UpdateDownloadCancellation cancellation,
  }) async {
    throw const UpdateDownloadException(
      'The update server returned HTTP 403.',
      code: 'http_403',
    );
  }
}

class FailingDiscard extends HeldPublisher {
  FailingDiscard(super.engine);
  @override
  Future<void> discard(String? path) async =>
      throw StateError('secondary cleanup');
}

class CacheDirectoryEngine extends FakeEngineClient {
  CacheDirectoryEngine(this.directory);
  final String directory;
  @override
  Future<String> getUpdateCacheDirectory() async => directory;
}

class RejectingEngine extends CacheDirectoryEngine {
  RejectingEngine(super.directory);
  @override
  Future<void> verifyUpdatePackage({
    required String path,
    required String version,
    required UpdatePackage package,
  }) async {
    throw const EngineException('UPDATE_PACKAGE_INVALID', 'digest mismatch');
  }
}

class HeldInstallerEngine extends FakeEngineClient {
  final installEntered = Completer<void>();
  final installRelease = Completer<void>();
  int clearCalls = 0;

  @override
  Future<void> installUpdatePackage({
    required String path,
    required String version,
    required UpdatePackage package,
  }) async {
    installEntered.complete();
    await installRelease.future;
    await super.installUpdatePackage(
      path: path,
      version: version,
      package: package,
    );
  }

  @override
  Future<void> clearAllData({required bool confirmed}) async {
    clearCalls++;
    await super.clearAllData(confirmed: confirmed);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'update_checks_enabled': false,
    }),
  );

  test(
    'clear resets shared settings and diagnostics and rejects old replies',
    () async {
      final engine = HeldCleanupEngine();
      final app = AppController(engine);
      addTearDown(app.dispose);
      await app.initialize();
      await Future<void>.delayed(Duration.zero);
      await app.saveNetwork(app.activeProfile.copyWith(mtu: 1400));
      final oldSettings = app.networkSettings.state!;
      engine.settingsReply = Completer<NetworkSettingsState>();
      engine.diagnosticReply = Completer<DiagnosticSession?>();
      final settings = app.networkSettings.refresh();
      final diagnostic = app.diagnostics.restore();
      expect(await app.clearAllData(), true);
      engine.settingsReply!.complete(oldSettings);
      engine.diagnosticReply!.complete(
        DiagnosticSession(
          sessionId: 'old',
          state: DiagnosticSessionState.completed,
          startedAt: DateTime.utc(2026),
          mode: DiagnosticMode.standard,
        ),
      );
      await Future.wait([settings, diagnostic]);
      expect(app.sharedNetwork.mtu, GateProfile.defaultProfile().mtu);
      expect(app.networkSettings.state, isNull);
      expect(app.diagnostics.session, isNull);
      expect(app.diagnostics.timeline.events, isEmpty);
      expect(app.quality.history, isEmpty);
      engine.settingsReply = null;
      engine.diagnosticReply = null;
      expect(
        await app.saveNetwork(app.activeProfile.copyWith(mtu: 1420)),
        true,
      );
      expect(app.sharedNetwork.mtu, 1420);
    },
  );

  test('publish finishing after clear cannot revive ready state', () async {
    final engine = FakeEngineClient();
    final downloader = HeldPublisher(engine);
    final app = AppController(engine, updateDownloader: downloader)
      ..updateResult = available;
    addTearDown(app.dispose);
    final downloading = app.downloadUpdate();
    await downloader.entered.future;
    expect(await app.clearAllData(), true);
    downloader.release.complete();
    await downloading;
    expect(app.updatePhase, UpdateOperationPhase.idle);
    expect(app.downloadedUpdatePath, isNull);
    expect(downloader.actions.last, 'discard');
  });

  test('quit cancels an in-flight update download before engine disconnect', () async {
    final engine = FakeEngineClient();
    final downloader = HeldPublisher(engine);
    final app = AppController(engine, updateDownloader: downloader)
      ..updateResult = available;
    addTearDown(app.dispose);
    final downloading = app.downloadUpdate();
    await downloader.entered.future;
    await app.disconnectForExit();
    expect(downloader.lastCancellation?.isCancelled, true);
    downloader.release.complete();
    await downloading;
    expect(app.updatePhase, UpdateOperationPhase.idle);
  });

  test(
    'new download waits until old publication and cleanup release ownership',
    () async {
      final engine = FakeEngineClient();
      final downloader = HeldPublisher(engine);
      final app = AppController(engine, updateDownloader: downloader)
        ..updateResult = available;
      addTearDown(app.dispose);
      final old = app.downloadUpdate();
      await downloader.entered.future;
      await app.clearAllData();
      app.updateResult = available;
      final fresh = app.downloadUpdate();
      await Future<void>.delayed(Duration.zero);
      expect(downloader.downloads, 1);
      downloader.release.complete();
      await Future.wait([old, fresh]);
      expect(downloader.actions, [
        'download-1',
        'publish-1',
        'discard',
        'download-2',
        'publish-2',
      ]);
      expect(app.updatePhase, UpdateOperationPhase.ready);
    },
  );

  test(
    'cleanup error cannot mask the primary error or retain busy phase',
    () async {
      final engine = FailingVerify();
      final app = AppController(
        engine,
        updateDownloader: FailingDiscard(engine),
      )..updateResult = available;
      addTearDown(app.dispose);
      await app.downloadUpdate();
      expect(app.updatePhase, UpdateOperationPhase.failed);
      expect(app.updateOperationActive, false);
      // A request the service never answered is retried, not reported as a
      // generic timeout: the same code also arrives when the connection is
      // still waiting for the engine, and that is worth another attempt.
      expect(
        app.updateError,
        '${app.strings.get('diag_fail_ENGINE_REQUEST_TIMEOUT')}\n'
        '${app.strings.get('diag_fix_retry')}',
      );
    },
  );

  test(
    'a download the server refused names the download, not the code',
    () async {
      final engine = FakeEngineClient();
      final app = AppController(
        engine,
        updateDownloader: RefusingDownload(engine),
      )..updateResult = available;
      addTearDown(app.dispose);
      await app.downloadUpdate();
      expect(app.updatePhase, UpdateOperationPhase.failed);
      expect(app.lastError, isNull);
      expect(
        app.updateError,
        '${app.strings.get('diag_fail_UPDATE_DOWNLOAD_FAILED')}\n'
        '${app.strings.get('diag_fix_retry')}',
      );
      expect(app.updateError, isNot(contains('http_403')));
    },
  );

  test('a failed re-check keeps a verified download installable', () async {
    final engine = FakeEngineClient()
      ..updateCheckError = const EngineException(
        'UPDATE_CHECK_NETWORK',
        'timed out',
      );
    final app = AppController(engine, updateDownloader: InstantPublisher(engine))
      ..updateResult = available;
    addTearDown(app.dispose);
    await app.downloadUpdate();
    expect(app.updatePhase, UpdateOperationPhase.ready);
    expect(app.downloadedUpdatePath, isNotNull);

    await app.checkForUpdates();

    expect(app.updatePhase, UpdateOperationPhase.ready);
    expect(app.downloadedUpdatePath, isNotNull);
    expect(app.updateOperationActive, false);
  });

  test(
    'a failed manual check reports inside the update card, not on Home',
    () async {
      final engine = FakeEngineClient()
        ..updateCheckError = const EngineException(
          'UPDATE_CHECK_NETWORK',
          'timed out',
        );
      final app = AppController(engine);
      addTearDown(app.dispose);

      await app.checkForUpdates();

      expect(app.lastError, isNull);
      expect(app.updateError, app.strings.get('update_check_network'));
      expect(app.updatePhase, UpdateOperationPhase.idle);
      expect(app.busy, isFalse);
    },
  );

  test(
    'a failed manual check clears the notice the last check left',
    () async {
      final engine = FakeEngineClient();
      final app = AppController(engine);
      addTearDown(app.dispose);

      await app.checkForUpdates();
      expect(app.lastNotice, app.strings.get('already_latest'));

      engine.updateCheckError = const EngineException(
        'UPDATE_CHECK_NETWORK',
        'timed out',
      );
      await app.checkForUpdates();

      expect(app.lastNotice, isNull);
      expect(app.updateError, app.strings.get('update_check_network'));
      expect(app.updatePhase, UpdateOperationPhase.idle);
    },
  );

  test(
    'an in-flight manual check leaves the connection control alone',
    () async {
      final engine = FakeEngineClient()
        ..pendingUpdateCheck = Completer<UpdateCheckResult>();
      final app = AppController(engine);
      addTearDown(app.dispose);

      final checking = app.checkForUpdates();
      await Future<void>.delayed(Duration.zero);

      expect(app.updatePhase, UpdateOperationPhase.checking);
      expect(app.busy, isFalse);
      expect(app.connectionActionEnabled, isTrue);

      engine.pendingUpdateCheck!.complete(const UpdateCheckResult.current());
      await checking;
      expect(app.updatePhase, UpdateOperationPhase.idle);
      expect(app.lastError, isNull);
    },
  );

  test('a failed install keeps its message in the update card', () async {
    final engine = FakeEngineClient()
      ..installUpdateError = const EngineException(
        'UPDATE_INSTALL_LAUNCH_FAILED',
        'launch failed',
      );
    final app = AppController(engine)
      ..updateResult = available
      ..downloadedUpdatePath = 'test-update.msi'
      ..updatePhase = UpdateOperationPhase.ready;
    addTearDown(app.dispose);

    await app.installDownloadedUpdate();

    expect(app.updatePhase, UpdateOperationPhase.available);
    expect(app.updateError, isNotNull);
    expect(app.lastError, isNull);
    expect(app.downloadedUpdatePath, isNull);
  });

  test(
    'an install waiting for Android permission keeps the verified package',
    () async {
      final engine = FakeEngineClient()
        ..installUpdateError = const EngineException(
          'UPDATE_INSTALL_PERMISSION_DENIED',
          'Permission to install updates from GateRoute was not granted.',
        );
      final app = AppController(engine)
        ..updateResult = androidAvailable
        ..downloadedUpdatePath = 'gate-1.0.52-android-universal.apk'
        ..updatePhase = UpdateOperationPhase.ready;
      addTearDown(app.dispose);

      await app.installDownloadedUpdate();

      expect(app.updatePhase, UpdateOperationPhase.ready);
      expect(app.downloadedUpdatePath, 'gate-1.0.52-android-universal.apk');
      expect(
        app.updateError,
        '${app.strings.get('diag_fail_UPDATE_INSTALL_PERMISSION_DENIED')}\n'
        '${app.strings.get('diag_fix_allow_install_permission')}',
      );
      expect(app.lastError, isNull);
    },
  );

  test(
    'an Android package the installer rejects asks for a fresh download',
    () async {
      final engine = FakeEngineClient()
        ..installUpdateError = const EngineException(
          'UPDATE_PACKAGE_INVALID',
          'Android could not verify the update package.',
        );
      final app = AppController(engine)
        ..updateResult = androidAvailable
        ..downloadedUpdatePath = 'gate-1.0.52-android-universal.apk'
        ..updatePhase = UpdateOperationPhase.ready;
      addTearDown(app.dispose);

      await app.installDownloadedUpdate();

      expect(app.updatePhase, UpdateOperationPhase.available);
      expect(app.downloadedUpdatePath, isNull);
      expect(
        app.updateError,
        '${app.strings.get('diag_fail_UPDATE_PACKAGE_INVALID')}\n'
        '${app.strings.get('diag_fix_download_update_again')}',
      );
    },
  );

  test(
    'a package left in the cache by an earlier run is ready again',
    () async {
      final directory = await Directory.systemTemp.createTemp('gate-update-');
      addTearDown(() => directory.delete(recursive: true));
      final cached = File(
        '${directory.path}${Platform.pathSeparator}${package.name}',
      );
      await cached.writeAsBytes(<int>[0]);
      final engine = CacheDirectoryEngine(directory.path)
        ..updateCheckResult = available;
      final app = AppController(engine);
      addTearDown(app.dispose);

      await app.checkForUpdates();

      expect(app.updatePhase, UpdateOperationPhase.ready);
      expect(app.downloadedUpdatePath, cached.path);
      expect(engine.calls, contains('verifyUpdatePackage'));
      expect(app.updateError, isNull);
    },
  );

  test('a cache file that no longer verifies is discarded quietly', () async {
    final directory = await Directory.systemTemp.createTemp('gate-update-');
    addTearDown(() => directory.delete(recursive: true));
    final cached = File(
      '${directory.path}${Platform.pathSeparator}${package.name}',
    );
    await cached.writeAsBytes(<int>[0]);
    final engine = RejectingEngine(directory.path)
      ..updateCheckResult = available;
    final app = AppController(engine);
    addTearDown(app.dispose);

    await app.checkForUpdates();

    expect(app.updatePhase, UpdateOperationPhase.available);
    expect(app.downloadedUpdatePath, isNull);
    expect(await cached.exists(), isFalse);
  });

  test(
    'a verified package stays ready when closing the connection fails',
    () async {
      final engine = StuckConnectionEngine();
      final app = AppController(engine)
        ..updateResult = available
        ..downloadedUpdatePath = 'test-update.msi'
        ..updatePhase = UpdateOperationPhase.ready
        ..snapshot = const EngineSnapshot(phase: ConnectionPhase.connected);
      addTearDown(app.dispose);

      await app.installDownloadedUpdate();

      expect(engine.calls, contains('disconnect'));
      expect(engine.calls, isNot(contains('installUpdatePackage')));
      expect(app.updatePhase, UpdateOperationPhase.ready);
      expect(app.downloadedUpdatePath, 'test-update.msi');
      expect(
        app.updateError,
        '${app.strings.get('diag_fail_UPDATE_DISCONNECT_FAILED')}\n'
        '${app.strings.get('diag_fix_retry')}',
      );
      expect(app.lastError, isNull);
    },
  );

  test('a cancelled system install names the cancellation', () {
    final app = AppController(FakeEngineClient())
      ..updateResult = available
      ..downloadedUpdatePath = 'gate-update.apk'
      ..updatePhase = UpdateOperationPhase.installing;
    addTearDown(app.dispose);

    app.noteUpdateInstallFinished(
      success: false,
      code: 'UPDATE_INSTALL_CANCELLED',
    );

    expect(app.updatePhase, UpdateOperationPhase.available);
    expect(app.downloadedUpdatePath, isNull);
    expect(
      app.updateError,
      '${app.strings.get('diag_fail_UPDATE_INSTALL_CANCELLED')}\n'
      '${app.strings.get('diag_fix_none')}',
    );
  });

  test('a ready package is left alone while the exit cleanup runs', () async {
    final engine = HangingDisconnectEngine();
    final app = AppController(engine)
      ..updateResult = available
      ..downloadedUpdatePath = 'test-update.msi'
      ..updatePhase = UpdateOperationPhase.ready
      ..snapshot = const EngineSnapshot(phase: ConnectionPhase.connected);
    addTearDown(app.dispose);

    final exiting = app.disconnectForExit();
    await Future<void>.delayed(Duration.zero);
    await app.installDownloadedUpdate();

    expect(engine.calls, isNot(contains('installUpdatePackage')));
    expect(app.updatePhase, UpdateOperationPhase.ready);
    expect(app.downloadedUpdatePath, 'test-update.msi');
    expect(app.updateError, isNull);

    engine.gate.complete(
      const EngineSnapshot(phase: ConnectionPhase.disconnected),
    );
    await exiting;
  });

  test(
    'clearing data is refused while the native installer is pending',
    () async {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString('clear_install_sentinel', 'keep');
      final engine = HeldInstallerEngine();
      final app = AppController(engine)
        ..updateResult = available
        ..downloadedUpdatePath = 'test-update.msi'
        ..updatePhase = UpdateOperationPhase.ready
        ..onboardingComplete = true;
      addTearDown(app.dispose);

      final installing = app.installDownloadedUpdate();
      try {
        await engine.installEntered.future;

        expect(await app.clearAllData(), isFalse);
        expect(engine.clearCalls, 0);
        expect(app.busy, isTrue);
        expect(app.updatePhase, UpdateOperationPhase.installing);
        expect(app.downloadedUpdatePath, 'test-update.msi');
        expect(app.onboardingComplete, isTrue);
        expect(preferences.getString('clear_install_sentinel'), 'keep');
      } finally {
        if (!engine.installRelease.isCompleted) {
          engine.installRelease.complete();
        }
        await installing;
      }
    },
  );

  test(
    'clearing data is allowed again after a retryable install failure',
    () async {
      final engine = HeldInstallerEngine()
        ..installUpdateError = const EngineException(
          'UPDATE_INSTALL_PERMISSION_DENIED',
          'permission denied',
        );
      engine.installRelease.complete();
      final app = AppController(engine)
        ..updateResult = available
        ..downloadedUpdatePath = 'test-update.msi'
        ..updatePhase = UpdateOperationPhase.ready
        ..onboardingComplete = true;
      addTearDown(app.dispose);

      await app.installDownloadedUpdate();

      expect(app.updatePhase, UpdateOperationPhase.ready);
      expect(app.downloadedUpdatePath, 'test-update.msi');
      expect(await app.clearAllData(), isTrue);
      expect(engine.clearCalls, 1);
      expect(app.onboardingComplete, isFalse);
      expect(app.updatePhase, UpdateOperationPhase.idle);
      expect(app.downloadedUpdatePath, isNull);
    },
  );

  test('an unnamed system install failure keeps the generic text', () {
    final app = AppController(FakeEngineClient())
      ..updateResult = available
      ..downloadedUpdatePath = 'gate-update.apk'
      ..updatePhase = UpdateOperationPhase.installing;
    addTearDown(app.dispose);

    app.noteUpdateInstallFinished(success: false);

    expect(app.updateError, app.strings.get('operation_failed'));
  });
}

class StuckConnectionEngine extends FakeEngineClient {
  @override
  Future<EngineSnapshot> disconnect() async {
    calls.add('disconnect');
    current = const EngineSnapshot(phase: ConnectionPhase.connected);
    return current;
  }
}

class HangingDisconnectEngine extends FakeEngineClient {
  final gate = Completer<EngineSnapshot>();

  @override
  Future<EngineSnapshot> disconnect() => gate.future;
}
