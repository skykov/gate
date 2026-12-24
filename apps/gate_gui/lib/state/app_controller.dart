import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_strings.dart';
import '../core/gui_log.dart';
import '../core/user_facing_errors.dart';
import '../core/windows_paths.dart';
import '../models/app_models.dart';
import '../models/endpoint_subscriptions.dart';
import '../models/scenarios.dart';
import '../services/engine_client.dart';
import '../services/gui_startup_observation.dart';
import '../services/linux_preferences_store.dart';
import '../services/update_downloader.dart';
import 'diagnostics_controller.dart';
import 'endpoint_subscriptions_controller.dart';
import 'network_quality_controller.dart';
import 'network_settings_controller.dart';
import 'scenarios_controller.dart';

/// Android's install refusals that leave the verified package on disk. The
/// permission refusals send the user to system settings before the install can
/// continue, a second attempt clears a busy installer or a failed session, and
/// a cancellation is the user's own stop. Only a package the installer found
/// invalid has to be downloaded again.
const _installKeepsVerifiedPackage = <String>{
  'UPDATE_INSTALL_PERMISSION_UNAVAILABLE',
  'UPDATE_INSTALL_PERMISSION_DENIED',
  'UPDATE_INSTALL_IN_PROGRESS',
  'UPDATE_INSTALL_SESSION_FAILED',
  'UPDATE_INSTALL_CANCELLED',
};

class _AdsRulesWork {
  _AdsRulesWork({required this.manual, required this.prepare});

  final bool manual;
  final bool prepare;
  bool downloadStarted = false;
  late final Future<bool> future;
}

/// A one-shot navigation request, consumed by the shell's leave protection.
enum ProfilesDestination { root, accounts, subscriptions }

enum ProfilesTab { scenes, subscriptions }

class AppController extends ChangeNotifier {
  final settingsNavigationRequests = ValueNotifier<int>(0);

  void requestSettingsNavigation() {
    if (!_disposed) settingsNavigationRequests.value++;
  }

  /// The mounted desktop shell checks its current dialogs and unsaved drafts
  /// before native menu commands mutate connection settings.
  bool Function()? nativeNetworkActionGuard;
  bool get nativeNetworkActionsAllowed =>
      _exitCleanup == null && (nativeNetworkActionGuard?.call() ?? true);

  void notifyNativeNetworkActionGuardChanged() {
    if (!_disposed) _notifyListeners();
  }

  String? _lastProtonCompletedJob;
  bool get protonGuestLoginSupported =>
      defaultTargetPlatform != TargetPlatform.macOS;
  bool get protonHumanVerificationSupported =>
      defaultTargetPlatform != TargetPlatform.macOS;

  Future<ProtonVpnResult> protonVpn(
    Map<String, Object?> command, {
    Uint8List? sensitiveInput,
  }) async {
    if (!protonGuestLoginSupported && command['action'] == 'guest') {
      throw const EngineException(
        'PROTON_GUEST_UNAVAILABLE',
        'Proton guest sign-in is unavailable on macOS.',
      );
    }
    if (!protonHumanVerificationSupported &&
        const {
          'handoff',
          'verify',
          'verification_failed',
        }.contains(command['action'])) {
      throw const EngineException(
        'PROTON_VERIFICATION_UNAVAILABLE',
        'Proton human verification is unavailable on macOS.',
      );
    }
    final engine = _engine;
    if (engine is ProtonVpnClient) {
      final generation = _dataGeneration;
      final result = await (engine as ProtonVpnClient).protonVpn(
        command,
        sensitiveInput: sensitiveInput,
      );
      final job = result.metadata['job'] as Map<Object?, Object?>?;
      if (!_disposed &&
          generation == _dataGeneration &&
          job?['state'] == 'completed' &&
          job?['id'] is String &&
          job!['id'] != _lastProtonCompletedJob) {
        _lastProtonCompletedJob = job['id'] as String;
        _chainLibraryRevision++;
        _notifyListeners();
      }
      return result;
    }
    throw const EngineException(
      'PROTON_UNAVAILABLE',
      'Proton VPN is unavailable.',
    );
  }

  Future<Uint8List?> completeProtonHumanVerification(Uint8List handoff) {
    if (!protonHumanVerificationSupported) {
      throw const EngineException(
        'PROTON_VERIFICATION_UNAVAILABLE',
        'Proton human verification is unavailable on macOS.',
      );
    }
    final engine = _engine;
    if (engine is ProtonHumanVerificationClient) {
      return (engine as ProtonHumanVerificationClient)
          .completeProtonHumanVerification(handoff);
    }
    throw const EngineException(
      'PROTON_VERIFICATION_UNAVAILABLE',
      'Verification is unavailable.',
    );
  }

  Future<void> cancelProtonHumanVerification() async {
    if (!protonHumanVerificationSupported) return;
    final engine = _engine;
    if (engine is ProtonHumanVerificationClient) {
      await (engine as ProtonHumanVerificationClient)
          .cancelProtonHumanVerification();
    }
  }

  Future<Map<Object?, Object?>> warpWireguard(Map<String, Object?> request) {
    final engine = _engine;
    if (engine is WarpWireguardClient) {
      return (engine as WarpWireguardClient).warpWireguard(request);
    }
    throw const EngineException(
      'WARP_GENERATION_UNAVAILABLE',
      'WARP configuration generation unavailable.',
    );
  }

  int _chainLibraryRevision = 0;
  int get chainLibraryRevision => _chainLibraryRevision;

  Future<ChainProfileResult> chainProfile(Map<String, Object?> request) async {
    final engine = _engine;
    if (engine is ChainProfileClient) {
      final generation = _dataGeneration;
      final mutatesLibrary = const {
        'import',
        'rename',
        'remove',
        'credentials',
      }.contains(request['action']);
      final result = await (engine as ChainProfileClient).chainProfile(request);
      if (mutatesLibrary &&
          result.error == null &&
          !_disposed &&
          generation == _dataGeneration) {
        _chainLibraryRevision++;
        _notifyListeners();
      }
      return result;
    }
    throw const EngineException(
      'CHAIN_PROFILE_UNAVAILABLE',
      'Chain profiles are unavailable.',
    );
  }

  Future<List<ChainConfigurationFile>> pickChainConfigurations() {
    final engine = _engine;
    if (engine is ChainProfileClient) {
      return (engine as ChainProfileClient).pickChainConfigurations();
    }
    throw const EngineException(
      'CHAIN_PROFILE_UNAVAILABLE',
      'File import is unavailable.',
    );
  }

  /// Whether an account's identity can come from an upstream `config.json`.
  /// Both the client surface and the Engine must offer it.
  bool get supportsConfigImport =>
      _engine is IdentityConfigurationClient &&
      (engineCapabilities?.warpConfigImport ?? false);

  /// Lets the user choose one `config.json`. Null when the dialog was
  /// cancelled. The caller owns the returned file and must [wipe] it.
  Future<IdentityConfigurationFile?> pickIdentityConfiguration() {
    final engine = _engine;
    if (engine is IdentityConfigurationClient) {
      return (engine as IdentityConfigurationClient)
          .pickIdentityConfiguration();
    }
    throw const EngineException(
      'IMPORT_UNAVAILABLE',
      'Configuration import is unavailable.',
    );
  }

  /// The import client for [file], or the failure the user should see. A file
  /// the picker could not read never reaches the Engine.
  IdentityConfigurationClient _configurationClient(
    IdentityConfigurationFile? file,
  ) {
    final engine = _engine;
    if (engine is! IdentityConfigurationClient ||
        !(engineCapabilities?.warpConfigImport ?? false)) {
      throw const EngineException(
        'IMPORT_UNAVAILABLE',
        'Configuration import is unavailable.',
      );
    }
    if (file == null) {
      throw const EngineException(
        'IMPORT_FILE_REQUIRED',
        'Choose a configuration file first.',
      );
    }
    if (!file.isUsable) {
      throw EngineException(
        file.errorCode ?? 'IMPORT_CONFIG_INVALID',
        'The configuration file cannot be used.',
      );
    }
    return engine as IdentityConfigurationClient;
  }

  AppController(
    EngineClient engine, {
    UpdateDownloader? updateDownloader,
    NetworkQualityController? qualityController,
    @visibleForTesting this.onboardingCompletionWriter,
    DateTime Function()? adsClock,
  }) : _adsClock = adsClock ?? DateTime.now,
       _engine = engine,
       _updateDownloader = updateDownloader ?? UpdateDownloader(engine),
       diagnostics = DiagnosticsController(engine),
       quality = qualityController ?? NetworkQualityController(engine),
       networkSettings = NetworkSettingsController(engine) {
    scenarios = ScenariosController((command) {
      if (!profileWritesAllowed &&
          !const {
            'list',
            'preview',
            'preview_restore',
            'preview_reset',
          }.contains(command['action'])) {
        throw const EngineException(
          'SCENARIO_CANCELLED',
          'The scene operation was retired.',
        );
      }
      final generation = _dataGeneration;
      return networkSettings.enqueue(() {
        if (_disposed || _clearing || generation != _dataGeneration) {
          throw const EngineException(
            'SCENARIO_CANCELLED',
            'The scene operation was retired.',
          );
        }
        return engine.scenarioCommand(command);
      });
    });
    scenarios.addListener(_notifyListeners);
    scenarios.afterActivation = () async {
      await _refreshProfileCatalog();
      await networkSettings.refresh();
      await endpointSubscriptions.refresh(force: true);
      if (!_disposed) _notifyListeners();
    };
    endpointSubscriptions = EndpointSubscriptionsController((command) {
      final engine = _engine;
      if (engine is! EndpointSubscriptionClient) {
        return Future.error(
          const EngineException(
            'SUBSCRIPTION_UNAVAILABLE',
            'Endpoint subscriptions are unavailable.',
          ),
        );
      }
      if (_disposed || _clearing) {
        return Future.error(
          const EngineException(
            'SUBSCRIPTION_CANCELLED',
            'The endpoint subscription operation was retired.',
          ),
        );
      }
      final generation = _dataGeneration;
      final action = command['action'];
      if (action == 'select_endpoint' || action == 'deactivate') {
        return networkSettings.enqueue(() {
          if (_disposed || _clearing || generation != _dataGeneration) {
            throw const EngineException(
              'SUBSCRIPTION_CANCELLED',
              'The endpoint subscription operation was retired.',
            );
          }
          return (engine as EndpointSubscriptionClient)
              .endpointSubscriptionCommand(command);
        });
      }
      return (engine as EndpointSubscriptionClient).endpointSubscriptionCommand(
        command,
      );
    });
    endpointSubscriptions.onMutationApplied = () async {
      await _refreshProfileCatalog();
      await networkSettings.refresh();
      await scenarios.refresh();
      if (!_disposed) _notifyListeners();
    };
    endpointSubscriptions.onCatalogChanged = () async {
      await scenarios.refresh();
      if (!_disposed) _notifyListeners();
    };
    endpointSubscriptions.addListener(_notifyListeners);
    diagnostics.resolveStrings = () => strings;
    networkSettings.addListener(_acceptNetworkSettings);
  }

  static const int _profileSchemaVersion = 1;
  static const int _maximumProfilePayloadBytes = 1024 * 1024;
  static const String _profilesKey = 'profiles_v1';
  static const String _corruptProfilesBackupKey = 'profiles_v1_corrupt_backup';
  static const List<Duration> _snapshotReconnectDelays = <Duration>[
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];

  /// A refused configuration never becomes valid on its own: cap the retry
  /// delay and give up after [_bootstrapRetryLimit] attempts so the engine is
  /// not restarted in a tight loop while the user reads the error.
  static const int _bootstrapRetryLimit = 8;
  static const int _bootstrapRetryCapSeconds = 30;

  final EngineClient _engine;
  final Set<AsyncCallback> _controlOperationReleases = {};

  /// Returns a release callback only on platforms with a bound-service owner.
  Future<AsyncCallback?> acquireControlOperation() async {
    final engine = _engine;
    if (engine is! ControlOperationClient) return null;
    final control = engine as ControlOperationClient;
    if (_disposed) {
      throw const EngineException('ENGINE_IPC_CLOSED', 'The UI is closed.');
    }
    final token = await control.beginControlOperation();
    if (_disposed) {
      await control.endControlOperation(token);
      throw const EngineException('ENGINE_IPC_CLOSED', 'The UI is closed.');
    }
    var released = false;
    Future<void>? releasing;
    late final AsyncCallback release;
    release = () {
      if (released) return Future.value();
      return releasing ??= () async {
        try {
          await control.endControlOperation(token);
          released = true;
          _controlOperationReleases.remove(release);
        } finally {
          releasing = null;
        }
      }();
    };
    _controlOperationReleases.add(release);
    return release;
  }

  Future<T> withControlOperation<T>(Future<T> Function() work) async {
    final release = await acquireControlOperation();
    try {
      return await work();
    } finally {
      await releaseControlOperation(release);
    }
  }

  Future<void> releaseControlOperation(AsyncCallback? release) async {
    try {
      await release?.call();
    } on Object {
      // acquireControlOperation retains this callback for disposal. Local
      // cleanup failure must not replace an accepted operation result.
    }
  }

  late final ScenariosController scenarios;
  late final EndpointSubscriptionsController endpointSubscriptions;
  ProfilesDestination? _profilesDestination;
  ProfilesTab _profilesTab = ProfilesTab.scenes;

  ProfilesTab get profilesTab => _profilesTab;

  void setProfilesTab(ProfilesTab tab) {
    if (_profilesTab == tab || _disposed) return;
    _profilesTab = tab;
    if (tab == ProfilesTab.subscriptions && endpointSubscriptions.supported) {
      unawaited(endpointSubscriptions.refresh());
    }
    _notifyListeners();
  }

  void openEndpointSubscriptions() =>
      _requestProfiles(ProfilesDestination.subscriptions);

  ProfilesDestination? get pendingProfilesDestination => _profilesDestination;

  /// Scene state is polled only while Home or Profiles is observed.
  void _syncScenarioVisibility() => scenarios.setVisible(
    _uiVisible &&
        _observationVisible &&
        (section == AppSection.profiles || section == AppSection.home),
  );

  void _requestProfiles(ProfilesDestination destination) {
    if (_disposed || _clearing) return;
    _profilesDestination = destination;
    _notifyListeners();
  }

  void openProfiles() => _requestProfiles(ProfilesDestination.root);

  void openAccounts() => _requestProfiles(ProfilesDestination.accounts);

  /// Consume before asking to leave, so cancelling cannot replay the request.
  ProfilesDestination? takeProfilesDestination() {
    final destination = _profilesDestination;
    _profilesDestination = null;
    return destination;
  }

  @visibleForTesting
  final Future<bool> Function()? onboardingCompletionWriter;
  String newVpnGateOperationId() => _newUuidV4();
  int get connectionIntent => _connectionIntent;
  Future<VpnGateDirectory> listVpnGate({
    String? countryCode,
    bool unknownCountry = false,
    int offset = 0,
    int limit = 50,
    bool favoritesOnly = false,
    bool statusOnly = false,
    VpnGateSort sort = VpnGateSort.status,
  }) {
    final engine = _engine;
    if (engine is VpnGateClient) {
      return (engine as VpnGateClient).listVpnGate(
        countryCode: countryCode,
        unknownCountry: unknownCountry,
        offset: offset,
        limit: limit,
        favoritesOnly: favoritesOnly,
        statusOnly: statusOnly,
        sort: sort,
      );
    }
    return Future.error(
      const EngineException(
        'VPN_GATE_UNAVAILABLE',
        'The catalogue service is unavailable.',
      ),
    );
  }

  Future<void> refreshVpnGate({bool cancel = false}) {
    final engine = _engine;
    if (engine is VpnGateClient) {
      return (engine as VpnGateClient).refreshVpnGate(cancel: cancel);
    }
    return Future.error(
      const EngineException(
        'VPN_GATE_UNAVAILABLE',
        'The catalogue service is unavailable.',
      ),
    );
  }

  Future<void> vpnGateNode(VpnGateNodeRequest request) {
    final engine = _engine;
    if (engine is VpnGateClient &&
        (engineCapabilities?.vpnGatePoolFavorites ?? false)) {
      return (engine as VpnGateClient).vpnGateNode(request);
    }
    return Future.error(
      const EngineException(
        'VPN_GATE_UNAVAILABLE',
        'The node preparation service is unavailable.',
      ),
    );
  }

  final UpdateDownloader _updateDownloader;
  final DiagnosticsController diagnostics;
  final NetworkQualityController quality;
  final NetworkSettingsController networkSettings;
  String? get networkSettingsMessage {
    if (networkSettings.saveError == 'NETWORK_SETTINGS_UNSUPPORTED') {
      return strings.get('settings_unsupported');
    }
    if (networkSettings.confirmationRetriesExhausted) {
      return strings.get('settings_confirmation_unavailable');
    }
    if (networkSettings.unconfirmed) return strings.get('settings_unknown');
    if (networkSettings.saveError != null) {
      return strings.get(switch (networkSettings.saveError) {
        'NETWORK_SETTINGS_UNSUPPORTED' => 'settings_unsupported',
        'ENDPOINT_PRESETS_UNSUPPORTED' => 'endpoint_preset_unsupported',
        _ => 'settings_save_failed',
      });
    }
    final state = networkSettings.state;
    if (state == null || state.operationId == null) return null;
    return strings.get(switch (state.status) {
      NetworkSettingsApplyStatus.notRequired =>
        state.deferredFields.isEmpty ? 'settings_saved' : 'settings_deferred',
      NetworkSettingsApplyStatus.applying => 'settings_applying',
      NetworkSettingsApplyStatus.applied => 'settings_applied',
      NetworkSettingsApplyStatus.deferred => 'settings_deferred',
      NetworkSettingsApplyStatus.failed => 'settings_failed',
      NetworkSettingsApplyStatus.unknown => 'settings_unknown',
    });
  }

  bool get networkSettingsCanReconnect =>
      networkSettings.state?.persisted == true &&
      networkSettings.state?.status == NetworkSettingsApplyStatus.failed;

  /// Shared by the Home control and native menu-bar connection action. An
  /// in-flight connection remains cancellable while unrelated writes are busy.
  bool get connectionActionEnabled =>
      _exitCleanup == null &&
      (!busy ||
          snapshot.isTransitional ||
          _pendingConnection?.intent == _connectionIntent) &&
      snapshot.phase != ConnectionPhase.disconnecting &&
      snapshot.errorCode != 'WINDOWS_RECOVERY_BLOCKED';

  /// True while the Home and tray output shortcuts must not start a save.
  bool get networkShortcutsLocked =>
      !initialized ||
      _exitCleanup != null ||
      busy ||
      snapshot.isTransitional ||
      snapshot.errorCode == 'WINDOWS_RECOVERY_BLOCKED' ||
      !networkSettings.supported ||
      networkSettings.unconfirmed ||
      networkSettings.state?.status == NetworkSettingsApplyStatus.applying ||
      networkSettings.state?.operationId != null &&
          networkSettings.state?.status == NetworkSettingsApplyStatus.unknown;
  SharedPreferences? _preferences;
  Timer? _snapshotTimer;
  Future<void>? _snapshotRefresh;
  int _snapshotRevision = 0;
  Timer? _snapshotReconnectTimer;
  StreamSubscription<EngineSnapshotEvent>? _snapshotSubscription;
  Future<void>? _snapshotCancellation;
  bool _observationVisible = true;
  bool _uiVisible = true;
  int _uiObservationGeneration = 0;
  bool get uiVisible => _uiVisible;
  int _observationGeneration = 0;
  int _snapshotReconnectAttempt = 0;
  int _snapshotSubscriptionGeneration = 0;
  bool _snapshotStreamEstablished = false;
  bool _startupUpdateCheckStarted = false;
  bool _disposed = false;
  int _connectionIntent = 0;
  _ConnectionCommand? _pendingConnection;
  bool _verifyConnectionErrorsAfterCancel = false;
  int? _proxyCleanupIntent;
  bool get hasPendingConnectionStart {
    final command = _pendingConnection;
    return command != null &&
        command.intent == _connectionIntent &&
        !command.stopping &&
        (snapshot.isTransitional ||
            (!command.sawChange && !command.acknowledged));
  }

  Future<void>? _exitCleanup;
  final Set<Completer<void>> _pendingOperations = {};

  /// Close write admission before Quit drains work, including open dialogs.
  bool get profileWritesAllowed =>
      !_disposed && !_clearing && _exitCleanup == null;
  int _updateOperationGeneration = 0;
  UpdateDownloadCancellation? _updateCancellation;

  bool initialized = false;
  bool onboardingComplete = false;
  bool onboardingTermsAccepted = false;
  int onboardingStep = 0;
  OnboardingPhase onboardingPhase = OnboardingPhase.idle;
  InitialIdentityState? initialIdentityState;
  OnboardingPermissionState? onboardingPermissions;
  bool onboardingPermissionsBusy = false;
  String? _onboardingProfileId;
  String? _onboardingOperationId;
  Timer? _onboardingPollTimer;
  Future<bool>? _initialIdentityRefresh;
  bool _onboardingSubmitting = false;
  Object? _onboardingSubmissionToken;
  Future<void> _onboardingPreferenceWrites = Future<void>.value();

  bool get requiresOnboardingPermissions =>
      defaultTargetPlatform == TargetPlatform.android;
  bool get onboardingOperationPending =>
      _onboardingSubmitting ||
      onboardingPhase == OnboardingPhase.submitting ||
      onboardingPhase == OnboardingPhase.reconciling;
  bool _busy = false;
  bool get busy =>
      _busy ||
      profileIdentitiesLoading ||
      _exitCleanup != null ||
      macosServiceBusy;
  set busy(bool value) => _busy = value;
  bool profileIdentitiesLoading = false;
  int _activeOperations = 0;
  bool updateChecksEnabled = true;
  bool startOnBoot = false;
  bool closeToTray = true;
  bool trayAvailable = true;
  bool hideFromRecents = false;
  bool hideFromRecentsKnown = false;
  bool hideFromRecentsBusy = false;
  bool recentsSettingsError = false;
  Future<void>? _recentsWork;
  bool get canRefreshRecents =>
      defaultTargetPlatform == TargetPlatform.android &&
      !_clearing &&
      !_disposed &&
      !hideFromRecentsBusy;
  bool get canSetHideFromRecents => canRefreshRecents && hideFromRecentsKnown;
  bool get supportsMacosServiceMaintenance =>
      defaultTargetPlatform == TargetPlatform.macOS &&
      _engine is MacosServiceClient;
  bool _macosServiceBusy = false;
  bool get macosServiceBusy => _macosServiceBusy;

  /// Claim the automatic prompt once, including across a cancelled setup and
  /// a new process. The install button remains available independently.
  Future<bool> claimMacosOnboardingInstallPrompt() async {
    if (!supportsMacosServiceMaintenance ||
        onboardingComplete ||
        onboardingStep != 1) {
      return false;
    }
    try {
      return await _writeOnboardingPreference((preferences) async {
        const key = 'onboarding_macos_service_prompted';
        if (onboardingStep != 1 ||
            onboardingComplete ||
            preferences.getBool(key) == true) {
          return false;
        }
        return preferences.setBool(key, true);
      }) ??
          false;
    } on Object {
      return false;
    }
  }

  Future<MacosServiceState> getMacosServiceState() async {
    final state = await (_engine as MacosServiceClient).getMacosServiceState();
    if (state.cleanupConfirmed &&
        lastError == strings.get('macos_agent_quit_failed')) {
      clearError();
    }
    return state;
  }

  Future<void> maintainMacosService(MacosServiceAction action) async {
    if (_macosServiceBusy ||
        _exitCleanup != null ||
        snapshot.isConnected ||
        snapshot.isTransitional) {
      throw const EngineException(
        'MACOS_AGENT_BUSY',
        'Disconnect before service maintenance.',
      );
    }
    final service = _engine as MacosServiceClient;
    _macosServiceBusy = true;
    _notifyListeners();
    try {
      await service.maintainMacosService(action);
      if (action == MacosServiceAction.install) {
        // Installation has already been verified by the native bridge. A
        // relaunch error must not ask the user to authorize installation again.
        try {
          await disconnectForExit();
          await service.relaunchMacosAppAfterCleanup();
        } on Object {
          throw const EngineException(
            'MACOS_SERVICE_RELAUNCH_FAILED',
            'The service is installed. Reopen GateRoute.',
          );
        }
      } else {
        await _refreshCapabilities();
      }
    } finally {
      _macosServiceBusy = false;
      _notifyListeners();
    }
  }

  bool get supportsLinuxServiceMaintenance =>
      defaultTargetPlatform == TargetPlatform.linux &&
      _engine is LinuxServiceClient;

  Future<LinuxServiceState> getLinuxServiceState() =>
      (_engine as LinuxServiceClient).getLinuxServiceState();

  Future<void> maintainLinuxService({required bool install}) async {
    await (_engine as LinuxServiceClient).maintainLinuxService(
      install: install,
    );
    await _refreshCapabilities();
  }

  bool get tunnelOutputSupported => switch (defaultTargetPlatform) {
    TargetPlatform.linux ||
    TargetPlatform.macOS => engineCapabilities?.vpn == true,
    _ => true,
  };
  bool get systemProxyOutputSupported => switch (defaultTargetPlatform) {
    TargetPlatform.linux ||
    TargetPlatform.macOS => engineCapabilities?.systemProxy == true,
    _ => true,
  };
  PerAppProxySettings perAppProxy = const PerAppProxySettings();
  int zeroTrustCallbackTicket = 0;
  Object? _zeroTrustCurrentOwner;
  Object? _zeroTrustNativeOwner;
  Future<void> _zeroTrustWork = Future<void>.value();
  bool _zeroTrustCleanupFailed = false;
  ThemePreference themePreference = ThemePreference.system;
  LocalePreference localePreference = LocalePreference.system;
  AppSection section = AppSection.home;
  EngineSnapshot _snapshot = const EngineSnapshot();
  EngineSnapshot get snapshot => _snapshot;
  set snapshot(EngineSnapshot value) {
    _setSnapshot(value);
  }

  void _setSnapshot(EngineSnapshot value, {bool observeQuality = true}) {
    _snapshotRevision++;
    final becameConnected = !_snapshot.isConnected && value.isConnected;
    // Probe results describe one network path. Every snapshot source (event
    // stream or polling) retires them when the session settles elsewhere.
    if (value.phase != _snapshot.phase &&
        (value.phase == ConnectionPhase.disconnected ||
            value.phase == ConnectionPhase.connected ||
            value.phase == ConnectionPhase.error)) {
      endpointSubscriptions.invalidateProbeResults();
    }
    final banner = _connectionBanner(value);
    _snapshot = value;
    if (value.isConnected || value.phase == ConnectionPhase.disconnected) {
      _proxyCleanupIntent = null;
      if (_lastErrorFromConnection) lastError = null;
    }
    if (becameConnected && initialized) {
      unawaited(maintainAdsRules());
      if (identityState(activeProfileId) == ProfileIdentityState.locked) {
        unawaited(
          _refreshProfileCatalog()
              .then((_) => _notifyListeners())
              .catchError((Object _) {}),
        );
      }
    }
    final errorKey = value.connectionErrorKey;
    if (errorKey != _dismissedConnectionErrorKey) {
      _dismissedConnectionErrorKey = null;
    }
    if (banner != null) {
      _setConnectionError(banner);
      _logConnectionSnapshot(value);
    } else if (value.phase != ConnectionPhase.error) {
      // A later failure deserves its own line, even when it repeats one that
      // was already logged before the connection came up.
      _loggedConnectionSnapshotKey = null;
    }
    quality.updateConnection(value, observeQuality: observeQuality);
  }

  NetworkQualitySnapshot? get networkQuality => quality.latest;
  set networkQuality(NetworkQualitySnapshot? value) {
    if (value != null) quality.accept(value);
  }

  EngineCapabilities? _engineCapabilities;
  EngineCapabilities? get engineCapabilities => _engineCapabilities;
  set engineCapabilities(EngineCapabilities? value) {
    _engineCapabilities = value;
    scenarios.setSupported(value?.connectionScenarios ?? false);
    endpointSubscriptions.setCapabilities(value);
    _syncScenarioVisibility();
    quality.setEnabled(value?.networkQuality ?? false);
    final newlySupported =
        !networkSettings.supported &&
        (value?.networkSettingsApplication ?? false);
    networkSettings.supported = value?.networkSettingsApplication ?? false;
    if (newlySupported) unawaited(networkSettings.refresh());
  }

  List<AppSection> get availableSections => const <AppSection>[
    AppSection.home,
    AppSection.profiles,
    AppSection.proxy,
    AppSection.settings,
  ];
  String? _lastError;
  bool _lastErrorFromConnection = false;
  String? _dismissedConnectionErrorKey;
  String? _loggedConnectionSnapshotKey;
  String? get lastError => _lastError;
  set lastError(String? value) {
    if (value != null && value != _lastError) {
      // The banner only shows a short generic line, so the stack is the one
      // piece of evidence that says which path raised it.
      GuiLog.instance.record('lastError', value, stack: StackTrace.current);
    }
    _lastError = value;
    _lastErrorFromConnection = false;
  }

  void _setConnectionError(String message) {
    lastError = message;
    _lastErrorFromConnection = true;
  }

  /// Whether the banner message describes the connection itself rather than
  /// an operation that happened to fail while the connection was down.
  bool get lastErrorIsConnection => _lastErrorFromConnection;

  String? _connectionBanner(EngineSnapshot next) {
    final key = next.connectionErrorKey;
    if (key == null || key == _dismissedConnectionErrorKey) return null;
    // An unchanged runtime failure must not replace a separate operation's
    // message, including during the status read following permission preflight.
    if (!_lastErrorFromConnection && key == snapshot.connectionErrorKey) {
      return null;
    }
    return userFacingFailure(
      strings,
      code: next.errorCode,
      details: next.warning,
      protonContext: next.failure?.sanitizedDetail,
    );
  }

  /// The banner is a translation; keep the snapshot's own words so a report
  /// names the failure class even when no catalogue title exists for it.
  void _logConnectionSnapshot(EngineSnapshot value) {
    final key = value.connectionErrorKey;
    if (key == null || key == _loggedConnectionSnapshotKey) return;
    _loggedConnectionSnapshotKey = key;
    GuiLog.instance.record(
      'connectionError',
      'code=${value.errorCode ?? '-'} retryable=${value.errorRetryable ?? '-'} '
      'failure=${value.failure?.code ?? '-'} '
      'detail=${value.failure?.sanitizedDetail ?? '-'} '
      'warning=${value.warning ?? '-'}',
    );
  }

  /// Preferences outlive the data folder. An uninstall that removed
  /// `%LOCALAPPDATA%\Gate` but left the preferences behind would otherwise
  /// reopen a configured-looking app whose engine has no state at all, so the
  /// onboarding flag only counts while the folder it describes still exists.
  bool _onboardingStateExists() {
    if (defaultTargetPlatform != TargetPlatform.windows) return true;
    final local = windowsLocalAppData();
    if (local == null) return true;
    return File(
      '$local${Platform.pathSeparator}Gate${Platform.pathSeparator}config.json',
    ).existsSync();
  }

  String? lastNotice;

  /// The notice a screen may show. A connection failure already explains itself
  /// in the warning banner, so the connection notice that led up to it is not
  /// stacked on top of the same event.
  String? get visibleNotice =>
      _lastError != null && _lastErrorFromConnection ? null : lastNotice;

  bool snapshotStreamDegraded = false;
  bool _userDisconnectedThisSession = false;
  UpdateCheckResult? updateResult;
  UpdateOperationPhase updatePhase = UpdateOperationPhase.idle;
  int updateDownloadedBytes = 0;
  int updateTotalBytes = 0;
  String? updateError;
  /// The outcome of the last manual update check, so the update card can
  /// report it next to the button that started it.
  String? updateCheckSummary;
  String? downloadedUpdatePath;
  GeoRulesList geoRules = const GeoRulesList();
  GeoRulesProgress? geoProgress;
  bool _geoOperationActive = false;
  bool get geoOperationActive => _geoOperationActive;
  Completer<void>? _geoIdle;
  final DateTime Function() _adsClock;
  _AdsRulesWork? _adsWork;
  Timer? _adsTimer;
  bool adsRulesBusy = false;
  bool adsRulesFailed = false;
  DateTime? get adsLastChecked {
    final value = _preferences?.getInt('ads_last_checked');
    return value == null ? null : DateTime.fromMillisecondsSinceEpoch(value);
  }

  bool get supportsLiveAds =>
      _engine is AdsRulesClient && (engineCapabilities?.liveAdsRules ?? false);
  List<GateProfile> profiles = <GateProfile>[GateProfile.defaultProfile()];
  String activeProfileId = GateProfile.defaultProfileId;
  Map<String, ProfileIdentityState> profileIdentityStates =
      <String, ProfileIdentityState>{};
  Map<String, ProfileIdentityStatus> profileIdentityStatuses =
      <String, ProfileIdentityStatus>{};

  Locale? _systemLocale;
  AppStrings get strings =>
      AppStrings(localePreference, systemLocale: _systemLocale);

  /// Keep system language changes in memory. The user's language preference
  /// stays "system", and desktop integrations receive the same catalog as UI.
  void noteSystemLocale(Locale locale) {
    if (_disposed || _systemLocale == locale) return;
    final previousCatalog = strings.catalogId;
    _systemLocale = locale;
    if (strings.catalogId != previousCatalog) _notifyListeners();
  }

  double? get updateProgress => updateTotalBytes <= 0
      ? null
      : (updateDownloadedBytes / updateTotalBytes).clamp(0.0, 1.0).toDouble();

  bool get updateOperationActive => switch (updatePhase) {
    UpdateOperationPhase.checking ||
    UpdateOperationPhase.downloading ||
    UpdateOperationPhase.verifying ||
    UpdateOperationPhase.installing => true,
    _ => false,
  };

  /// Where a check that never answered leaves the update card. A verified
  /// download outranks a fresh "available": re-checking while an update is
  /// already downloaded must not hide its install button when the server is
  /// unreachable.
  UpdateOperationPhase get _updatePhaseAfterFailedCheck {
    if (updateResult?.available != true) return UpdateOperationPhase.idle;
    if (downloadedUpdatePath != null) return UpdateOperationPhase.ready;
    return UpdateOperationPhase.available;
  }

  GateProfile sharedNetwork = GateProfile.defaultProfile();
  NetworkSettingsState? _acceptedSettings;
  bool _profilesLoaded = false;
  Future<void>? _profileLoadWork;
  String? _profileLoadError;
  bool _initialStatusLoaded = false;
  bool _startupAutoConnectChecked = false;
  Timer? _bootstrapRetryTimer;
  int _bootstrapRetryAttempt = 0;
  Future<void>? _bootstrapWork;
  int _bootstrapGeneration = 0;
  int _dataGeneration = 0;
  bool _clearing = false;
  final Map<String, int> _identityReconnectIntents = {};
  final Set<String> _managedAccountIds = {};
  final List<void Function()> _pendingAccountViews = [];

  GateProfile get activeProfile {
    final account = profiles.firstWhere(
      (profile) => profile.id == activeProfileId,
      orElse: GateProfile.defaultProfile,
    );
    return _hydrateAccount(account);
  }

  EndpointSubscriptionTier? get activeAccountSubscriptionTier =>
      accountSubscriptionTierFor(activeProfile.id);

  EndpointSubscriptionTier? accountSubscriptionTierFor(String accountId) {
    final identity = identityStatus(accountId);
    if (identity.provider == IdentityProvider.zeroTrust) {
      return EndpointSubscriptionTier.zeroTrust;
    }
    return switch (identity.licenseState) {
      LicenseState.free => EndpointSubscriptionTier.free,
      LicenseState.warpPlus => EndpointSubscriptionTier.plus,
      _ => null,
    };
  }

  GateProfile _hydrateAccount(GateProfile account) {
    final zeroTrust =
        identityStatus(account.id).provider == IdentityProvider.zeroTrust;
    final subCatalog = endpointSubscriptions.catalog;
    // The catalogue reports the Engine's latest binding for its active
    // account. It supersedes a cached account copy that may predate a
    // deactivate, delete or tier change performed outside a settings save.
    final catalogOwnsAccount =
        subCatalog != null && subCatalog.activeAccountId == account.id;
    final String? subId;
    if (zeroTrust) {
      subId = catalogOwnsAccount
          ? subCatalog.activeSubscriptionId
          : account.endpointSubscriptionId;
    } else if (accountSubscriptionTierFor(account.id) == null) {
      subId = null;
    } else if (catalogOwnsAccount) {
      subId = subCatalog.activeSubscriptionId;
    } else {
      subId = sharedNetwork.endpointSubscriptionId;
    }
    return sharedNetwork.copyWith(
      id: account.id,
      name: account.name,
      // The Engine keeps the underlying Automatic/Preset/Manual fallback in
      // shared storage and forces Custom only while a subscription is bound.
      endpointSelection: zeroTrust || subId != null
          ? EndpointSelection.custom
          : sharedNetwork.endpointSelection,
      endpointSubscriptionId: subId,
      clearEndpointSubscriptionId: subId == null,
      clearEndpointPresetRegion: subId != null,
      endpointIpv4: zeroTrust
          ? account.endpointIpv4
          : sharedNetwork.endpointIpv4,
      endpointIpv6: zeroTrust
          ? account.endpointIpv6
          : sharedNetwork.endpointIpv6,
    );
  }

  /// Warn for a saved override or a still-running custom session. A draft
  /// or a saved reset cannot describe what the active session is using.
  bool get hasCustomZeroTrustEndpointRisk {
    bool custom(GateProfile profile, {bool fallback = false}) {
      final identity = identityStatus(profile.id);
      if (identity.provider != IdentityProvider.zeroTrust) return false;
      if (profile.endpointSubscriptionId != null) return true;
      if (profile.endpointPresetRegion != null && !fallback) return false;
      final registeredV4 = InternetAddress.tryParse(
        identity.registeredEndpointIpv4,
      );
      final registeredV6 = InternetAddress.tryParse(
        identity.registeredEndpointIpv6,
      );
      if (registeredV4?.type != InternetAddressType.IPv4 ||
          registeredV6?.type != InternetAddressType.IPv6) {
        return false;
      }
      final v4 = InternetAddress.tryParse(profile.endpointIpv4);
      final v6 = InternetAddress.tryParse(profile.endpointIpv6);
      return v4 != null &&
          v6 != null &&
          (!listEquals(v4.rawAddress, registeredV4!.rawAddress) ||
              (!fallback &&
                  !listEquals(v6.rawAddress, registeredV6!.rawAddress)));
    }

    if (custom(activeProfile)) return true;
    final applied = networkSettings.state?.appliedProfile;
    return (snapshot.isConnected || snapshot.isTransitional) &&
        applied != null &&
        custom(
          applied,
          fallback: snapshot.endpointSource == 'manual_ipv4_fallback',
        );
  }

  void _captureSharedNetwork() {
    if (profiles.isEmpty) {
      sharedNetwork = GateProfile.defaultProfile();
      return;
    }
    final source = profiles.firstWhere(
      (profile) =>
          identityStatus(profile.id).provider != IdentityProvider.zeroTrust,
      orElse: () => profiles.first,
    );
    final zeroTrust =
        identityStatus(source.id).provider == IdentityProvider.zeroTrust;
    sharedNetwork = zeroTrust
        ? source.copyWith(
            endpointIpv4: GateProfile.defaultEndpointIpv4,
            endpointIpv6: GateProfile.defaultEndpointIpv6,
            // Zero Trust bindings are account-owned, never shared settings.
            clearEndpointSubscriptionId: true,
          )
        : source;
  }

  void _acceptNetworkSettings() {
    final state = networkSettings.state;
    if (identical(state, _acceptedSettings)) {
      _notifyListeners();
      return;
    }
    _acceptedSettings = state;
    scenarios.observeRuntime(state);
    scenarios.invalidate();
    final accountProfile = state?.storedProfile;
    if (accountProfile != null &&
        state?.persisted == true &&
        identityStatus(accountProfile.id).provider ==
            IdentityProvider.zeroTrust) {
      profiles = [
        for (final account in profiles)
          if (account.id == accountProfile.id)
            account.copyWith(
              endpointIpv4: accountProfile.endpointIpv4,
              endpointIpv6: accountProfile.endpointIpv6,
              endpointSubscriptionId: accountProfile.endpointSubscriptionId,
              clearEndpointSubscriptionId:
                  accountProfile.endpointSubscriptionId == null,
            )
          else
            account,
      ];
    }
    if (endpointSubscriptions.supported) {
      unawaited(endpointSubscriptions.refresh(force: true));
    }
    final stored = state?.sharedNetwork ?? state?.storedProfile;
    if (stored != null) {
      final managed =
          state?.sharedNetwork == null &&
          (_managedAccountIds.contains(stored.id) ||
              identityStatus(stored.id).provider == IdentityProvider.zeroTrust);
      sharedNetwork = managed
          ? stored.copyWith(
              endpointIpv4: sharedNetwork.endpointIpv4,
              endpointIpv6: sharedNetwork.endpointIpv6,
              endpointSubscriptionId: sharedNetwork.endpointSubscriptionId,
              clearEndpointSubscriptionId:
                  sharedNetwork.endpointSubscriptionId == null,
            )
          : stored;
    }
    _notifyListeners();
  }

  Future<void>? _initializationWork;
  String? startupError;

  /// Startup stage reached, mirroring [GuiStartupObservation]. It is shown to
  /// the user when startup stalls so a report names the step that stopped.
  int startupStage = 1;
  Timer? _startupWatchdog;

  Future<void> initialize() {
    // Widget rebuilds or a second caller must join the original startup. In
    // particular, metadata must not clear a catalog that already validated.
    final pending = _initializationWork;
    if (pending != null) {
      return pending;
    }
    late final Future<void> work;
    work = _runInitialization().whenComplete(() {
      if (identical(_initializationWork, work)) _initializationWork = null;
    });
    _initializationWork = work;
    return work;
  }

  Future<void> _runInitialization() async {
    // A platform call that never returns must not leave the shell on the
    // loading screen forever with no way out.
    _startupWatchdog?.cancel();
    _startupWatchdog = Timer(const Duration(seconds: 45), () {
      if (_disposed || startupError != null) return;
      startupError = _startupMessage(
        TimeoutException('startup watchdog'),
      );
      _notifyListeners();
    });
    try {
      await _initializeOnce();
      // The watchdog may have already told the user startup stalled; a late
      // success has to take that message back down.
      if (!_disposed && startupError != null) {
        startupError = null;
        _notifyListeners();
      }
    } on Object catch (error, stack) {
      GuiLog.instance.record(
        'startup',
        _startupMessage(error),
        detail: error,
        stack: stack,
      );
      if (_disposed) return;
      startupError = _startupMessage(error);
      _notifyListeners();
    } finally {
      _startupWatchdog?.cancel();
      _startupWatchdog = null;
    }
  }

  String _startupMessage(Object error) {
    final message = userFacingError(strings, error);
    if (startupStage <= 1) return message;
    return '$message [stage $startupStage]';
  }

  void markStartupStage(int stage, {bool failed = false}) {
    if (stage > startupStage) startupStage = stage;
    GuiStartupObservation.instance.mark(stage, failed: failed);
  }

  Future<void> _initializeOnce() async {
    final dataGeneration = _dataGeneration;
    startupError = null;
    _notifyListeners();
    _bootstrapGeneration++;
    // A preferences plugin that never answers is a hard stop: the profile
    // catalogue lives in it, so surface the stall instead of spinning.
    _preferences = await SharedPreferences.getInstance().timeout(
      const Duration(seconds: 10),
    );
    markStartupStage(3);
    if (_disposed || dataGeneration != _dataGeneration) return;
    adsRulesFailed = _preferences?.getBool('ads_check_failed') ?? false;
    onboardingComplete =
        (_preferences?.getBool('onboarding_complete') ?? false) &&
        _onboardingStateExists();
    onboardingTermsAccepted =
        _preferences?.getBool('onboarding_terms_accepted') ?? false;
    onboardingStep = (_preferences?.getInt('onboarding_step') ?? 0).clamp(0, 3);
    _onboardingProfileId = _preferences?.getString('onboarding_profile_id');
    updateChecksEnabled =
        _preferences?.getBool('update_checks_enabled') ?? true;
    themePreference = _enumByName(
      ThemePreference.values,
      _preferences?.getString('theme'),
      ThemePreference.system,
    );
    localePreference = _enumByName(
      LocalePreference.values,
      _preferences?.getString('locale'),
      LocalePreference.system,
    );
    final startupEngine = _engine;
    final progressiveStartup =
        defaultTargetPlatform == TargetPlatform.linux &&
        startupEngine is StartupProfileClient;
    if (progressiveStartup) {
      profileIdentitiesLoading = true;
      try {
        final catalog = await (startupEngine as StartupProfileClient)
            .readStartupProfiles();
        markStartupStage(5);
        if (_disposed || dataGeneration != _dataGeneration) return;
        profiles = catalog.profiles;
        activeProfileId = catalog.activeProfileId;
        // A metadata response is never evidence that credentials are usable.
        profileIdentityStates = {};
        profileIdentityStatuses = {};
        sharedNetwork = catalog.sharedNetwork ?? sharedNetwork;
      } on Object {
        // Keep the existing retry/error path when a sidecar cannot start.
        markStartupStage(5, failed: true);
      }
    } else {
      await _loadProfiles();
    }
    if (_disposed || dataGeneration != _dataGeneration) {
      return;
    }
    if (!onboardingComplete && !progressiveStartup) {
      await refreshOnboardingPermissions();
      await refreshInitialIdentityState();
      if (_disposed || dataGeneration != _dataGeneration) return;
    }
    try {
      final launchTarget = await _engine.consumeLaunchTarget();
      if (_disposed || dataGeneration != _dataGeneration) return;
      if (launchTarget == 'profiles') {
        openAccounts();
      }
    } on Object {
      // A launcher shortcut is optional and must not block initialization.
    }
    try {
      final platformPreferences = await _engine.platformPreferences();
      if (_disposed || dataGeneration != _dataGeneration) return;
      startOnBoot = platformPreferences.startOnBoot;
      closeToTray = platformPreferences.closeToTray;
      trayAvailable = platformPreferences.trayAvailable;
      hideFromRecents = platformPreferences.hideFromRecents;
      hideFromRecentsKnown = true;
    } on Object {
      if (_disposed || dataGeneration != _dataGeneration) return;
      if (defaultTargetPlatform == TargetPlatform.android) {
        recentsSettingsError = true;
        lastError = strings.get('hide_recents_failed');
      }
    }
    try {
      final perApp = await _engine.perAppProxy();
      if (_disposed || dataGeneration != _dataGeneration) return;
      perAppProxy = perApp;
    } on Object {
      perAppProxy = const PerAppProxySettings();
    }
    if (_engine.supportsSnapshotEvents) {
      unawaited(_subscribeToSnapshotEvents());
    }
    if (_disposed || dataGeneration != _dataGeneration) return;
    await _consumeBackupRestoreResult();
    if (_disposed || dataGeneration != _dataGeneration) return;
    initialized = true;
    markStartupStage(7);
    _notifyListeners();
    // Queue required startup reads before optional work on the serialized
    // desktop transport; an update host must not delay keyring validation.
    final bootstrap = _finishBootstrap();
    unawaited(diagnostics.restore(silent: true));
    unawaited(_updateDownloader.cleanupStale());
    if (updateChecksEnabled && !_startupUpdateCheckStarted) {
      _startupUpdateCheckStarted = true;
      unawaited(_checkForUpdates(manual: false, silent: true));
    }
    // Rendering can proceed after the deadline; a late bootstrap still checks
    // the user's current intent before it may auto-connect.
    await bootstrap.timeout(const Duration(seconds: 12), onTimeout: () {});
  }

  Future<void> _finishBootstrap() {
    final pending = _bootstrapWork;
    if (pending != null) return pending;
    final observation = _observationGeneration;
    late final Future<void> work;
    work = _bootstrapOnce().whenComplete(() {
      if (identical(_bootstrapWork, work)) {
        _bootstrapWork = null;
        if (!_disposed &&
            _observationVisible &&
            observation != _observationGeneration) {
          unawaited(_finishBootstrap());
        }
      }
    });
    _bootstrapWork = work;
    return work;
  }

  Future<void> _bootstrapOnce() async {
    final generation = _bootstrapGeneration;
    final intent = _connectionIntent;
    try {
      if (!_profilesLoaded) await _loadProfiles();
      if (!onboardingComplete &&
          defaultTargetPlatform == TargetPlatform.linux &&
          _engine is StartupProfileClient) {
        await refreshInitialIdentityState();
      }
      await Future.wait<void>([
        _refreshCapabilities(),
        refreshSnapshot(silent: true),
      ]);
      if (_disposed ||
          !_observationVisible ||
          generation != _bootstrapGeneration) {
        return;
      }
      final needsCapabilities =
          activeProfile.dataPlane == DataPlaneMode.l4Proxy ||
          activeProfile.tlsFingerprint != TlsFingerprint.defaultProfile ||
          activeProfile.vpnGate.enabled ||
          activeProfile.endpointPresetRegion != null ||
          (activeProfile.endpointSelection == EndpointSelection.automatic &&
              identityStatus(activeProfile.id).provider !=
                  IdentityProvider.zeroTrust);
      if (!_profilesLoaded ||
          !_initialStatusLoaded ||
          (needsCapabilities && engineCapabilities == null)) {
        _scheduleBootstrapRetry();
        return;
      }
      _bootstrapRetryTimer?.cancel();
      _bootstrapRetryTimer = null;
      _bootstrapRetryAttempt = 0;
      unawaited(maintainAdsRules());
      if (!_startupAutoConnectChecked) {
        _startupAutoConnectChecked = true;
        if (intent == _connectionIntent && _shouldAutoConnectOnStart()) {
          await connectOrDisconnect(background: true);
        }
      }
    } on Object {
      if (!_disposed && generation == _bootstrapGeneration) {
        _scheduleBootstrapRetry();
      }
    }
  }

  void _scheduleBootstrapRetry() {
    _bootstrapRetryTimer?.cancel();
    if (_disposed || !_observationVisible) return;
    // A configuration the engine refuses is permanent until the user fixes it,
    // so retrying twice a second only restarts the engine in a loop. Back off
    // and stop once the failure is clearly not transient.
    if (_bootstrapRetryAttempt >= _bootstrapRetryLimit) return;
    final seconds = 2 << _bootstrapRetryAttempt.clamp(0, 4);
    final delay = Duration(seconds: seconds > _bootstrapRetryCapSeconds
        ? _bootstrapRetryCapSeconds
        : seconds);
    _bootstrapRetryAttempt += 1;
    _bootstrapRetryTimer = Timer(delay, () {
      _bootstrapRetryTimer = null;
      if (!_disposed && _observationVisible) unawaited(_finishBootstrap());
    });
  }

  Future<void> _ensureConnectionInputs() async {
    if (!_profilesLoaded) await _loadProfiles();
    if (!_profilesLoaded) {
      throw const EngineException(
        'ENGINE_UNAVAILABLE',
        'The saved accounts are not available.',
      );
    }
    if (engineCapabilities == null) await _refreshCapabilities();
  }

  bool _shouldAutoConnectOnStart() {
    return onboardingComplete &&
        !_userDisconnectedThisSession &&
        activeProfile.autoConnect &&
        identityState(activeProfile.id) == ProfileIdentityState.ready &&
        !snapshot.isConnected &&
        !snapshot.isTransitional;
  }

  Future<void> _loadProfiles() {
    final pending = _profileLoadWork;
    if (pending != null) return pending;
    if (defaultTargetPlatform == TargetPlatform.linux &&
        _engine is StartupProfileClient) {
      profileIdentitiesLoading = true;
      _notifyListeners();
    }
    final generation = _dataGeneration;
    late final Future<void> work;
    work = _loadProfilesOnce().whenComplete(() {
      if (identical(_profileLoadWork, work)) _profileLoadWork = null;
      if (!_disposed && generation == _dataGeneration) {
        profileIdentitiesLoading = false;
        _notifyListeners();
      }
    });
    _profileLoadWork = work;
    return work;
  }

  Future<void> _loadProfilesOnce() async {
    final generation = _bootstrapGeneration;
    final preferences = _preferences;
    final raw = preferences?.getString(_profilesKey);
    var legacyProfiles = <GateProfile>[GateProfile.defaultProfile()];
    var legacyActiveProfileId = legacyProfiles.first.id;
    if (preferences != null && raw != null) {
      try {
        if (utf8.encode(raw).length > _maximumProfilePayloadBytes) {
          throw const FormatException('Profile data exceeds the safety limit');
        }
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic> ||
            decoded['schema_version'] != _profileSchemaVersion ||
            decoded['profiles'] is! List) {
          throw const FormatException('Unsupported profile schema');
        }
        final decodedProfiles = (decoded['profiles'] as List<dynamic>)
            .map((value) {
              if (value is! Map) {
                throw const FormatException('Invalid profile entry');
              }
              return GateProfile.fromMap(Map<String, Object?>.from(value));
            })
            .toList(growable: false);
        if (decodedProfiles.isEmpty || decodedProfiles.length > 128) {
          throw const FormatException('Invalid profile count');
        }
        final ids = decodedProfiles.map((profile) => profile.id).toSet();
        if (ids.length != decodedProfiles.length) {
          throw const FormatException('Duplicate profile ID');
        }
        final active = decoded['active_profile_id'];
        if (active is! String || !ids.contains(active)) {
          throw const FormatException('Active profile is missing');
        }
        legacyProfiles = decodedProfiles;
        legacyActiveProfileId = active;
      } on Object {
        await preferences.setString(_corruptProfilesBackupKey, raw);
        await preferences.remove(_profilesKey);
        lastError = strings.get('accounts_reset');
      }
    }

    if (!profileIdentitiesLoading) {
      profiles = legacyProfiles;
      activeProfileId = legacyActiveProfileId;
    }
    try {
      // The engine handshake carries no timeout of its own; a stalled spawn
      // must degrade to the local profile catalogue instead of freezing the
      // loader.
      final catalog = await _engine
          .importLegacyProfiles(legacyProfiles, legacyActiveProfileId)
          .timeout(const Duration(seconds: 45));
      if (_disposed || generation != _bootstrapGeneration) return;
      _profilesLoaded = true;
      if (lastError == _profileLoadError) lastError = null;
      _profileLoadError = null;
      profiles = catalog.profiles;
      activeProfileId = catalog.activeProfileId;
      profileIdentityStates = catalog.identityStates;
      profileIdentityStatuses = catalog.identityStatuses;
      _captureSharedNetwork();
      sharedNetwork = catalog.sharedNetwork ?? sharedNetwork;
      _rememberManagedAccounts();
      if (preferences?.containsKey(_profilesKey) ?? false) {
        await preferences?.remove(_profilesKey);
      }
      markStartupStage(6);
    } on Object catch (error, stack) {
      // A profile load that fails here leaves the onboarding banner generic,
      // so record what actually broke before the message replaces it.
      GuiLog.instance.record(
        'profile-load',
        userFacingError(strings, error),
        detail: error,
        stack: stack,
      );
      markStartupStage(6, failed: true);
      if (!_disposed &&
          generation == _bootstrapGeneration &&
          lastError == null) {
        lastError = _profileLoadError = userFacingError(strings, error);
      }
    }
  }

  T _enumByName<T extends Enum>(List<T> values, String? name, T fallback) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    return fallback;
  }

  void selectSection(AppSection value) {
    if (!availableSections.contains(value)) return;
    section = value;
    _syncScenarioVisibility();
    _notifyListeners();
  }

  Future<void> _refreshCapabilities() async {
    final generation = _dataGeneration;
    try {
      final value = await _engine.getCapabilities();
      if (!_disposed &&
          generation == _dataGeneration &&
          !_clearing &&
          value != null) {
        engineCapabilities = value;
        _notifyListeners();
      }
    } on Object {
      // Older engines have no optional quality surface.
    }
  }

  Future<bool> finishOnboarding({
    IdentityProvisioningMethod method = IdentityProvisioningMethod.register,
    String? licenseKey,
    String? teamName,
    String? callbackUri,
    IdentityConfigurationFile? configuration,
  }) async {
    if (_disposed || _clearing || _onboardingSubmitting) return false;
    if (!onboardingTermsAccepted) {
      lastError = strings.get('terms_accept');
      _notifyListeners();
      return false;
    }
    final generation = _dataGeneration;
    final engine = _engine;
    if (engine is! InitialIdentityClient) {
      onboardingPhase = OnboardingPhase.unavailable;
      lastError = strings.get('onboarding_unavailable');
      _notifyListeners();
      return false;
    }
    _onboardingSubmitting = true;
    final submissionToken = Object();
    _onboardingSubmissionToken = submissionToken;
    try {
      return await _run(() async {
            if (_disposed || generation != _dataGeneration || _clearing) return;
            if (!await _checkInitialIdentityForUserAction()) return;
            if (initialIdentityState?.phase == InitialIdentityPhase.pending) {
              return;
            }
            if ((onboardingPhase == OnboardingPhase.interrupted ||
                    onboardingPhase == OnboardingPhase.failed) &&
                initialIdentityState?.operationId.isNotEmpty == true) {
              final previous = initialIdentityState!;
              final profile = profiles.firstWhere(
                (profile) => profile.id == previous.profileId,
              );
              final resumed = await (engine as InitialIdentityClient)
                  .initializeIdentity(
                    profile,
                    operationId: previous.operationId,
                    method: IdentityProvisioningMethod.register,
                    resumeOnly: true,
                  );
              if (_disposed || generation != _dataGeneration || _clearing) {
                return;
              }
              _acceptInitialIdentityState(resumed, profile.id);
              if (resumed.phase == InitialIdentityPhase.failed &&
                  const {
                    'INITIAL_IDENTITY_REPAIR_REQUIRED',
                    'INITIAL_IDENTITY_CLEANUP_REQUIRED',
                  }.contains(resumed.errorCode)) {
                return;
              }
            }
            if (onboardingPhase != OnboardingPhase.ready) {
              if (onboardingPhase == OnboardingPhase.reconciling ||
                  onboardingPhase == OnboardingPhase.unavailable) {
                return;
              }
              // An unusable file fails here, before any setup state changes.
              if (method == IdentityProvisioningMethod.importConfig) {
                _configurationClient(configuration);
              }
              final profileId = _onboardingProfileId ?? activeProfileId;
              final profile = profiles.firstWhere(
                (profile) => profile.id == profileId,
              );
              final savedProfile = await _writeOnboardingPreference(
                (preferences) =>
                    preferences.setString('onboarding_profile_id', profileId),
              );
              if (_disposed || generation != _dataGeneration || _clearing) {
                return;
              }
              if (savedProfile == null) return;
              if (!savedProfile) {
                throw const EngineException(
                  'LOCAL_PREFERENCES_FAILED',
                  'Setup could not be saved.',
                );
              }
              _onboardingProfileId = profileId;
              _onboardingOperationId = _newUuidV4();
              onboardingPhase = OnboardingPhase.submitting;
              _notifyListeners();
              try {
                final operationId = _onboardingOperationId!;
                final state = method == IdentityProvisioningMethod.importConfig
                    ? await _configurationClient(
                        configuration,
                      ).initializeIdentityFromConfiguration(
                        profile,
                        operationId: operationId,
                        file: configuration!,
                        teamName: teamName,
                      )
                    : await (engine as InitialIdentityClient)
                          .initializeIdentity(
                            profile,
                            operationId: operationId,
                            method: method,
                            licenseKey: licenseKey,
                            teamName: teamName,
                            callbackUri: callbackUri,
                          );
                if (_disposed || generation != _dataGeneration || _clearing) {
                  return;
                }
                _acceptInitialIdentityState(state, profileId);
              } on Object {
                if (_disposed || generation != _dataGeneration || _clearing) {
                  return;
                }
                // A failed IPC response cannot establish that a mutating request failed.
                onboardingPhase = OnboardingPhase.reconciling;
                if (!await refreshInitialIdentityState()) {
                  _scheduleOnboardingPoll();
                  return;
                }
                if (initialIdentityState?.phase ==
                    InitialIdentityPhase.pending) {
                  return;
                }
                if (onboardingPhase != OnboardingPhase.ready) rethrow;
              }
              if (onboardingPhase != OnboardingPhase.ready) return;
            }
            if (initialIdentityState?.reused == true &&
                initialIdentityState!.operationId.isNotEmpty) {
              final profileId = initialIdentityState!.profileId;
              final profile = profiles.firstWhere(
                (profile) => profile.id == profileId,
              );
              final confirmed = await (engine as InitialIdentityClient)
                  .initializeIdentity(
                    profile,
                    operationId: initialIdentityState!.operationId,
                    method: IdentityProvisioningMethod.register,
                    resumeOnly: true,
                  );
              if (_disposed || generation != _dataGeneration || _clearing) {
                return;
              }
              _acceptInitialIdentityState(confirmed, profileId);
              if (onboardingPhase != OnboardingPhase.ready) return;
            }
            await _refreshProfileCatalog();
            if (_disposed || generation != _dataGeneration || _clearing) return;
            final saved = await _writeOnboardingPreference(
              (preferences) =>
                  onboardingCompletionWriter?.call() ??
                  preferences.setBool('onboarding_complete', true),
            );
            if (_disposed || generation != _dataGeneration || _clearing) return;
            if (saved == null) return;
            if (!saved) {
              throw const EngineException(
                'LOCAL_PREFERENCES_FAILED',
                'Setup could not be saved.',
              );
            }
            onboardingComplete = true;
            _onboardingPollTimer?.cancel();
          }, affectsConnection: false) &&
          onboardingComplete;
    } finally {
      if (generation == _dataGeneration &&
          identical(_onboardingSubmissionToken, submissionToken)) {
        _onboardingSubmitting = false;
        _onboardingSubmissionToken = null;
      }
      _notifyListeners();
    }
  }

  /// Returns null when the write was dropped because the app was disposed or a
  /// data clear is in flight. Callers treat a null as "nothing to save", never
  /// as a failure: reporting it as one put a "Setup failed" banner in front of
  /// users whose setup had not failed.
  ///
  /// The write deliberately uses the generation that is current when it runs,
  /// not the one captured by the caller. Onboarding progress is not tied to the
  /// profile catalogue, so a reload that happened while the step was being
  /// saved must not throw the step away — that is how a user who had already
  /// picked a step was sent back to the first one.
  Future<bool?> _writeOnboardingPreference(
    Future<bool> Function(SharedPreferences preferences) write,
  ) {
    final work = _onboardingPreferenceWrites.then((_) async {
      if (_disposed || _clearing) return null;
      final preferences = _preferences ??=
          await SharedPreferences.getInstance();
      if (_disposed || _clearing) return null;
      return await write(preferences);
    });
    _onboardingPreferenceWrites = work.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return work;
  }

  Future<bool> setOnboardingTermsAccepted(bool accepted) async {
    if (_disposed || _clearing) return false;
    final generation = _dataGeneration;
    try {
      final saved = await _writeOnboardingPreference(
        (preferences) =>
            preferences.setBool('onboarding_terms_accepted', accepted),
      );
      if (_disposed || generation != _dataGeneration || _clearing) return false;
      if (saved == null) return false;
      if (saved) {
        onboardingTermsAccepted = accepted;
      } else {
        lastError = strings.get('operation_failed');
      }
      _notifyListeners();
      return saved;
    } on Object catch (error) {
      if (_disposed || generation != _dataGeneration || _clearing) return false;
      lastError = userFacingError(strings, error);
      _notifyListeners();
      return false;
    }
  }

  Future<void> setOnboardingStep(int step) async {
    if (_disposed || _clearing) return;
    final generation = _dataGeneration;
    onboardingStep = step.clamp(0, 3);
    final savedStep = onboardingStep;
    try {
      final saved = await _writeOnboardingPreference(
        (preferences) => preferences.setInt('onboarding_step', savedStep),
      );
      if (_disposed || generation != _dataGeneration || _clearing) return;
      if (saved == false) {
        lastError = strings.get('operation_failed');
      }
    } on Object catch (error) {
      if (!_disposed && generation == _dataGeneration && !_clearing) {
        lastError = userFacingError(strings, error);
      }
    }
    if (!_disposed && generation == _dataGeneration && !_clearing) {
      _notifyListeners();
    }
  }

  Future<void> refreshOnboardingPermissions() async {
    if (!requiresOnboardingPermissions || _disposed || _clearing) return;
    final generation = _dataGeneration;
    final engine = _engine;
    if (engine is! OnboardingPermissionsClient) return;
    try {
      final value = await (engine as OnboardingPermissionsClient)
          .getOnboardingPermissions();
      if (_disposed || generation != _dataGeneration || _clearing) return;
      onboardingPermissions = value;
      _notifyListeners();
    } on Object catch (error) {
      if (_disposed || generation != _dataGeneration || _clearing) return;
      onboardingPermissions = null;
      lastError = userFacingError(strings, error);
      _notifyListeners();
    }
  }

  Future<bool> prepareOnboardingPermissions() async {
    if (_disposed || _clearing || onboardingPermissionsBusy) return false;
    final engine = _engine;
    if (!requiresOnboardingPermissions) return true;
    if (engine is! OnboardingPermissionsClient) return false;
    final generation = _dataGeneration;
    onboardingPermissionsBusy = true;
    lastError = null;
    _notifyListeners();
    try {
      final state = await (engine as OnboardingPermissionsClient)
          .prepareOnboardingPermissions();
      if (_disposed || generation != _dataGeneration || _clearing) return false;
      onboardingPermissions = state;
      return true;
    } on Object catch (error) {
      if (_disposed || generation != _dataGeneration || _clearing) return false;
      lastError = userFacingError(strings, error);
      return false;
    } finally {
      if (generation == _dataGeneration) onboardingPermissionsBusy = false;
      _notifyListeners();
    }
  }

  Future<bool> refreshInitialIdentityState() {
    final pending = _initialIdentityRefresh;
    if (pending != null) return pending;
    late final Future<bool> work;
    work = _readInitialIdentityState().whenComplete(() {
      if (identical(work, _initialIdentityRefresh)) {
        _initialIdentityRefresh = null;
      }
    });
    _initialIdentityRefresh = work;
    return work;
  }

  Future<bool> _checkInitialIdentityForUserAction() async {
    if (defaultTargetPlatform == TargetPlatform.macOS &&
        _engine is MacosKeychainClient) {
      await _initialIdentityRefresh;
      return _readInitialIdentityState(allowKeychainInteraction: true);
    }
    return refreshInitialIdentityState();
  }

  Future<bool> resumeInitialIdentityState() async {
    if (_disposed || _clearing || busy || _onboardingSubmitting) return false;
    if (!await _checkInitialIdentityForUserAction()) return false;
    final state = initialIdentityState;
    final engine = _engine;
    if (state == null ||
        state.operationId.isEmpty ||
        state.phase == InitialIdentityPhase.pending ||
        engine is! InitialIdentityClient ||
        !onboardingTermsAccepted) {
      return true;
    }
    final generation = _dataGeneration;
    return _run(() async {
      final profile = profiles.firstWhere(
        (profile) => profile.id == state.profileId,
      );
      final resumed = await (engine as InitialIdentityClient)
          .initializeIdentity(
            profile,
            operationId: state.operationId,
            method: IdentityProvisioningMethod.register,
            resumeOnly: true,
          );
      if (_disposed || generation != _dataGeneration || _clearing) return;
      _acceptInitialIdentityState(resumed, profile.id);
      if (resumed.phase == InitialIdentityPhase.completed) {
        await _refreshProfileCatalog();
      }
    }, affectsConnection: false);
  }

  Future<bool> _readInitialIdentityState({
    bool allowKeychainInteraction = false,
  }) async {
    final engine = _engine;
    if (_disposed || _clearing || onboardingComplete) return false;
    if (engine is! InitialIdentityClient) {
      onboardingPhase = OnboardingPhase.unavailable;
      _notifyListeners();
      return false;
    }
    final generation = _dataGeneration;
    final profileId = _onboardingProfileId ?? activeProfileId;
    try {
      final state = allowKeychainInteraction && engine is MacosKeychainClient
          ? await (engine as MacosKeychainClient).getInitialIdentityState(
              profileId,
              allowKeychainInteraction: true,
            )
          : await (engine as InitialIdentityClient).getInitialIdentityState(
              profileId,
            );
      if (_disposed || generation != _dataGeneration || _clearing) return false;
      _acceptInitialIdentityState(state, profileId);
      if (state.phase == InitialIdentityPhase.completed) {
        await _refreshProfileCatalog();
        if (_disposed || generation != _dataGeneration || _clearing) {
          return false;
        }
      }
      _notifyListeners();
      return true;
    } on Object catch (error) {
      if (_disposed || generation != _dataGeneration || _clearing) return false;
      if (error is EngineException &&
          const {
            'PROFILE_NOT_FOUND',
            'INITIAL_IDENTITY_STATE_FAILED',
          }.contains(error.code)) {
        try {
          await _refreshProfileCatalog().timeout(const Duration(seconds: 5));
          if (_disposed || generation != _dataGeneration || _clearing) {
            return false;
          }
          if (!profiles.any((profile) => profile.id == profileId)) {
            final removed = await _writeOnboardingPreference((
              preferences,
            ) async {
              return await preferences.remove('onboarding_profile_id') &&
                  await preferences.setInt('onboarding_step', 0);
            });
            if (_disposed || generation != _dataGeneration || _clearing) {
              return false;
            }
            if (removed == null) return false;
            if (!removed) {
              throw const EngineException(
                'LOCAL_PREFERENCES_FAILED',
                'Setup could not be saved.',
              );
            }
            _onboardingProfileId = null;
            _onboardingOperationId = null;
            initialIdentityState = null;
            onboardingStep = 0;
            _onboardingPollTimer?.cancel();
            await _readInitialIdentityState();
            if (_disposed || generation != _dataGeneration || _clearing) {
              return false;
            }
            lastError = strings.get('onboarding_interrupted');
            _notifyListeners();
            // A Finish action for a removed account cannot target its replacement.
            return false;
          }
        } on Object {
          // An unavailable catalog never establishes that an account was deleted.
        }
      }
      final unsupported =
          error is EngineException &&
          const {
            'INITIAL_IDENTITY_UNSUPPORTED',
            'ENGINE_UNAVAILABLE',
            'INVALID_REQUEST',
          }.contains(error.code);
      onboardingPhase = unsupported
          ? OnboardingPhase.unavailable
          : OnboardingPhase.reconciling;
      lastError = unsupported
          ? strings.get('onboarding_unavailable')
          : userFacingError(strings, error);
      if (error is EngineException &&
          error.code == 'MACOS_KEYCHAIN_ACCESS_REQUIRED') {
        _onboardingPollTimer?.cancel();
      } else if (!unsupported) {
        _scheduleOnboardingPoll();
      }
      _notifyListeners();
      return false;
    }
  }

  void _acceptInitialIdentityState(
    InitialIdentityState state,
    String profileId,
  ) {
    if (state.profileId != profileId) {
      throw const FormatException('Setup account mismatch');
    }
    initialIdentityState = state;
    _onboardingProfileId = profileId;
    _onboardingOperationId = state.operationId.isEmpty
        ? null
        : state.operationId;
    onboardingPhase = switch (state.phase) {
      InitialIdentityPhase.idle => OnboardingPhase.idle,
      InitialIdentityPhase.pending => OnboardingPhase.reconciling,
      InitialIdentityPhase.interrupted => OnboardingPhase.interrupted,
      InitialIdentityPhase.completed => OnboardingPhase.ready,
      InitialIdentityPhase.failed => OnboardingPhase.failed,
    };
    if (state.phase == InitialIdentityPhase.failed &&
        state.errorCode.isNotEmpty) {
      lastError = userFacingFailure(strings, code: state.errorCode);
    }
    if (state.phase == InitialIdentityPhase.pending) {
      _scheduleOnboardingPoll();
    } else {
      _onboardingPollTimer?.cancel();
    }
    _notifyListeners();
  }

  void _scheduleOnboardingPoll() {
    _onboardingPollTimer?.cancel();
    _onboardingPollTimer = Timer(const Duration(seconds: 2), () {
      if (!_disposed && !_clearing && !onboardingComplete) {
        unawaited(refreshInitialIdentityState());
      }
    });
  }

  void _requireDataPlaneCapability(GateProfile profile) {
    if (profile.tlsFingerprint != TlsFingerprint.defaultProfile &&
        !(engineCapabilities?.tlsFingerprints.contains(
              profile.tlsFingerprint,
            ) ??
            false)) {
      throw EngineException(
        'TLS_FINGERPRINT_UNSUPPORTED',
        strings.get('tls_fingerprint_unsupported'),
      );
    }
    if (profile.endpointPresetRegion != null &&
        !(engineCapabilities?.endpointPresets ?? false)) {
      throw EngineException(
        'ENDPOINT_PRESETS_UNSUPPORTED',
        strings.get('endpoint_preset_unsupported'),
      );
    }
    if (profile.endpointSelection == EndpointSelection.automatic &&
        identityStatus(profile.id).provider != IdentityProvider.zeroTrust &&
        !(engineCapabilities?.automaticEndpoints ?? false)) {
      throw EngineException(
        'AUTOMATIC_ENDPOINTS_UNSUPPORTED',
        strings.get('endpoint_unsupported'),
      );
    }
    if (profile.vpnGate.enabled && !(engineCapabilities?.vpnGateTcp ?? false)) {
      throw EngineException('VPN_GATE_UNSUPPORTED', strings.vpnGateUnsupported);
    }
    if (profile.dataPlane == DataPlaneMode.l4Proxy &&
        !(engineCapabilities?.l4Available ?? false)) {
      throw EngineException('L4_UNSUPPORTED', strings.get('l4_unsupported'));
    }
  }

  bool get needsDisconnectCleanup => _needsDisconnectCleanup(snapshot);

  bool _needsDisconnectCleanup(EngineSnapshot value) =>
      value.needsDisconnectCleanup ||
      (_proxyCleanupIntent == _connectionIntent &&
          value.phase == ConnectionPhase.error &&
          value.errorCode != 'WINDOWS_RECOVERY_BLOCKED');

  bool _connectionErrorNeedsReadback(EngineSnapshot value) {
    final code = value.errorCode ?? '';
    return _verifyConnectionErrorsAfterCancel &&
        value.phase == ConnectionPhase.error &&
        (snapshot.phase != ConnectionPhase.error ||
            value.connectionErrorKey != snapshot.connectionErrorKey) &&
        !_needsDisconnectCleanup(value) &&
        !code.startsWith('WINDOWS_RECOVERY_') &&
        !code.startsWith('SYSTEM_PROXY_') &&
        code != 'MACOS_PROXY_AGENT_REQUIRED';
  }

  bool get canDisconnectProtectedError =>
      snapshot.phase == ConnectionPhase.error &&
      snapshot.errorCode != 'WINDOWS_RECOVERY_BLOCKED' &&
      (snapshot.killSwitchState == 'active' ||
          snapshot.killSwitchState == 'error' ||
          snapshot.tunnelInterfacePresent ||
          needsDisconnectCleanup);

  bool get connectionActionDisconnects =>
      snapshot.isConnected ||
      snapshot.isTransitional ||
      hasPendingConnectionStart ||
      canDisconnectProtectedError;

  Future<void> disconnect() async {
    if (_exitCleanup != null ||
        snapshot.phase == ConnectionPhase.disconnecting) {
      return;
    }
    if (!snapshot.isConnected &&
        !snapshot.isTransitional &&
        !hasPendingConnectionStart &&
        !canDisconnectProtectedError) {
      return;
    }
    _verifyConnectionErrorsAfterCancel =
        snapshot.isTransitional || hasPendingConnectionStart;
    final retryingProxyCleanup = _proxyCleanupIntent == _connectionIntent;
    final stop = _ConnectionCommand(
      ++_connectionIntent,
      _pendingConnection?.latest ?? snapshot,
      stopping: true,
    );
    if (retryingProxyCleanup) _proxyCleanupIntent = stop.intent;
    _pendingConnection = stop;
    _dismissedConnectionErrorKey = null;
    snapshot = EngineSnapshot(
      phase: ConnectionPhase.disconnecting,
      vpnGate: snapshot.vpnGate,
      chainExit: snapshot.chainExit,
      killSwitchState: snapshot.killSwitchState,
      tunnelInterfacePresent: snapshot.tunnelInterfacePresent,
      platformLockdown: snapshot.platformLockdown,
      alwaysOn: snapshot.alwaysOn,
    );
    await _run(
      () async {
        _userDisconnectedThisSession = true;
        stop.dispatch();
        await _acceptConnectionReply(stop, await _engine.disconnect());
        if (stop.intent != _connectionIntent) return;
        if (snapshot.phase == ConnectionPhase.disconnected &&
            !snapshotStreamDegraded) {
          _stopPolling();
        } else if (!_engine.supportsSnapshotEvents || snapshotStreamDegraded) {
          _startPolling(force: snapshotStreamDegraded);
        }
      },
      connectionIntent: stop.intent,
      connectionCommand: stop,
    );
  }

  Future<void> connectOrDisconnect({bool background = false}) async {
    if (!connectionActionEnabled) return;
    if (snapshot.isConnected ||
        snapshot.isTransitional ||
        hasPendingConnectionStart ||
        needsDisconnectCleanup) {
      await disconnect();
      return;
    }
    await _startConnection(retry: false, background: background);
  }

  Future<void> retry() =>
      needsDisconnectCleanup ? disconnect() : _startConnection(retry: true);

  Future<void> _startConnection({
    required bool retry,
    bool background = false,
  }) async {
    if (_disposed || _clearing || _exitCleanup != null) return;
    final start = _ConnectionCommand(
      ++_connectionIntent,
      _pendingConnection?.latest ?? snapshot,
    );
    _pendingConnection = start;
    _dismissedConnectionErrorKey = null;
    snapshot = EngineSnapshot(
      phase: retry && snapshot.phase == ConnectionPhase.degraded
          ? ConnectionPhase.reconnecting
          : ConnectionPhase.preparing,
      sessionCongestionControl: retry
          ? snapshot.sessionCongestionControl
          : null,
      dataPlane: retry ? snapshot.dataPlane : null,
      l4: retry ? snapshot.l4 : null,
      vpnGate: snapshot.vpnGate,
      chainExit: snapshot.chainExit,
      killSwitchState: snapshot.killSwitchState,
      tunnelInterfacePresent: snapshot.tunnelInterfacePresent,
      platformLockdown: snapshot.platformLockdown,
      alwaysOn: snapshot.alwaysOn,
    );
    final success = await _run(
      () => withControlOperation(() async {
        await _ensureConnectionInputs();
        if (start.intent != _connectionIntent) return;
        await flushProfileWrites();
        if (!await scenarios.synchronizeActivation()) {
          throw EngineException(
            'SCENARIO_ACTIVATION_UNCONFIRMED',
            strings.get('scenario_confirm_before_connect'),
          );
        }
        if (start.intent != _connectionIntent) return;
        if (!retry && !identityState(activeProfile.id).canConnect) {
          throw const EngineException(
            'IDENTITY_SETUP_REQUIRED',
            'This profile needs a valid Consumer WARP identity before it can connect.',
          );
        }
        _requireDataPlaneCapability(activeProfile);
        start.dispatch();
        final EngineSnapshot reply;
        final engine = _engine;
        if (retry) {
          reply = await engine.retry();
        } else if (background &&
            defaultTargetPlatform == TargetPlatform.macOS &&
            engine is MacosKeychainClient) {
          reply = await (engine as MacosKeychainClient).connect(
            activeProfile,
            background: true,
          );
        } else {
          reply = await engine.connect(activeProfile);
        }
        await _acceptConnectionReply(start, reply);
      }),
      connectionIntent: start.intent,
      connectionCommand: start,
    );
    if (success &&
        start.intent == _connectionIntent &&
        (snapshot.isConnected || snapshot.isTransitional) &&
        (!_engine.supportsSnapshotEvents || snapshotStreamDegraded)) {
      _startPolling(force: snapshotStreamDegraded);
    }
  }

  Future<void> _acceptConnectionReply(
    _ConnectionCommand command,
    EngineSnapshot reply,
  ) async {
    if (command.intent != _connectionIntent) return;
    command.acknowledged = true;
    final observed = command.afterDispatch;
    // Retire polls initiated before this acknowledgement. Both control reads
    // and stream events can carry a newer state than the command's reply.
    _snapshotRevision++;
    if (observed == null || observed == reply) {
      command.latest = observed ?? reply;
      snapshot = command.latest;
      return;
    }
    if (!command.sawChange) {
      command.latest = command.stopping && _needsDisconnectCleanup(observed)
          ? observed
          : reply;
      snapshot = command.latest;
    }

    // These channels share no sequence number. Read after the reply instead
    // of inferring chronology from Connected, Disconnected or Error.
    _notifyListeners();
    final observations = command.acceptedObservations;
    try {
      final confirmed = await _engine.snapshot();
      if (command.intent == _connectionIntent &&
          command.acceptedObservations == observations) {
        command.latest = confirmed;
        snapshot = confirmed;
      }
    } on Exception {
      // Keep the accepted reply or the latest independent observation.
    }
  }

  Future<void> disconnectForExit() {
    final pending = _exitCleanup;
    if (pending != null) return pending;
    late final Future<void> cleanup;
    cleanup = _disconnectForExit().whenComplete(() {
      if (identical(_exitCleanup, cleanup)) _exitCleanup = null;
      _notifyListeners();
    });
    _exitCleanup = cleanup;
    _notifyListeners();
    return cleanup;
  }

  Future<void> _disconnectForExit() async {
    _connectionIntent++;
    // Quitting must retire an in-flight update operation before the engine is
    // stopped: a download is not registered in _pendingOperations, so without
    // this it would keep writing after the exit cleanup finished.
    _updateCancellation?.cancel();
    _updateOperationGeneration++;
    if (updatePhase == UpdateOperationPhase.downloading ||
        updatePhase == UpdateOperationPhase.verifying) {
      updatePhase = UpdateOperationPhase.idle;
    }
    await _onboardingPreferenceWrites;
    await LinuxPreferencesStore.flushPending();
    // Some accepted account writes (for example identity changes) run outside
    // the settings queue. New operations are fenced while these settle.
    await Future.wait(_pendingOperations.map((operation) => operation.future));
    // Account and network edits share a queue above the Engine's RPC queue.
    // Drain already queued edits before the final stop can overtake them.
    await flushProfileWrites();
    final requiresCleanupConfirmation =
        defaultTargetPlatform == TargetPlatform.macOS;
    // A disconnected snapshot can still have a startup rollback or proxy
    // restoration pending. macOS Disconnect acknowledges completed cleanup,
    // so always ask the Engine rather than trusting the cached phase.
    if (requiresCleanupConfirmation ||
        snapshot.phase != ConnectionPhase.disconnected) {
      try {
        snapshot = await _engine.disconnect();
        _notifyListeners();
        if (requiresCleanupConfirmation &&
            (snapshot.phase != ConnectionPhase.disconnected ||
                snapshot.errorCode != null)) {
          throw const EngineException(
            'DISCONNECT_CLEANUP_FAILED',
            'Disconnection cleanup has not completed. Retry Disconnect before quitting.',
          );
        }
      } on Object {
        if (requiresCleanupConfirmation) rethrow;
        // The native disconnect path is fail-fast; exit must not leave the UI
        // alive indefinitely if the cleanup acknowledgement is unavailable.
      }
    }
  }

  Future<void> refreshSnapshot({bool silent = false}) {
    if (_disposed || _clearing || !_observationVisible) {
      return Future<void>.value();
    }
    final pending = _snapshotRefresh;
    if (pending != null) return pending;
    final observation = _observationGeneration;
    late final Future<void> work;
    work = _refreshSnapshotOnce(silent: silent).whenComplete(() {
      if (identical(_snapshotRefresh, work)) {
        _snapshotRefresh = null;
        if (!_disposed &&
            !_clearing &&
            _observationVisible &&
            observation != _observationGeneration) {
          unawaited(refreshSnapshot(silent: true));
        }
      }
    });
    _snapshotRefresh = work;
    return work;
  }

  Future<void> _refreshSnapshotOnce({required bool silent}) async {
    final revision = _snapshotRevision;
    final observation = _observationGeneration;
    final uiObservation = _uiObservationGeneration;
    try {
      final next = await _engine.snapshot();
      if (_disposed ||
          !_observationVisible ||
          observation != _observationGeneration ||
          revision != _snapshotRevision) {
        return;
      }
      _initialStatusLoaded = true;
      final command = _pendingConnection;
      if (command != null &&
          !command.observe(
            next,
            defer:
                command.awaitingStopReply &&
                _connectionErrorNeedsReadback(next),
          )) {
        return;
      }
      _setSnapshot(
        next,
        observeQuality: uiObservation == _uiObservationGeneration,
      );
      if (!snapshot.isConnected && !snapshotStreamDegraded) {
        _stopPolling();
      }
      // Ordinary bootstrap keeps its existing polling policy. A visibility
      // resume must also recover engines whose authority changed while hidden.
      if (_observationGeneration != 0 &&
          (snapshot.isConnected ||
              snapshot.isTransitional ||
              snapshotStreamDegraded)) {
        _startPolling(force: snapshotStreamDegraded);
      }
      _notifyListeners();
    } on EngineException catch (error) {
      if (!silent &&
          !_disposed &&
          _observationVisible &&
          observation == _observationGeneration &&
          revision == _snapshotRevision) {
        lastError = userFacingError(strings, error);
        _notifyListeners();
      }
    }
  }

  Future<void> exportDiagnostics() async {
    String? destination;
    final success = await _run(() async {
      destination = await _engine.exportDiagnostics();
    }, affectsConnection: false);
    if (success && destination != null) {
      lastNotice = '${strings.get('diagnostics_saved')} $destination';
      _notifyListeners();
    }
  }

  Future<void> copyLicenseKey(String profileId) async {
    final success = await _run(
      () => _engine.copyLicenseKey(profileId),
      affectsConnection: false,
    );
    if (success) {
      lastNotice = strings.get('license_copied');
      _notifyListeners();
    }
  }

  Future<bool> updateProxyAuth({
    required String username,
    required String password,
  }) async {
    if (!profileWritesAllowed) return false;
    final success = await _run(
      () => networkSettings.enqueue(() async {
        try {
          await _engine.updateProxyAuth(
            activeProfileId,
            username: username,
            password: password,
            confirmed: true,
          );
        } finally {
          // Read back even when persistence succeeded but runtime application failed.
          try {
            await _refreshProfileCatalog();
          } on Object {
            // Keep the original credential result if catalogue readback fails.
          }
          await networkSettings.refresh();
          await refreshSnapshot();
        }
      }),
      affectsConnection: false,
    );
    if (success) {
      lastNotice = username.isEmpty
          ? strings.get('proxy_auth_cleared')
          : strings.get('proxy_auth_saved');
      _notifyListeners();
    }
    return success;
  }

  Future<bool> updateLicenseKey(String profileId, String licenseKey) => _run(
    () => _mutateIdentity(
      profileId,
      () => _engine.updateLicenseKey(profileId, licenseKey),
    ),
    affectsConnection: false,
    connectionIntent: _connectionIntent,
  );

  Future<bool> unbindLicenseKey(String profileId) => _run(
    () => _mutateIdentity(profileId, () => _engine.unbindLicenseKey(profileId)),
    affectsConnection: false,
    connectionIntent: _connectionIntent,
  );

  Future<void> _mutateIdentity(
    String profileId,
    Future<void> Function() mutation,
  ) async {
    final intent = _connectionIntent;
    final reconnect = profileId == activeProfileId && snapshot.isConnected;
    var committed = false;
    var refreshed = false;
    if (reconnect) _identityReconnectIntents[profileId] = intent;
    try {
      if (reconnect) {
        final next = await _engine.disconnect();
        if (intent == _connectionIntent) snapshot = next;
        _notifyListeners();
      }
      try {
        await mutation();
        committed = true;
        await _refreshProfileCatalog();
        refreshed = true;
      } finally {
        if (reconnect &&
            (!committed || refreshed) &&
            !_disposed &&
            intent == _connectionIntent &&
            profileId == activeProfileId) {
          _requireDataPlaneCapability(activeProfile);
          final next = await _engine.connect(activeProfile);
          if (intent == _connectionIntent && profileId == activeProfileId) {
            snapshot = next;
          }
          _notifyListeners();
        }
      }
    } finally {
      if (_identityReconnectIntents[profileId] == intent) {
        _identityReconnectIntents.remove(profileId);
      }
    }
  }

  void cancelIdentityFlow(String profileId) {
    final intent = _identityReconnectIntents.remove(profileId);
    if (intent == null || intent != _connectionIntent) return;
    final cancelled = ++_connectionIntent;
    _userDisconnectedThisSession = true;
    unawaited(
      _engine
          .disconnect()
          .then((next) {
            if (!_disposed && cancelled == _connectionIntent) {
              snapshot = next;
              _notifyListeners();
            }
          })
          .catchError((Object _) {
            /* Snapshot recovery reports any unconfirmed stop. */
          }),
    );
  }

  Future<void> exportWarpSecret(String profileId) async {
    String? destination;
    final success = await _run(() async {
      destination = await _engine.exportWarpSecret(profileId);
    }, affectsConnection: false);
    if (success && destination != null) {
      lastNotice = '${strings.get('warp_secret_saved')} $destination';
      _notifyListeners();
    }
  }

  /// Re-reads the catalog. An import never changes the shared network: the
  /// endpoint pair of a Consumer `config.json` is saved as a scene.
  Future<void> _refreshProfileCatalog() async {
    if (_clearing) return;
    final generation = _dataGeneration;
    final catalog = await _engine.importLegacyProfiles(
      const <GateProfile>[],
      '',
    );
    if (_disposed || generation != _dataGeneration || _clearing) return;
    _profilesLoaded = true;
    profiles = catalog.profiles;
    activeProfileId = catalog.activeProfileId;
    profileIdentityStates = catalog.identityStates;
    profileIdentityStatuses = catalog.identityStatuses;
    _rememberManagedAccounts();
    for (final apply in _pendingAccountViews) {
      apply();
    }
    scenarios.invalidate();
    if (endpointSubscriptions.supported) {
      unawaited(endpointSubscriptions.refresh(force: true));
    }
  }

  void _rememberManagedAccounts() {
    _managedAccountIds.addAll(
      profileIdentityStatuses.entries
          .where((entry) => entry.value.provider == IdentityProvider.zeroTrust)
          .map((entry) => entry.key),
    );
  }

  /// Whether the scene library has no room for the scene a Consumer
  /// `config.json` import would save. The import still succeeds without it.
  bool get importSceneLibraryFull =>
      scenarios.supported &&
      (scenarios.catalog?.scenarios.length ?? 0) >= kMaxScenarios;

  /// A config.json import refuses a file of the other account type with the
  /// general provider-change code. Name it as the import's own failure.
  Future<T> _importing<T>(Future<T> Function() import) async {
    try {
      return await import();
    } on EngineException catch (error) {
      if (error.code != 'IDENTITY_PROVIDER_CHANGE_UNSUPPORTED') rethrow;
      throw EngineException(
        'IMPORT_PROVIDER_MISMATCH',
        error.message,
        retryable: error.retryable,
      );
    }
  }

  /// The scenes already bound to [accountId], read before an import so a new
  /// one can be told apart afterwards. Null when scenes cannot be read.
  Future<Set<String>?> _scenesBoundTo(String accountId) async {
    if (!scenarios.supported) return null;
    await scenarios.refresh();
    final catalog = scenarios.catalog;
    if (catalog == null || scenarios.queryUnconfirmed) return null;
    return {
      for (final scene in catalog.scenarios)
        if (scene.boundAccountId == accountId) scene.id,
    };
  }

  /// Names the scene a Consumer import saved for [accountId], if it saved one.
  /// [before] are the scenes bound to it before the import.
  Future<void> _announceImportedScene(
    String accountId,
    Set<String>? before,
  ) async {
    if (before == null || !scenarios.supported || _disposed) return;
    await scenarios.refreshAfterChange();
    if (_disposed) return;
    final added = scenarios.catalog?.scenarios
        .where(
          (scene) =>
              scene.boundAccountId == accountId && !before.contains(scene.id),
        )
        .firstOrNull;
    if (added == null) return;
    lastNotice = strings
        .get('cfg_scene_saved')
        .replaceAll('{scene}', added.name);
    _notifyListeners();
  }

  Future<void> checkForUpdates() async {
    if (updateOperationActive) return;
    await _checkForUpdates(manual: true, silent: false);
  }

  Future<void> downloadUpdate() async {
    final result = updateResult;
    final package = result?.package;
    final version = result?.version;
    if (result == null ||
        !result.available ||
        package == null ||
        version == null ||
        updateOperationActive ||
        _clearing ||
        _exitCleanup != null) {
      return;
    }
    final generation = ++_updateOperationGeneration;
    final cancellation = UpdateDownloadCancellation();
    _updateCancellation = cancellation;
    updatePhase = UpdateOperationPhase.downloading;
    updateDownloadedBytes = 0;
    updateTotalBytes = package.size;
    updateError = null;
    updateCheckSummary = null;
    lastError = null;
    _notifyListeners();
    downloadedUpdatePath = null;
    await _updateDownloader.runExclusive(() async {
      if (_disposed || generation != _updateOperationGeneration) {
        if (identical(_updateCancellation, cancellation)) {
          _updateCancellation = null;
        }
        return;
      }
      String? path;
      try {
        path = await _updateDownloader.download(
          package,
          cancellation: cancellation,
          onProgress: (downloaded, total) {
            if (_disposed || generation != _updateOperationGeneration) return;
            updateDownloadedBytes = downloaded;
            updateTotalBytes = total;
            _notifyListeners();
          },
        );
        if (_disposed || generation != _updateOperationGeneration) {
          await _updateDownloader.discard(path);
          return;
        }
        updatePhase = UpdateOperationPhase.verifying;
        _notifyListeners();
        await _engine.verifyUpdatePackage(
          path: path,
          version: version,
          package: package,
        );
        if (_disposed || generation != _updateOperationGeneration) {
          await _updateDownloader.discard(path);
          return;
        }
        path = await _updateDownloader.publish(path, package);
        if (_disposed || generation != _updateOperationGeneration) {
          await _updateDownloader.discard(path);
          return;
        }
        downloadedUpdatePath = path;
        updatePhase = UpdateOperationPhase.ready;
        updateDownloadedBytes = package.size;
        updateTotalBytes = package.size;
        _notifyListeners();
      } on UpdateDownloadCancelled {
        if (!_disposed && generation == _updateOperationGeneration) {
          updatePhase = UpdateOperationPhase.available;
          updateDownloadedBytes = 0;
          updateTotalBytes = package.size;
          _notifyListeners();
        }
      } on Object catch (error) {
        try {
          await _updateDownloader.discard(path);
        } on Object {
          // Keep the primary failure; cleanup cannot leave the UI busy.
        }
        // The banner names the failure class only; the token with its server
        // status and transport kind lives here for support.
        GuiLog.instance.record(
          'updateDownload',
          'download failed',
          detail: error is UpdateDownloadException ? error.code : error,
          stack: StackTrace.current,
        );
        if (!_disposed && generation == _updateOperationGeneration) {
          updateError = userFacingError(strings, error);
          updatePhase = UpdateOperationPhase.failed;
          _notifyListeners();
        }
      } finally {
        if (identical(_updateCancellation, cancellation)) {
          _updateCancellation = null;
        }
      }
    });
  }

  void cancelUpdateDownload() {
    if (updatePhase != UpdateOperationPhase.downloading) return;
    _updateCancellation?.cancel();
  }

  Future<void> installDownloadedUpdate() async {
    final result = updateResult;
    final package = result?.package;
    final version = result?.version;
    final path = downloadedUpdatePath;
    if (result == null ||
        !result.available ||
        package == null ||
        version == null ||
        path == null ||
        updatePhase != UpdateOperationPhase.ready) {
      return;
    }
    // An exit cleanup or a data clear runs outside the write queues. Starting
    // the installer now would hand the package to the engine and then fail the
    // run without a message, leaving the card stuck on "installing" or
    // throwing away a verified package the next attempt could still use.
    if (_exitCleanup != null || _clearing) return;
    final generation = _updateOperationGeneration;
    updatePhase = UpdateOperationPhase.installing;
    updateError = null;
    updateCheckSummary = null;
    _notifyListeners();
    var disconnectFailed = false;
    var installFailureCode = '';
    final success = await _run(() async {
      await flushProfileWrites();
      if (_disposed || generation != _updateOperationGeneration) return;
      if (snapshot.phase != ConnectionPhase.disconnected) {
        final EngineSnapshot disconnected;
        try {
          disconnected = await _engine.disconnect();
        } on Object {
          disconnectFailed = true;
          rethrow;
        }
        if (_disposed || generation != _updateOperationGeneration) return;
        if (disconnected.phase != ConnectionPhase.disconnected) {
          disconnectFailed = true;
          throw const EngineException(
            'UPDATE_DISCONNECT_FAILED',
            'GateRoute could not disconnect safely before installing the update.',
          );
        }
        snapshot = disconnected;
        _notifyListeners();
      }
      if (_disposed || generation != _updateOperationGeneration) return;
      try {
        await _engine.installUpdatePackage(
          path: path,
          version: version,
          package: package,
        );
      } on EngineException catch (error) {
        installFailureCode = error.code;
        rethrow;
      }
    }, affectsConnection: false);
    if (!success && !_disposed && generation == _updateOperationGeneration) {
      // The install failure belongs to the update card. `_run` already
      // published it as `lastError`, so move the message into the card
      // instead of showing the same banner on Home and in Settings.
      final failure = lastError ?? strings.get('operation_failed');
      lastError = null;
      updateError = failure;
      if (package.platform == 'linux' ||
          disconnectFailed ||
          _installKeepsVerifiedPackage.contains(installFailureCode)) {
        // Linux authorization cancellation, a busy package manager or a
        // read-only AppImage location can be retried with the verified file.
        // The maintenance helper independently verifies it again each time.
        // A connection that refused to close leaves the package equally
        // installable once the tunnel does go down. Android's permission,
        // busy-installer and session refusals hand the APK back the same way,
        // so the message's advice to allow the permission and retry does not
        // turn into a fresh download.
        updatePhase = UpdateOperationPhase.ready;
        _notifyListeners();
        return;
      }
      try {
        await _updateDownloader.discard(path);
      } on Object {
        // The install failure remains visible even if deleting the file fails.
      }
      downloadedUpdatePath = null;
      updateDownloadedBytes = 0;
      updateTotalBytes = 0;
      updatePhase = UpdateOperationPhase.available;
      _notifyListeners();
    }
  }

  void noteUpdateInstallFinished({required bool success, String? code}) {
    if (success) return;
    downloadedUpdatePath = null;
    updateDownloadedBytes = 0;
    updateTotalBytes = 0;
    updateCheckSummary = null;
    updatePhase = updateResult?.available == true
        ? UpdateOperationPhase.available
        : UpdateOperationPhase.idle;
    // The system installer names its own ending in [code]; keep the generic
    // failure only when it handed over nothing this app can translate.
    updateError = code == null || code.isEmpty
        ? strings.get('operation_failed')
        : userFacingFailure(strings, code: code);
    _notifyListeners();
  }

  /// Automatic maintenance runs only for the confirmed saved preference.
  /// A timer covers long-running sessions; persisted deadlines cover restarts.
  Future<void> maintainAdsRules() async {
    if (_disposed ||
        _clearing ||
        !initialized ||
        !activeProfile.routing.adsEnabled ||
        !supportsLiveAds) {
      _adsTimer?.cancel();
      return;
    }
    await updateAdsRules();
  }

  void _scheduleAdsCheck(Duration delay) {
    _adsTimer?.cancel();
    if (_disposed || _clearing || !activeProfile.routing.adsEnabled) return;
    _adsTimer = Timer(delay, () => unawaited(maintainAdsRules()));
  }

  Future<bool> updateAdsRules({bool manual = false, bool prepare = false}) {
    if (_disposed || _clearing || !supportsLiveAds) return Future.value(false);
    final pending = _adsWork;
    if (pending != null) {
      final generation = _dataGeneration;
      return pending.future.then((success) {
        if (_disposed || _clearing || generation != _dataGeneration) {
          return false;
        }
        // An actual download satisfies joined requests. A throttled check does
        // not satisfy Update now, or preparation that still has no valid rules.
        if (!pending.downloadStarted &&
            ((manual && !pending.manual) ||
                (prepare && !success && !pending.prepare))) {
          return updateAdsRules(manual: manual, prepare: prepare);
        }
        return success;
      });
    }
    final work = _AdsRulesWork(manual: manual, prepare: prepare);
    work.future = _updateAdsRules(work).whenComplete(() {
      if (identical(_adsWork, work)) _adsWork = null;
    });
    _adsWork = work;
    return work.future;
  }

  Future<bool> _updateAdsRules(_AdsRulesWork work) async {
    final manual = work.manual;
    final prepare = work.prepare;
    final generation = _dataGeneration;
    bool current() => !_disposed && !_clearing && generation == _dataGeneration;
    final engine = _engine as AdsRulesClient;
    try {
      // Country downloads and Ads share an artifact; never issue competing writes.
      await _geoIdle?.future;
      if (!current()) return false;
      if (!manual && !prepare && !activeProfile.routing.adsEnabled) {
        return false;
      }
      GeoRulesList? next;
      try {
        next = await _engine.listGeoRules();
      } on EngineException {
        // A corrupt catalog can prevent listing. Allow the verified updater
        // to repair it; only the post-update listing can establish success.
      }
      if (!current()) return false;
      if (next != null) geoRules = next;
      final now = _adsClock();
      final deadline = _preferences?.getInt('ads_next_check');
      final due = deadline == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(deadline);
      if (!manual && prepare && next?.hasAds == true) return true;
      final retrying = _preferences?.getBool('ads_check_failed') ?? false;
      final interval = retrying
          ? const Duration(hours: 1)
          : const Duration(days: 7);
      if (!manual &&
          !prepare &&
          due != null &&
          due.isAfter(now) &&
          due.difference(now) <= interval &&
          (next?.hasAds == true || retrying)) {
        _scheduleAdsCheck(due.difference(now));
        return next?.hasAds == true;
      }
      adsRulesBusy = true;
      adsRulesFailed = false;
      _geoOperationActive = true;
      _geoIdle = Completer<void>();
      _notifyListeners();
      // Persist a retry deadline before I/O, including process interruption.
      await _preferences?.setBool('ads_check_failed', true);
      if (!current()) return false;
      await _preferences?.setInt(
        'ads_next_check',
        now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
      );
      if (!current()) return false;
      work.downloadStarted = true;
      final results = await engine.updateAdsRules();
      if (!current()) return false;
      final refreshed = await _engine.listGeoRules();
      if (!current()) return false;
      geoRules = refreshed;
      final success =
          refreshed.hasAds &&
          results.isNotEmpty &&
          results.every((r) => r.status != GeoRulesUpdateStatus.failed);
      adsRulesFailed = !success;
      if (success) {
        await _preferences?.setBool('ads_check_failed', false);
        if (!current()) return false;
        final checked = _adsClock();
        await _preferences?.setInt(
          'ads_last_checked',
          checked.millisecondsSinceEpoch,
        );
        if (!current()) return false;
        await _preferences?.setInt(
          'ads_next_check',
          checked.add(const Duration(days: 7)).millisecondsSinceEpoch,
        );
      }
      return success;
    } on Object {
      if (current()) adsRulesFailed = true;
      return false;
    } finally {
      if (current()) {
        if (adsRulesBusy) {
          _geoOperationActive = false;
          _geoIdle?.complete();
          _geoIdle = null;
          adsRulesBusy = false;
        }
        final now = _adsClock();
        final next = _preferences?.getInt('ads_next_check');
        final delay = next == null
            ? const Duration(hours: 1)
            : DateTime.fromMillisecondsSinceEpoch(next).difference(now);
        _scheduleAdsCheck(
          delay.isNegative || delay == Duration.zero
              ? const Duration(hours: 1)
              : delay,
        );
        _notifyListeners();
      }
    }
  }

  Future<void> refreshGeoRules() async {
    final generation = _dataGeneration;
    try {
      final next = await _engine.listGeoRules();
      if (_disposed || generation != _dataGeneration) return;
      geoRules = next;
      _notifyListeners();
    } on EngineException catch (error) {
      if (_disposed || generation != _dataGeneration) return;
      lastError = userFacingError(strings, error);
      _notifyListeners();
    }
  }

  Future<void> downloadGeoRules(String countryCode) async {
    if (_geoOperationActive || _adsWork != null) return;
    final generation = _dataGeneration;
    await _run(() async {
      lastNotice = null;
      _geoOperationActive = true;
      _geoIdle = Completer<void>();
      geoProgress = GeoRulesProgress(currentFile: countryCode, total: 1);
      _notifyListeners();
      try {
        final results = await _engine.downloadGeoRules(countryCode);
        if (_disposed || generation != _dataGeneration) return;
        _recordGeoUpdateResults(results);
        final next = await _engine.listGeoRules();
        if (_disposed || generation != _dataGeneration) return;
        geoRules = next;
      } finally {
        if (generation == _dataGeneration) {
          _geoOperationActive = false;
          _geoIdle?.complete();
          _geoIdle = null;
          geoProgress = null;
        }
      }
    }, affectsConnection: false);
  }

  Future<void> updateAllGeoRules() async {
    if (_geoOperationActive || _adsWork != null) return;
    final generation = _dataGeneration;
    await _run(() async {
      lastNotice = null;
      _geoOperationActive = true;
      _geoIdle = Completer<void>();
      geoProgress = const GeoRulesProgress(total: 1);
      _notifyListeners();
      try {
        final results = await _engine.updateAllGeoRules();
        if (_disposed || generation != _dataGeneration) return;
        _recordGeoUpdateResults(results);
        final next = await _engine.listGeoRules();
        if (_disposed || generation != _dataGeneration) return;
        geoRules = next;
      } finally {
        if (generation == _dataGeneration) {
          _geoOperationActive = false;
          _geoIdle?.complete();
          _geoIdle = null;
          geoProgress = null;
        }
      }
    }, affectsConnection: false);
  }

  void _recordGeoUpdateResults(List<GeoRulesUpdateResult> results) {
    final updated = results
        .where((result) => result.status == GeoRulesUpdateStatus.updated)
        .length;
    final current = results
        .where((result) => result.status == GeoRulesUpdateStatus.upToDate)
        .length;
    final failures = results
        .where((result) => result.status == GeoRulesUpdateStatus.failed)
        .length;
    if (updated > 0 || current > 0) {
      lastNotice = strings
          .get('geo_update_complete')
          .replaceAll('{updated}', '$updated')
          .replaceAll('{current}', '$current');
    }
    if (failures > 0) {
      lastError = strings
          .get('geo_update_failed')
          .replaceAll('{current}', '$failures');
    }
  }

  Future<bool> clearAllData() async {
    if (_clearing ||
        _disposed ||
        updatePhase == UpdateOperationPhase.installing) {
      return false;
    }
    _clearing = true;
    _pendingConnection = null;
    _verifyConnectionErrorsAfterCancel = false;
    _adsTimer?.cancel();
    _adsWork = null;
    adsRulesBusy = false;
    _geoOperationActive = false;
    _geoIdle?.complete();
    _geoIdle = null;
    busy = true;
    _dataGeneration++;
    _zeroTrustCurrentOwner = null;
    _onboardingPollTimer?.cancel();
    _connectionIntent++;
    _perAppSaveToken = null;
    _identityReconnectIntents.clear();
    _activeOperations = 0;
    _bootstrapGeneration++;
    _bootstrapWork = null;
    _bootstrapRetryTimer?.cancel();
    _bootstrapRetryTimer = null;
    _snapshotRevision++;
    _snapshotRefresh = null;
    _snapshotSubscriptionGeneration++;
    _snapshotReconnectTimer?.cancel();
    _snapshotReconnectTimer = null;
    _stopPolling();
    final subscription = _snapshotSubscription;
    _snapshotSubscription = null;
    diagnostics.suspendForReset();
    networkSettings.suspendForReset();
    scenarios.reset();
    endpointSubscriptions.reset();
    _profilesTab = ProfilesTab.scenes;
    _profilesDestination = null;
    _updateOperationGeneration++;
    _updateCancellation?.cancel();
    String? cleanupWarning;
    var success = false;
    try {
      try {
        await subscription?.cancel();
      } on Object catch (error) {
        cleanupWarning = userFacingError(strings, error);
      }
      await flushProfileWrites();
      success = await _run(
        () async {
          await _onboardingPreferenceWrites;
          await _recentsWork;
          await _engine.clearAllData(confirmed: true);
          final preferences =
              _preferences ?? await SharedPreferences.getInstance();
          if (!await preferences.clear()) {
            throw const EngineException(
              'CLEAR_ALL_FAILED',
              'Local preferences could not be cleared.',
            );
          }
          onboardingComplete = false;
          onboardingTermsAccepted = false;
          onboardingStep = 0;
          onboardingPhase = OnboardingPhase.idle;
          initialIdentityState = null;
          onboardingPermissions = null;
          onboardingPermissionsBusy = false;
          _onboardingProfileId = null;
          _onboardingOperationId = null;
          _initialIdentityRefresh = null;
          _onboardingSubmitting = false;
          _onboardingSubmissionToken = null;
          _onboardingPollTimer?.cancel();
          updateChecksEnabled = true;
          hideFromRecents = false;
          hideFromRecentsKnown = true;
          recentsSettingsError = false;
          themePreference = ThemePreference.system;
          localePreference = LocalePreference.system;
          section = AppSection.home;
          snapshot = const EngineSnapshot();
          sharedNetwork = GateProfile.defaultProfile();
          _acceptedSettings = null;
          _managedAccountIds.clear();
          _pendingAccountViews.clear();
          profiles = <GateProfile>[GateProfile.defaultProfile()];
          activeProfileId = GateProfile.defaultProfileId;
          profileIdentityStates = <String, ProfileIdentityState>{};
          profileIdentityStatuses = <String, ProfileIdentityStatus>{};
          networkSettings.reset();
          scenarios.reset();
          diagnostics.reset();
          quality.reset();
          geoRules = const GeoRulesList();
          geoProgress = null;
          _geoOperationActive = false;
          _geoIdle?.complete();
          _geoIdle = null;
          _adsWork = null;
          adsRulesBusy = false;
          adsRulesFailed = false;
          _profilesLoaded = false;
          _profileLoadWork = null;
          profileIdentitiesLoading = false;
          _profileLoadError = null;
          _initialStatusLoaded = false;
          _startupAutoConnectChecked = false;
          _startupUpdateCheckStarted = false;
          try {
            await _updateDownloader.discard(downloadedUpdatePath);
          } on Object catch (error) {
            cleanupWarning = userFacingError(strings, error);
          }
          updateResult = null;
          updatePhase = UpdateOperationPhase.idle;
          updateDownloadedBytes = 0;
          updateTotalBytes = 0;
          updateError = null;
          updateCheckSummary = null;
          downloadedUpdatePath = null;
          _updateCancellation = null;
          perAppProxy = const PerAppProxySettings();
        },
        affectsConnection: false,
        allowDuringClear: true,
      );
    } finally {
      _clearing = false;
      busy = _activeOperations > 0;
      diagnostics.resumeAfterReset();
      networkSettings.resumeAfterReset();
      if (!_disposed) {
        if (_engine.supportsSnapshotEvents) await _subscribeToSnapshotEvents();
        if (!success) {
          try {
            await _refreshProfileCatalog();
          } on Object {
            /* Keep the clear failure. */
          }
          await networkSettings.refresh();
          await diagnostics.restore(silent: true);
          await refreshSnapshot(silent: true);
          // A failed clear can still have changed native UI preferences. Do not
          // leave a value confirmed before the pending write/reset completed.
          if (defaultTargetPlatform == TargetPlatform.android) {
            final clearError = lastError;
            await refreshHideFromRecents();
            if (clearError != null) lastError = clearError;
          }
        }
      }
    }
    if (success) {
      lastNotice = strings.get('clear_all_data_complete');
      lastError = cleanupWarning;
      _notifyListeners();
    }
    return success;
  }

  Future<void> _checkForUpdates({
    required bool manual,
    required bool silent,
  }) async {
    if (updateOperationActive || _clearing || _exitCleanup != null) return;
    final generation = ++_updateOperationGeneration;
    updatePhase = UpdateOperationPhase.checking;
    updateError = null;
    updateCheckSummary = null;
    // A manual check owns the outcome: clear the notice an earlier check (or
    // another action) left, so a stale "already up to date" cannot sit above
    // a check that just failed.
    if (!silent) lastNotice = null;
    _notifyListeners();
    if (silent) {
      try {
        final result = await _engine.checkForUpdates(manual: manual);
        if (_disposed || generation != _updateOperationGeneration) {
          return;
        }
        await _applyUpdateResult(result, generation);
        if (_disposed || generation != _updateOperationGeneration) return;
        if (result.available) {
          lastNotice =
              '${strings.get('update_available')} ${result.version ?? ''}'
                  .trim();
        }
        _notifyListeners();
      } on Object catch (error, stack) {
        // Automatic checks are optional and must not affect tunnel state, but a
        // check that never succeeds — a blocked host, a rotated certificate —
        // otherwise looks exactly like "no update available".
        GuiLog.instance.record(
          'updateCheck',
          'automatic check failed: $error',
          stack: stack,
        );
        if (!_disposed &&
            generation == _updateOperationGeneration &&
            updatePhase == UpdateOperationPhase.checking) {
          updatePhase = _updatePhaseAfterFailedCheck;
          _notifyListeners();
        }
      }
      return;
    }

    // A manual check is a read-only request for the update card: its outcome
    // (including a failure) stays in that card instead of raising the Home
    // error banner, and it does not take the shared busy lock, so a slow
    // answer leaves the connection control and the tray menu usable.
    final UpdateCheckResult checked;
    try {
      checked = await _engine.checkForUpdates(manual: manual);
    } on Object catch (error, stack) {
      if (_disposed || generation != _updateOperationGeneration) return;
      GuiLog.instance.record(
        'updateCheck',
        'manual check failed: $error',
        stack: stack,
      );
      if (updatePhase == UpdateOperationPhase.checking) {
        updateError = userFacingError(strings, error);
        updatePhase = _updatePhaseAfterFailedCheck;
      }
      _notifyListeners();
      return;
    }
    if (_disposed || generation != _updateOperationGeneration) return;
    await _applyUpdateResult(checked, generation);
    if (_disposed || generation != _updateOperationGeneration) return;
    lastNotice = checked.available
        ? '${strings.get('update_available')} ${checked.version ?? ''}'.trim()
        : strings.get('already_latest');
    updateCheckSummary = lastNotice;
    _notifyListeners();
  }

  Future<void> _applyUpdateResult(
    UpdateCheckResult result,
    int generation,
  ) async {
    String? cleanupError;
    final previousName = updateResult?.package?.name;
    final nextName = result.package?.name;
    final packageChanged = previousName != nextName;
    if (packageChanged && downloadedUpdatePath != null) {
      _updateCancellation?.cancel();
      try {
        await _updateDownloader.discard(downloadedUpdatePath);
      } on Object catch (error) {
        cleanupError = userFacingError(strings, error);
      }
      if (_disposed || generation != _updateOperationGeneration) {
        downloadedUpdatePath = null;
        updateDownloadedBytes = 0;
        updateTotalBytes = 0;
        return;
      }
      downloadedUpdatePath = null;
      updateDownloadedBytes = 0;
      updateTotalBytes = 0;
    }
    updateResult = result;
    if (!result.available) {
      updatePhase = UpdateOperationPhase.idle;
    } else if (downloadedUpdatePath != null && !packageChanged) {
      updatePhase = UpdateOperationPhase.ready;
    } else {
      updatePhase = UpdateOperationPhase.available;
      updateTotalBytes = result.package?.size ?? 0;
      await _recoverCachedUpdate(result, generation);
      if (_disposed || generation != _updateOperationGeneration) return;
    }
    updateError = cleanupError;
  }

  /// Turns a package an earlier run downloaded and verified back into the
  /// ready state, so closing the app before installing does not throw the
  /// download away and ask for it again.
  Future<void> _recoverCachedUpdate(
    UpdateCheckResult result,
    int generation,
  ) async {
    final package = result.package;
    final version = result.version;
    if (package == null || version == null) return;
    final path = await _updateDownloader.cachedPackage(package);
    if (path == null) return;
    if (_disposed || generation != _updateOperationGeneration) return;
    try {
      await _engine.verifyUpdatePackage(
        path: path,
        version: version,
        package: package,
      );
    } on Object catch (error, stack) {
      // A cache file that no longer verifies must not stay installable, nor
      // fail the check itself: the card simply offers the download again.
      GuiLog.instance.record(
        'updateCheck',
        'cached update package rejected: $error',
        stack: stack,
      );
      try {
        await _updateDownloader.discard(path);
      } on Object {
        // The next download replaces the file anyway.
      }
      return;
    }
    if (_disposed || generation != _updateOperationGeneration) return;
    downloadedUpdatePath = path;
    updateDownloadedBytes = package.size;
    updateTotalBytes = package.size;
    updatePhase = UpdateOperationPhase.ready;
  }

  Future<bool> _run(
    Future<void> Function() operation, {
    bool affectsConnection = true,
    int? connectionIntent,
    bool allowDuringClear = false,
    _ConnectionCommand? connectionCommand,
  }) async {
    if (_exitCleanup != null || (_clearing && !allowDuringClear)) return false;
    final completion = Completer<void>();
    _pendingOperations.add(completion);
    final generation = _dataGeneration;
    _activeOperations += 1;
    busy = true;
    lastError = null;
    _notifyListeners();
    try {
      await operation();
      return !_disposed && generation == _dataGeneration;
    } catch (error) {
      if (_disposed || generation != _dataGeneration) return false;
      if (connectionIntent != null && connectionIntent != _connectionIntent) {
        return false;
      }
      final connectionStart = connectionCommand?.stopping == false
          ? connectionCommand
          : null;
      final proxyRestoreFailed =
          connectionCommand?.stopping == true &&
          error is EngineException &&
          (error.code.startsWith('SYSTEM_PROXY_') ||
              error.code == 'MACOS_PROXY_AGENT_REQUIRED');
      if (proxyRestoreFailed) _proxyCleanupIntent = connectionIntent;
      final cleanupRejected =
          proxyRestoreFailed ||
          connectionCommand?.stopping == true &&
              error is EngineException &&
              EngineSnapshot.isDisconnectCleanupError(error.code);
      final observed = connectionCommand?.latest;
      if (connectionCommand?.stopping == true &&
          observed != null &&
          _needsDisconnectCleanup(observed) &&
          _ConnectionCommand.replyUnavailable(error)) {
        // Losing the reply cannot discharge cleanup known before or during Stop.
        snapshot = observed;
        return false;
      }
      if (connectionStart != null &&
          error is EngineException &&
          (error.code == 'VPN_PERMISSION_CANCELLED' ||
              error.code == 'VPN_PERMISSION_DENIED')) {
        snapshot = connectionStart.latest;
        if (snapshot.phase != ConnectionPhase.disconnected) {
          unawaited(refreshSnapshot(silent: true));
        }
        if (snapshot.phase != ConnectionPhase.error) lastError = null;
        return false;
      }
      final message = userFacingError(strings, error);
      const preDispatchPreservingCodes = <String>{
        'PROFILE_STORE_FAILED',
        'VPN_PERMISSION_LAUNCH_FAILED',
        'VPN_PERMISSION_IN_PROGRESS',
      };
      final preservesActiveSession =
          connectionStart != null &&
          (connectionStart.sawChange ||
              (connectionStart.latest.phase != ConnectionPhase.disconnected ||
                      connectionStart.initial.phase !=
                          ConnectionPhase.disconnected) &&
                  (!connectionStart.dispatched ||
                      error is EngineException &&
                          preDispatchPreservingCodes.contains(error.code)));
      if (preservesActiveSession) {
        snapshot = connectionStart.latest;
        unawaited(refreshSnapshot(silent: true));
        // The observed session can settle a fresh Connect whose reply was lost.
        if (connectionStart.dispatched &&
            (connectionStart.initial.phase == ConnectionPhase.disconnected ||
                connectionStart.initial.phase == ConnectionPhase.error) &&
            _ConnectionCommand.replyUnavailable(error)) {
          if (snapshot.isConnected) return true;
          _setConnectionError(message);
        } else {
          lastError = message;
        }
        return false;
      }
      if (affectsConnection &&
          (snapshot.phase != ConnectionPhase.disconnected || cleanupRejected)) {
        snapshot = EngineSnapshot(
          phase: ConnectionPhase.error,
          sessionCongestionControl: snapshot.sessionCongestionControl,
          dataPlane: snapshot.dataPlane,
          l4: snapshot.l4,
          vpnGate: snapshot.vpnGate,
          chainExit: snapshot.chainExit,
          killSwitchState: snapshot.killSwitchState,
          tunnelInterfacePresent: snapshot.tunnelInterfacePresent,
          platformLockdown: snapshot.platformLockdown,
          alwaysOn: snapshot.alwaysOn,
          warning: message,
          errorCode: error is EngineException ? error.code : null,
          errorRetryable: error is EngineException ? error.retryable : null,
        );
      }
      // Preserve exception-specific context after the snapshot setter maps its
      // structured code, including timeouts and localized adapter cleanup.
      if (affectsConnection && connectionIntent != null) {
        _setConnectionError(message);
      } else {
        lastError = message;
      }
      return false;
    } finally {
      if (connectionCommand != null &&
          identical(_pendingConnection, connectionCommand)) {
        _pendingConnection = null;
      }
      _pendingOperations.remove(completion);
      completion.complete();
      if (generation == _dataGeneration) _activeOperations -= 1;
      busy = _activeOperations > 0;
      _notifyListeners();
    }
  }

  void clearError() {
    if (_lastErrorFromConnection) {
      _dismissedConnectionErrorKey = snapshot.connectionErrorKey;
    }
    lastError = null;
    _notifyListeners();
  }

  void clearNotice() {
    lastNotice = null;
    updateCheckSummary = null;
    _notifyListeners();
  }

  BackupClient? get _backupClient {
    final Object engine = _engine;
    return engine is BackupClient ? engine : null;
  }

  bool get backupSupported => _backupClient != null;

  Future<String?> exportAppBackup({String? password}) async {
    final client = _backupClient;
    if (client == null) {
      throw const EngineException(
        'BACKUP_UNAVAILABLE',
        'This platform has no in-app backup yet.',
      );
    }
    return client.exportBackup(password: password);
  }

  Future<BackupPreview?> pickAppBackup({String? password}) async {
    final client = _backupClient;
    if (client == null) {
      throw const EngineException(
        'BACKUP_UNAVAILABLE',
        'This platform has no in-app backup yet.',
      );
    }
    return client.importBackup(password: password);
  }

  Future<BackupPreview> restoreAppBackup() async {
    final client = _backupClient;
    if (client == null) {
      throw const EngineException(
        'BACKUP_UNAVAILABLE',
        'This platform has no in-app backup yet.',
      );
    }
    if (snapshot.isConnected ||
        snapshot.isTransitional ||
        hasPendingConnectionStart) {
      await disconnect();
      if (snapshot.isConnected ||
          snapshot.isTransitional ||
          hasPendingConnectionStart) {
        throw const EngineException(
          'BACKUP_FAILED',
          'The connection is still closing.',
        );
      }
    }
    try {
      return await client.restoreBackup();
    } on Object {
      // The screen reports this failure now; drop the stored failed outcome
      // so the next start does not raise it a second time.
      try {
        await client.takeBackupRestoreResult();
      } on Object {
        // No stored outcome to drop.
      }
      rethrow;
    }
  }

  /// Drops a backup that was picked but not confirmed so it can never be
  /// applied later without the user asking for it again.
  Future<void> discardAppBackup() async {
    final client = _backupClient;
    if (client == null) return;
    try {
      await client.discardBackup();
    } on Object {
      // A stale staged file is also discarded when the app starts again.
    }
  }

  Future<String?> takeBackupRestoreResult() async {
    final client = _backupClient;
    if (client == null) return null;
    return client.takeBackupRestoreResult();
  }

  /// A restore finishes across a cold start, so the first start after it reads
  /// the stored outcome once and turns it into the Home banner. Without this
  /// the user lands on a fresh Home with no word about whether the restore
  /// replaced their data or failed.
  Future<void> _consumeBackupRestoreResult() async {
    final client = _backupClient;
    if (client == null) return;
    final String? result;
    try {
      result = await client.takeBackupRestoreResult();
    } on Object {
      return;
    }
    if (_disposed || result == null) return;
    if (result == 'ok') {
      lastNotice = strings.get('backup_restored');
    } else {
      lastError = strings.get('backup_restore_failed');
    }
  }

  Future<void> setTheme(ThemePreference value) async {
    themePreference = value;
    _notifyListeners();
    await _preferences?.setString('theme', value.name);
  }

  Future<void> setLocale(LocalePreference value) async {
    localePreference = value;
    _notifyListeners();
    await _preferences?.setString('locale', value.name);
  }

  Future<void> setUpdateChecks(bool value) async {
    updateChecksEnabled = value;
    _notifyListeners();
    await _preferences?.setBool('update_checks_enabled', value);
  }

  Object? _perAppSaveToken;

  /// The result confirms persisted policy. Runtime application is asynchronous.
  Future<({bool saved, String? error})> setPerAppProxy(
    PerAppProxySettings value,
  ) async {
    if (_clearing || _disposed || _perAppSaveToken != null) {
      return (saved: false, error: strings.get('operation_failed'));
    }
    final generation = _dataGeneration;
    final token = Object();
    _perAppSaveToken = token;
    try {
      final saved = await _engine.setPerAppProxy(value);
      if (_disposed || generation != _dataGeneration) {
        return (saved: false, error: strings.get('operation_failed'));
      }
      perAppProxy = saved;
      _notifyListeners();
      return (saved: true, error: null);
    } on Object catch (error) {
      return (saved: false, error: userFacingError(strings, error));
    } finally {
      if (identical(_perAppSaveToken, token)) _perAppSaveToken = null;
    }
  }

  Future<List<InstalledAppInfo>> listInstalledApps() =>
      _engine.listInstalledApps();

  Future<Uint8List?> getAppIcon(String packageName) =>
      _engine.getAppIcon(packageName);

  Future<void> setStartOnBoot(bool value) async {
    final previous = startOnBoot;
    startOnBoot = value;
    _notifyListeners();
    try {
      await _engine.setStartOnBoot(value);
    } on Object catch (error) {
      startOnBoot = previous;
      lastError = userFacingError(strings, error);
      _notifyListeners();
    }
  }

  Future<void> refreshHideFromRecents() {
    if (!canRefreshRecents) return Future<void>.value();
    return _recentsWork = _changeRecentsVisibility(null);
  }

  Future<void> setHideFromRecents(bool value) {
    if (!canSetHideFromRecents) return Future<void>.value();
    return _recentsWork = _changeRecentsVisibility(value);
  }

  Future<void> _changeRecentsVisibility(bool? value) async {
    final generation = _dataGeneration;
    hideFromRecentsBusy = true;
    recentsSettingsError = false;
    _notifyListeners();
    try {
      if (value == null) {
        final preferences = await _engine.platformPreferences();
        if (_disposed || generation != _dataGeneration) return;
        hideFromRecents = preferences.hideFromRecents;
      } else {
        await _engine.setHideFromRecents(value);
        if (_disposed || generation != _dataGeneration) return;
        hideFromRecents = value;
      }
      hideFromRecentsKnown = true;
      if (lastError == strings.get('hide_recents_failed')) lastError = null;
    } on Object {
      if (_disposed || generation != _dataGeneration) return;
      hideFromRecentsKnown = false;
      // Restore/read back after a failed or uncertain write. A failed recovery
      // leaves the switch disabled until the user explicitly retries.
      if (value != null) {
        try {
          final preferences = await _engine.platformPreferences();
          if (_disposed || generation != _dataGeneration) return;
          hideFromRecents = preferences.hideFromRecents;
          hideFromRecentsKnown = true;
        } on Object {
          if (_disposed || generation != _dataGeneration) return;
        }
      }
      recentsSettingsError = true;
      lastError = strings.get('hide_recents_failed');
    } finally {
      hideFromRecentsBusy = false;
      if (!_disposed) _notifyListeners();
    }
  }

  /// Applies a tray host change. A lost host suspends close-to-tray without
  /// changing the saved preference; [closeToTray] restores the effective value
  /// reported by the native shell when a host returns.
  void noteTrayAvailability(bool available, {bool? closeToTray}) {
    trayAvailable = available;
    if (!available) {
      this.closeToTray = false;
    } else if (closeToTray != null) {
      this.closeToTray = closeToTray;
    }
    _notifyListeners();
  }

  Future<void> setCloseToTray(bool value) async {
    final previous = closeToTray;
    closeToTray = value;
    _notifyListeners();
    try {
      await _engine.setCloseToTray(value);
    } on Object catch (error) {
      closeToTray = previous;
      lastError = userFacingError(strings, error);
      _notifyListeners();
    }
  }

  void noteZeroTrustCallbackArrived() {
    zeroTrustCallbackTicket += 1;
    _notifyListeners();
  }

  Future<void> requestAddQuickSettingsTile() =>
      _run(_engine.requestAddQuickSettingsTile, affectsConnection: false);

  Future<void> openAlwaysOnVpnSettings() =>
      _run(_engine.openAlwaysOnVpnSettings, affectsConnection: false);

  void addProfile(String name) {
    if (!profileWritesAllowed) return;
    final normalized = name.trim();
    if (normalized.isEmpty || normalized.runes.length > 64) {
      return;
    }
    final id = _newUuidV4();
    final added = sharedNetwork.copyWith(id: id, name: normalized);
    profiles = <GateProfile>[...profiles, added];
    profileIdentityStates = <String, ProfileIdentityState>{
      ...profileIdentityStates,
      added.id: ProfileIdentityState.missing,
    };
    profileIdentityStatuses = <String, ProfileIdentityStatus>{
      ...profileIdentityStatuses,
      added.id: const ProfileIdentityStatus(
        state: ProfileIdentityState.missing,
      ),
    };
    _notifyListeners();
    _queueProfileMutation(
      () => _engine.upsertProfile(added),
      optimistic: () {
        if (!profiles.any((p) => p.id == added.id)) {
          profiles = [...profiles, added];
        }
      },
    );
  }

  ProfileIdentityState identityState(String profileId) =>
      profileIdentityStates[profileId] ?? ProfileIdentityState.missing;

  /// macOS asks once per Gate build before the Engine may open saved
  /// accounts. One approval opens every account, so the request can come from
  /// an explained action instead of from the middle of a connection attempt.
  bool get keychainAccessPending =>
      defaultTargetPlatform == TargetPlatform.macOS &&
      _engine is MacosKeychainClient &&
      !profileIdentitiesLoading &&
      profiles.any(
        (profile) => identityState(profile.id) == ProfileIdentityState.locked,
      );

  /// A read-only identity check that may show the single Keychain dialog.
  Future<bool> allowKeychainAccess() async {
    final engine = _engine;
    if (busy || !keychainAccessPending || engine is! MacosKeychainClient) {
      return false;
    }
    final target = identityState(activeProfileId) == ProfileIdentityState.locked
        ? activeProfileId
        : profiles
              .firstWhere(
                (profile) =>
                    identityState(profile.id) == ProfileIdentityState.locked,
              )
              .id;
    return _run(() async {
      await (engine as MacosKeychainClient).getInitialIdentityState(
        target,
        allowKeychainInteraction: true,
      );
      await _refreshProfileCatalog();
    }, affectsConnection: false);
  }

  ProfileIdentityStatus identityStatus(String profileId) =>
      profileIdentityStatuses[profileId] ??
      ProfileIdentityStatus(state: identityState(profileId));

  Future<bool> createProfileWithIdentity(
    String name, {
    required IdentityProvisioningMethod method,
    String? licenseKey,
    String? teamName,
    String? callbackUri,
    IdentityConfigurationFile? configuration,
  }) async {
    final normalized = name.trim();
    if (normalized.isEmpty || normalized.runes.length > 64) return false;
    final profile = sharedNetwork.copyWith(id: _newUuidV4(), name: normalized);
    final generation = _dataGeneration;
    final imported = method == IdentityProvisioningMethod.importConfig;
    ProfileCatalog? catalog;
    final success = await _run(() async {
      try {
        catalog = imported
            ? await _importing(
                () => _configurationClient(configuration)
                    .createProfileFromConfiguration(
                      profile,
                      file: configuration!,
                      teamName: teamName,
                    ),
              )
            : await _engine.createProfileWithIdentity(
                profile,
                method: method,
                licenseKey: licenseKey,
                teamName: teamName,
                callbackUri: callbackUri,
              );
      } on Object {
        // The account can be saved even though its reply was lost; Android
        // never rolls back a committed account. Show it if it is there.
        if (!_disposed && generation == _dataGeneration && !_clearing) {
          try {
            await _refreshProfileCatalog();
          } on Object {
            // Report the original failure.
          }
        }
        rethrow;
      }
      if (_disposed || generation != _dataGeneration || _clearing) return;
      _profilesLoaded = true;
      profiles = catalog!.profiles;
      activeProfileId = catalog!.activeProfileId;
      profileIdentityStates = catalog!.identityStates;
      profileIdentityStatuses = catalog!.identityStatuses;
      _rememberManagedAccounts();
      for (final apply in _pendingAccountViews) {
        apply();
      }
    }, affectsConnection: false);
    // A new account has no scenes yet, so any scene bound to it is new.
    if (success && imported) {
      await _announceImportedScene(profile.id, const <String>{});
    }
    return success;
  }

  Future<bool> provisionProfileIdentity(
    GateProfile profile, {
    required IdentityProvisioningMethod method,
    String? licenseKey,
    String? teamName,
    String? callbackUri,
    IdentityConfigurationFile? configuration,
  }) async {
    final imported = method == IdentityProvisioningMethod.importConfig;
    // A repaired account can already have scenes of its own.
    final before = imported ? await _scenesBoundTo(profile.id) : null;
    final success = await _run(
      () => _mutateIdentity(
        profile.id,
        () => imported
            ? _importing(
                () => _configurationClient(configuration)
                    .provisionIdentityFromConfiguration(
                      profile,
                      file: configuration!,
                      teamName: teamName,
                    ),
              )
            : _engine.provisionIdentity(
                profile,
                method: method,
                licenseKey: licenseKey,
                teamName: teamName,
                callbackUri: callbackUri,
              ),
      ),
      affectsConnection: false,
      connectionIntent: _connectionIntent,
    );
    if (success && imported) await _announceImportedScene(profile.id, before);
    return success;
  }

  Object createZeroTrustLoginOwner() {
    final owner = Object();
    _zeroTrustCurrentOwner = owner;
    return owner;
  }

  void releaseZeroTrustLoginOwner(Object owner) {
    if (identical(_zeroTrustCurrentOwner, owner)) {
      _zeroTrustCurrentOwner = null;
      _zeroTrustNativeOwner ??= owner;
    }
    unawaited(cancelZeroTrustLogin(owner: owner));
  }

  Future<T> _serializeZeroTrust<T>(Future<T> Function() operation) {
    final work = _zeroTrustWork.then((_) => operation());
    _zeroTrustWork = work.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return work;
  }

  Future<void> _prepareZeroTrustOwner(Object? owner) async {
    if (owner != null && !identical(_zeroTrustCurrentOwner, owner)) {
      throw const EngineException(
        'ZERO_TRUST_LOGIN_CANCELLED',
        'Login was cancelled.',
      );
    }
    if (_zeroTrustCleanupFailed ||
        (_zeroTrustNativeOwner != null &&
            !identical(_zeroTrustNativeOwner, owner))) {
      await _engine.cancelZeroTrustLogin();
      _zeroTrustNativeOwner = null;
      _zeroTrustCleanupFailed = false;
    }
    if (owner != null && !identical(_zeroTrustCurrentOwner, owner)) {
      throw const EngineException(
        'ZERO_TRUST_LOGIN_CANCELLED',
        'Login was cancelled.',
      );
    }
    _zeroTrustNativeOwner = owner;
  }

  Future<String> beginZeroTrustLogin(String teamName, {Object? owner}) =>
      _serializeZeroTrust(() async {
        await _prepareZeroTrustOwner(owner);
        final team = teamName.trim().toLowerCase();
        final nativeUrl = await _engine.beginZeroTrustLogin(team);
        if (owner != null && !identical(_zeroTrustCurrentOwner, owner)) {
          try {
            await _engine.cancelZeroTrustLogin();
            _zeroTrustNativeOwner = null;
          } catch (_) {
            _zeroTrustCleanupFailed = true;
            rethrow;
          }
          throw const EngineException(
            'ZERO_TRUST_LOGIN_CANCELLED',
            'Login was cancelled.',
          );
        }
        return nativeUrl ?? 'https://$team.cloudflareaccess.com/warp';
      });

  Future<String?> consumeZeroTrustCallback({Object? owner}) =>
      _serializeZeroTrust(() async {
        await _prepareZeroTrustOwner(owner);
        final callback = await _engine.consumeZeroTrustCallback();
        if (owner != null && !identical(_zeroTrustCurrentOwner, owner)) {
          return null;
        }
        return callback;
      });

  Future<void> cancelZeroTrustLogin({Object? owner}) =>
      _serializeZeroTrust(() async {
        if (owner != null &&
            !identical(_zeroTrustNativeOwner, owner) &&
            !identical(_zeroTrustCurrentOwner, owner)) {
          return;
        }
        try {
          await _engine.cancelZeroTrustLogin();
          _zeroTrustNativeOwner = null;
          _zeroTrustCleanupFailed = false;
        } on Object catch (error) {
          _zeroTrustCleanupFailed = true;
          lastError = userFacingError(strings, error);
          _notifyListeners();
        }
      });

  void updateProfile(GateProfile updated) {
    updateNetwork(updated);
  }

  void renameProfile(String id, String name) {
    if (!profileWritesAllowed) return;
    if (!profiles.any((profile) => profile.id == id)) {
      return;
    }
    profiles = profiles
        .map(
          (profile) =>
              profile.id == id ? profile.copyWith(name: name) : profile,
        )
        .toList(growable: false);
    _notifyListeners();
    _queueProfileMutation(
      () => _engine.renameProfile(id, name),
      optimistic: () {
        profiles = profiles
            .map(
              (profile) =>
                  profile.id == id ? profile.copyWith(name: name) : profile,
            )
            .toList(growable: false);
      },
    );
  }

  void updateNetwork(GateProfile updated, {List<String>? changedFields}) {
    unawaited(saveNetwork(updated, changedFields: changedFields));
  }

  Future<bool> saveNetwork(
    GateProfile updated, {
    List<String>? changedFields,
  }) async {
    if (!profileWritesAllowed || updated.id != activeProfileId) return false;
    // Capture the data generation before any await below: a capability check
    // or rule preparation can yield while the user switches account or data
    // is cleared, and the stale edit must not reach the engine afterwards.
    final generation = _dataGeneration;
    if (identityStatus(updated.id).provider == IdentityProvider.zeroTrust &&
        (changedFields ?? networkSettingsChangedFields(activeProfile, updated))
            .any(
              (field) => field == 'endpoint.ipv4' || field == 'endpoint.ipv6',
            ) &&
        !(engineCapabilities?.zeroTrustEndpointEditing ?? false)) {
      lastError = strings.get('zero_trust_endpoint_unsupported');
      _notifyListeners();
      return false;
    }
    if (updated.endpointPresetRegion != null) {
      if (engineCapabilities == null) await _refreshCapabilities();
      if (!(engineCapabilities?.endpointPresets ?? false)) {
        lastError = strings.get('endpoint_preset_unsupported');
        _notifyListeners();
        return false;
      }
      if (updated.endpointPresetRegion!.hostname(identityStatus(updated.id)) ==
          null) {
        lastError = strings.get('endpoint_preset_verify');
        _notifyListeners();
        return false;
      }
    }
    if (updated.endpointSubscriptionId != null) {
      if (engineCapabilities == null) await _refreshCapabilities();
      if (!(engineCapabilities?.endpointSubscriptions ?? false)) {
        lastError = strings.get('sub_err_unavailable');
        _notifyListeners();
        return false;
      }
      if (accountSubscriptionTierFor(updated.id) == null) {
        lastError = strings.get('sub_verify_account');
        _notifyListeners();
        return false;
      }
    }
    if (updated.endpointSelection == EndpointSelection.automatic &&
        identityStatus(updated.id).provider != IdentityProvider.zeroTrust) {
      if (engineCapabilities == null) await _refreshCapabilities();
      if (!(engineCapabilities?.automaticEndpoints ?? false)) {
        lastError = strings.get('endpoint_unsupported');
        _notifyListeners();
        return false;
      }
    }
    if (updated.vpnGate.enabled && !(engineCapabilities?.vpnGateTcp ?? false)) {
      lastError = strings.vpnGateUnsupported;
      _notifyListeners();
      return Future.value(false);
    }
    if (updated.tlsFingerprint != TlsFingerprint.defaultProfile &&
        !(engineCapabilities?.tlsFingerprints.contains(
              updated.tlsFingerprint,
            ) ??
            false)) {
      lastError = strings.get('tls_fingerprint_unsupported');
      _notifyListeners();
      return false;
    }
    if (updated.dataPlane == DataPlaneMode.l4Proxy &&
        !(engineCapabilities?.l4Available ?? false)) {
      lastError = strings.get('l4_unsupported');
      _notifyListeners();
      return Future.value(false);
    }
    final fields =
        changedFields ?? networkSettingsChangedFields(activeProfile, updated);
    if (fields.contains('routing') &&
        updated.routing.adsEnabled &&
        supportsLiveAds) {
      await updateAdsRules(prepare: true);
    }
    // Capability checks and rule preparation may have awaited while Quit
    // closed admission, the active account changed, or the data was cleared.
    // No prepared save may enter the queue after any of those.
    if (!profileWritesAllowed ||
        _disposed ||
        _clearing ||
        generation != _dataGeneration ||
        updated.id != activeProfileId) {
      return false;
    }
    final saved = await networkSettings.save(updated, fields);
    if (saved && !_disposed && generation == _dataGeneration) {
      if (activeProfile.routing.adsEnabled) {
        unawaited(maintainAdsRules());
      } else {
        _adsTimer?.cancel();
      }
      if (endpointSubscriptions.supported) {
        unawaited(endpointSubscriptions.refresh(force: true));
      }
    }
    return saved;
  }

  void setActiveProfile(String id) {
    if (!profileWritesAllowed) return;
    if (profiles.any((profile) => profile.id == id)) {
      _connectionIntent++;
      activeProfileId = id;
      scenarios.invalidate();
      endpointSubscriptions.invalidateProbeResults();
      _notifyListeners();
      // Read the catalogue only after the Engine switched accounts; an
      // earlier read would describe the previous account's binding.
      unawaited(
        _queueProfileMutation(
          () => _engine.setActiveProfile(id),
          optimistic: () {
            if (profiles.any((p) => p.id == id)) activeProfileId = id;
          },
        ).then(_refreshSubscriptionsAfterMutation),
      );
    }
  }

  bool deleteProfile(String id) {
    if (!profileWritesAllowed) return false;
    if (profiles.length == 1) {
      return false;
    }
    profiles = profiles.where((profile) => profile.id != id).toList();
    profileIdentityStates = Map<String, ProfileIdentityState>.from(
      profileIdentityStates,
    )..remove(id);
    profileIdentityStatuses = Map<String, ProfileIdentityStatus>.from(
      profileIdentityStatuses,
    )..remove(id);
    if (activeProfileId == id) {
      activeProfileId = profiles.first.id;
    }
    endpointSubscriptions.invalidateProbeResults();
    _notifyListeners();
    final mutation = _queueProfileMutation(
      () => _engine.deleteProfile(id),
      optimistic: () {
        profiles = profiles.where((p) => p.id != id).toList();
        profileIdentityStates = {...profileIdentityStates}..remove(id);
        profileIdentityStatuses = {...profileIdentityStatuses}..remove(id);
        if (activeProfileId == id && profiles.isNotEmpty) {
          activeProfileId = profiles.first.id;
        }
      },
    );
    unawaited(mutation.then(_refreshSubscriptionsAfterMutation));
    return true;
  }

  void _refreshSubscriptionsAfterMutation(bool committed) {
    if (committed && !_disposed && endpointSubscriptions.supported) {
      unawaited(endpointSubscriptions.refresh(force: true));
    }
  }

  Future<bool> _queueProfileMutation(
    Future<void> Function() mutation, {
    required void Function() optimistic,
  }) {
    if (!profileWritesAllowed) return Future.value(false);
    final generation = _dataGeneration;
    _pendingAccountViews.add(optimistic);
    return networkSettings.enqueue(() async {
      if (_clearing || generation != _dataGeneration) {
        _pendingAccountViews.remove(optimistic);
        return false;
      }
      var succeeded = false;
      try {
        await mutation();
        succeeded = true;
      } on Object catch (error) {
        lastError = userFacingError(strings, error);
      }
      _pendingAccountViews.remove(optimistic);
      try {
        await _refreshProfileCatalog();
      } on Object {
        // Keep the current view if authoritative readback is unavailable.
        // Subsequent mutations retain their original immutable arguments.
      }
      _notifyListeners();
      return succeeded;
    });
  }

  /// Waits for already queued non-secret profile writes. Installers and tests
  /// can use this before terminating the UI process.
  Future<void> flushProfileWrites() => networkSettings.flushed;

  void _notifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Suspend presentation work while retaining desktop control/tray observation.
  void setUiVisible(bool visible) {
    if (_disposed || visible == _uiVisible) return;
    _uiVisible = visible;
    _syncScenarioVisibility();
    _uiObservationGeneration++;
    quality.setObservationVisible(visible && _observationVisible);
    diagnostics.setObservationVisible(visible && _observationVisible);
    if (visible && initialized) {
      // Retire a pre-hide status reply. The request owner retries after that
      // reply settles, so visibility never adds concurrent control requests.
      _observationGeneration++;
      _snapshotRevision++;
      unawaited(refreshSnapshot(silent: true));
    }
    _notifyListeners();
  }

  /// Suspend Android control observations without cancelling user operations or VPN work.
  void setObservationVisible(bool visible) {
    if (_disposed || visible == _observationVisible) return;
    _observationVisible = visible;
    _syncScenarioVisibility();
    _observationGeneration++;
    _snapshotRevision++;
    quality.setObservationVisible(visible && _uiVisible);
    diagnostics.setObservationVisible(visible && _uiVisible);
    networkSettings.setObservationVisible(visible);
    if (!visible) {
      _stopPolling();
      _snapshotReconnectTimer?.cancel();
      _snapshotReconnectTimer = null;
      _bootstrapRetryTimer?.cancel();
      _bootstrapRetryTimer = null;
      _snapshotSubscriptionGeneration++;
      unawaited(_cancelSnapshotSubscription());
    } else if (initialized) {
      unawaited(refreshHideFromRecents());
      if (_engine.supportsSnapshotEvents) {
        unawaited(_subscribeToSnapshotEvents());
      }
      if (snapshot.isConnected ||
          snapshot.isTransitional ||
          snapshotStreamDegraded) {
        _startPolling(force: snapshotStreamDegraded);
      }
      unawaited(_finishBootstrap());
    }
  }

  void _startPolling({bool force = false}) {
    if (_disposed || !_observationVisible) return;
    if (_engine.supportsSnapshotEvents && !force) {
      return;
    }
    if (_snapshotTimer != null) {
      return;
    }
    _snapshotTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(refreshSnapshot(silent: true)),
    );
  }

  void _stopPolling() {
    _snapshotTimer?.cancel();
    _snapshotTimer = null;
  }

  Future<void> _subscribeToSnapshotEvents() async {
    if (_disposed || !_observationVisible || !_engine.supportsSnapshotEvents) {
      return;
    }
    _snapshotReconnectTimer?.cancel();
    _snapshotReconnectTimer = null;
    final generation = ++_snapshotSubscriptionGeneration;
    await _cancelSnapshotSubscription();
    if (_disposed ||
        _clearing ||
        !_observationVisible ||
        generation != _snapshotSubscriptionGeneration) {
      return;
    }
    _snapshotSubscription = _engine.snapshotEvents.listen(
      (EngineSnapshotEvent event) => _handleSnapshotEvent(event, generation),
      onError: (Object error, StackTrace stackTrace) =>
          _handleSnapshotEventError(error, stackTrace, generation),
      onDone: () => _handleSnapshotEventDone(generation),
      cancelOnError: false,
    );
    unawaited(networkSettings.refresh());
  }

  Future<void> _cancelSnapshotSubscription() {
    final previous = _snapshotSubscription;
    _snapshotSubscription = null;
    if (previous == null) return _snapshotCancellation ?? Future<void>.value();
    final cancellation = previous.cancel();
    late final Future<void> barrier;
    barrier = cancellation.whenComplete(() {
      if (identical(_snapshotCancellation, barrier)) {
        _snapshotCancellation = null;
      }
    });
    _snapshotCancellation = barrier;
    return barrier;
  }

  void _handleSnapshotEvent(EngineSnapshotEvent event, int generation) {
    if (_disposed ||
        _clearing ||
        !_observationVisible ||
        generation != _snapshotSubscriptionGeneration) {
      return;
    }
    final next = event.snapshot;
    final deferError = next != null && _connectionErrorNeedsReadback(next);
    // Repeated unconfirmed snapshots must not invalidate their status read.
    if ((next != null && !deferError) || event.networkQuality != null) {
      _snapshotRevision++;
    }
    _snapshotStreamEstablished = true;
    final wasDegraded = snapshotStreamDegraded;
    _snapshotReconnectAttempt = 0;
    _snapshotReconnectTimer?.cancel();
    _snapshotReconnectTimer = null;
    snapshotStreamDegraded = false;
    quality.markStreamUnavailable(false);
    _stopPolling();
    diagnostics.handleEngineEvent(event);
    if (wasDegraded) {
      unawaited(diagnostics.restore(silent: true));
    }
    final handledGeoProgress = event.geoProgress != null && _geoOperationActive;
    if (handledGeoProgress) {
      final progress = event.geoProgress!;
      geoProgress = progress.total > 0 && progress.completed >= progress.total
          ? null
          : progress;
      _notifyListeners();
    }
    final nextQuality = event.networkQuality ?? event.snapshot?.networkQuality;
    final handledNetworkQuality =
        _uiVisible &&
        nextQuality != null &&
        (nextQuality != networkQuality ||
            nextQuality.sampledAt != networkQuality?.sampledAt);
    if (_uiVisible && nextQuality != null && event.snapshot == null) {
      networkQuality = nextQuality;
    }
    final handledCapabilities =
        event.capabilities != null && event.capabilities != engineCapabilities;
    if (handledCapabilities) {
      engineCapabilities = event.capabilities;
    }
    if (event.networkSettings != null) {
      networkSettings.accept(event.networkSettings!);
    }
    if (event.endpointSubscriptionProbeProgress case final progress?) {
      endpointSubscriptions.acceptProbeProgress(progress);
    }
    final command = _pendingConnection;
    // An error may have been sampled before Stop and delivered after its reply.
    // While Stop is pending, its reply reconciles deferred observations.
    if (deferError && command?.awaitingStopReply != true) {
      unawaited(refreshSnapshot(silent: true));
    }
    if (next != null && !deferError) _initialStatusLoaded = true;
    if (next == null ||
        !(command?.observe(next, defer: deferError) ?? !deferError)) {
      if ((wasDegraded || handledNetworkQuality || handledCapabilities) &&
          !handledGeoProgress) {
        _notifyListeners();
      }
      return;
    }
    final nextError = _connectionBanner(next);
    final errorChanged = nextError != null && nextError != lastError;
    // Presentation equality intentionally ignores quality timestamps. The
    // observation stream must still ingest an unchanged, newly sampled frame,
    // even when its quality-only companion arrived before this full snapshot.
    final snapshotChanged =
        next != snapshot ||
        next.networkQuality?.sampledAt != snapshot.networkQuality?.sampledAt;
    if (!snapshotChanged &&
        !errorChanged &&
        !wasDegraded &&
        !handledNetworkQuality &&
        !handledCapabilities) {
      return;
    }
    snapshot = next;
    _notifyListeners();
  }

  void _handleSnapshotEventError(
    Object error,
    StackTrace stackTrace,
    int generation,
  ) {
    _markSnapshotStreamUnavailable(generation);
  }

  void _handleSnapshotEventDone(int generation) {
    _markSnapshotStreamUnavailable(generation);
  }

  void _markSnapshotStreamUnavailable(int generation) {
    if (_disposed ||
        _clearing ||
        !_observationVisible ||
        generation != _snapshotSubscriptionGeneration) {
      return;
    }
    final established = _snapshotStreamEstablished;
    if (established) {
      snapshotStreamDegraded = true;
      quality.markStreamUnavailable(true);
      diagnostics.markEventStreamUnavailable();
    }
    _startPolling(force: true);
    if (_snapshotReconnectTimer == null) {
      final delay =
          _snapshotReconnectDelays[_snapshotReconnectAttempt.clamp(
            0,
            _snapshotReconnectDelays.length - 1,
          )];
      if (_snapshotReconnectAttempt < _snapshotReconnectDelays.length - 1) {
        _snapshotReconnectAttempt += 1;
      }
      _snapshotReconnectTimer = Timer(delay, () {
        _snapshotReconnectTimer = null;
        unawaited(_subscribeToSnapshotEvents());
      });
    }
    if (established) {
      _notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _pendingConnection = null;
    settingsNavigationRequests.dispose();
    _adsTimer?.cancel();
    _zeroTrustCurrentOwner = null;
    _onboardingPollTimer?.cancel();
    _bootstrapGeneration++;
    _bootstrapRetryTimer?.cancel();
    _connectionIntent++;
    _updateOperationGeneration += 1;
    _updateCancellation?.cancel();
    _updateCancellation = null;
    _stopPolling();
    _snapshotReconnectTimer?.cancel();
    _snapshotReconnectTimer = null;
    _snapshotSubscriptionGeneration += 1;
    unawaited(_cancelSnapshotSubscription());
    diagnostics.dispose();
    quality.dispose();
    scenarios.dispose();
    endpointSubscriptions.dispose();
    networkSettings.dispose();
    final controlReleases = _controlOperationReleases.toList().map(
      (release) => release().catchError((Object _) {
        // Activity destruction independently releases every native owner. A
        // disappearing MethodChannel cannot acknowledge additional cleanup.
      }),
    );
    unawaited(
      Future.wait<void>([
        networkSettings.flushed,
        ...controlReleases,
      ]).whenComplete(_engine.dispose),
    );
    super.dispose();
  }
}

/// Engine observations during one local connection command, independent of
/// the optimistic Preparing or Disconnecting state shown before its receipt.
class _ConnectionCommand {
  _ConnectionCommand(this.intent, this.initial, {this.stopping = false})
    : latest = initial;

  final int intent;
  final EngineSnapshot initial;
  final bool stopping;
  bool acknowledged = false;
  EngineSnapshot latest;
  EngineSnapshot? _atDispatch;
  EngineSnapshot? afterDispatch;
  int acceptedObservations = 0;
  bool get sawChange => acceptedObservations != 0;
  bool get dispatched => _atDispatch != null;
  bool get awaitingStopReply => stopping && !acknowledged;

  static bool replyUnavailable(Object error) =>
      error is TimeoutException ||
      error is EngineException &&
          (error.code.startsWith('ENGINE_IPC_') ||
              const {
                'ENGINE_REQUEST_TIMEOUT',
                'ENGINE_START_TIMEOUT',
                'ENGINE_CLOSED',
                'ENGINE_UNAVAILABLE',
              }.contains(error.code));

  void dispatch() => _atDispatch = latest;

  bool observe(EngineSnapshot next, {bool defer = false}) {
    final baseline = _atDispatch ?? initial;
    if (dispatched) afterDispatch = next;
    if (defer) return false;
    latest = next;
    if (!acknowledged &&
        !sawChange &&
        (sameState(baseline, next) ||
            !stopping &&
                baseline.phase == ConnectionPhase.error &&
                next.phase == ConnectionPhase.disconnected)) {
      return false;
    }
    if (dispatched) acceptedObservations++;
    return true;
  }

  static bool sameState(EngineSnapshot a, EngineSnapshot b) =>
      a.phase == b.phase &&
      a.transport == b.transport &&
      a.addressFamily == b.addressFamily &&
      a.dataPlane == b.dataPlane &&
      listEquals(a.activeListeners, b.activeListeners) &&
      listEquals(a.frontends, b.frontends) &&
      a.connectionErrorKey == b.connectionErrorKey &&
      a.killSwitchState == b.killSwitchState &&
      a.tunnelInterfacePresent == b.tunnelInterfacePresent &&
      a.platformLockdown == b.platformLockdown &&
      a.alwaysOn == b.alwaysOn;
}

String _newUuidV4() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((value) => value.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
      '${hex.substring(20)}';
}
