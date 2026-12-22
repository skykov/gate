import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/services/engine_client.dart';
import 'package:gate/state/app_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_test.dart' show FakeEngineClient;

/// Holds the capability query open so a save that needs it yields long
/// enough for the user to switch accounts before it resumes.
class _HeldCapabilitiesEngine extends FakeEngineClient {
  final Completer<void> capabilitiesGate = Completer<void>();

  @override
  Future<EngineCapabilities?> getCapabilities() async {
    await capabilitiesGate.future;
    return const EngineCapabilities(
      networkSettingsApplication: true,
      maxMasqueConnections: 8,
      l4MasqueConnections: true,
      tlsFingerprints: TlsFingerprint.values,
      automaticEndpoints: true,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(
    () => SharedPreferences.setMockInitialValues(<String, Object>{
      'update_checks_enabled': false,
    }),
  );

  test(
    'a network save held on capabilities does not land on the next account',
    () async {
      final account = GateProfile.defaultProfile();
      final other = account.copyWith(id: 'b', name: 'B');
      final engine = _HeldCapabilitiesEngine()
        ..legacyProfilesImported = true
        ..storedProfiles = <GateProfile>[account, other];
      final app = AppController(engine);
      addTearDown(app.dispose);
      await app.initialize();
      await Future<void>.delayed(Duration.zero);

      // An empty capability cache makes the automatic-endpoint save await
      // the engine while the user picks the other account.
      app.engineCapabilities = null;
      final saving = app.saveNetwork(app.activeProfile.copyWith(mtu: 1400));
      await Future<void>.delayed(Duration.zero);
      expect(engine.settingsSequence, 0);

      app.setActiveProfile(other.id);
      engine.capabilitiesGate.complete();

      expect(await saving, isFalse);
      expect(engine.settingsSequence, 0);
      expect(
        engine.storedProfiles.firstWhere((p) => p.id == account.id).mtu,
        account.mtu,
      );
    },
  );

  test(
    'a network save held on capabilities still lands for the active account',
    () async {
      final account = GateProfile.defaultProfile();
      final other = account.copyWith(id: 'b', name: 'B');
      final engine = _HeldCapabilitiesEngine()
        ..legacyProfilesImported = true
        ..storedProfiles = <GateProfile>[account, other];
      final app = AppController(engine);
      addTearDown(app.dispose);
      await app.initialize();
      await Future<void>.delayed(Duration.zero);

      app.engineCapabilities = null;
      final saving = app.saveNetwork(app.activeProfile.copyWith(mtu: 1400));
      await Future<void>.delayed(Duration.zero);
      engine.capabilitiesGate.complete();

      expect(await saving, isTrue);
      expect(engine.settingsSequence, 1);
      expect(
        engine.storedProfiles.firstWhere((p) => p.id == account.id).mtu,
        1400,
      );
    },
  );
}
