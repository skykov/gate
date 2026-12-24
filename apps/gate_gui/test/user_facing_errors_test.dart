import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gate/core/app_strings.dart';
import 'package:gate/core/engine_code_aliases.dart';
import 'package:gate/core/l10n/catalogs.dart';
import 'package:gate/core/scenario_errors.dart';
import 'package:gate/core/user_facing_errors.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/screens/proxy_screen.dart';
import 'package:gate/services/engine_client.dart';
import 'package:gate/services/update_downloader.dart';
import 'package:gate/state/app_controller.dart';
import 'package:gate/widgets/direct_dns_editor.dart';

import 'app_test.dart' show FakeEngineClient;

const _privateError =
    'decode failed: C:/Users/private/token 192.0.2.1 secret=123';

class _FailingConnection extends FakeEngineClient {
  _FailingConnection([
    this.error = const EngineException(
      'ENGINE_IPC_INVALID_RESPONSE',
      _privateError,
    ),
  ]);

  final Object error;

  @override
  Future<EngineSnapshot> retry() async => throw error;
}

class _LockedAccountEngine extends FakeEngineClient {
  @override
  Future<ProfileCatalog> importLegacyProfiles(
    List<GateProfile> profiles,
    String activeProfileId,
  ) async {
    final catalog = await super.importLegacyProfiles(profiles, activeProfileId);
    if (calls.contains('connect')) return catalog;
    return ProfileCatalog(
      profiles: catalog.profiles,
      activeProfileId: catalog.activeProfileId,
      identityStates: {catalog.activeProfileId: ProfileIdentityState.locked},
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'unusable H3 datagrams suggest HTTP/2 without exposing backend text',
    () {
      for (final locale in [
        LocalePreference.english,
        LocalePreference.simplifiedChinese,
      ]) {
        final strings = AppStrings(locale);
        final message = userFacingFailure(
          strings,
          code: 'H3_DATAGRAM_UNAVAILABLE',
          details: _privateError,
        );
        expect(message, contains(strings.get('diag_fix_try_http2')));
        expect(message, isNot(contains(_privateError)));
      }
    },
  );

  test(
    'startup skips the locked account and a manual connection refreshes its status',
    () async {
      SharedPreferences.setMockInitialValues({'onboarding_complete': true});
      final engine = _LockedAccountEngine()
        ..legacyProfilesImported = true
        ..storedProfiles = [
          GateProfile.defaultProfile().copyWith(autoConnect: true),
        ];
      final controller = AppController(engine);
      addTearDown(controller.dispose);
      await controller.initialize();
      expect(
        controller.identityState(controller.activeProfileId),
        ProfileIdentityState.locked,
      );
      expect(engine.calls, isNot(contains('connect')));
      await controller.connectOrDisconnect();
      await Future<void>.delayed(Duration.zero);
      expect(engine.calls.where((action) => action == 'connect'), hasLength(1));
      expect(
        controller.identityState(controller.activeProfileId),
        ProfileIdentityState.ready,
      );
    },
  );

  test(
    'a locked account permits manual connection and explains authorization',
    () {
      expect(ProfileIdentityState.locked.canConnect, isTrue);
      expect(ProfileIdentityState.missing.canConnect, isFalse);
      expect(ProfileIdentityState.invalid.canConnect, isFalse);
      final strings = AppStrings(LocalePreference.simplifiedChinese);
      final message = userFacingError(
        strings,
        const EngineException('MACOS_KEYCHAIN_ACCESS_REQUIRED', _privateError),
      );
      expect(message, contains('钥匙串'));
      expect(message, isNot(contains(_privateError)));
    },
  );

  test(
    'missing macOS system proxy service points to the localized Settings section',
    () {
      for (final locale in [
        LocalePreference.english,
        LocalePreference.simplifiedChinese,
        LocalePreference.traditionalChineseHongKong,
        LocalePreference.traditionalChineseTaiwan,
      ]) {
        final strings = AppStrings(locale);
        final message = userFacingError(
          strings,
          const EngineException('MACOS_PROXY_AGENT_REQUIRED', _privateError),
        );
        expect(message, strings.get('macos_proxy_agent_required'));
        expect(message, contains(strings.get('macos_service_title')));
        expect(message, isNot(contains(_privateError)));
      }
    },
  );

  test(
    'macOS protected bootstrap refusal explains the retry without secrets',
    () {
      for (final locale in [
        LocalePreference.english,
        LocalePreference.simplifiedChinese,
        LocalePreference.traditionalChineseHongKong,
        LocalePreference.traditionalChineseTaiwan,
      ]) {
        final strings = AppStrings(locale);
        final expected = strings.get('macos_warp_connection_required');
        expect(expected, contains('WARP'));
        expect(expected, isNot(strings.get('operation_failed')));
        for (final error in [
          const EngineException(
            'MACOS_WARP_CONNECTION_REQUIRED',
            _privateError,
          ),
          PlatformException(
            code: 'MACOS_WARP_CONNECTION_REQUIRED',
            message: _privateError,
          ),
        ]) {
          expect(userFacingError(strings, error), expected);
          expect(
            userFacingError(strings, error),
            isNot(contains(_privateError)),
          );
        }
      }
    },
  );

  test(
    'update errors are localized on both native bridges without private text',
    () {
      const codes = {
        'UPDATE_CHECK_FAILED': 'update_check_failed',
        'UPDATE_CHECK_NETWORK': 'update_check_network',
        'UPDATE_CHECK_RATE_LIMITED': 'update_check_rate_limited',
        'UPDATE_CHECK_UNAVAILABLE': 'update_check_unavailable',
        'UPDATE_CHECK_RESPONSE_TOO_LARGE': 'update_check_response_too_large',
        'UPDATE_CHECK_INVALID_RESPONSE': 'update_check_invalid_response',
      };
      for (final locale in LocalePreference.values.where(
        (l) => l != LocalePreference.system,
      )) {
        final strings = AppStrings(locale);
        final messages = <String>{};
        for (final entry in codes.entries) {
          final expected = strings.get(entry.value);
          expect(expected, isNot(entry.value));
          expect(expected, isNot(strings.get('operation_failed')));
          messages.add(expected);
          for (final error in [
            EngineException(entry.key, _privateError),
            PlatformException(code: entry.key, message: _privateError),
          ]) {
            expect(userFacingError(strings, error), expected);
            expect(
              userFacingError(strings, error),
              isNot(contains(_privateError)),
            );
          }
          if (locale != LocalePreference.english) {
            expect(
              expected,
              isNot(AppStrings(LocalePreference.english).get(entry.value)),
            );
          }
        }
        expect(messages, hasLength(codes.length));
      }
    },
  );

  test('credential persistence and application failures remain distinct', () {
    for (final locale in [
      LocalePreference.english,
      LocalePreference.simplifiedChinese,
    ]) {
      final strings = AppStrings(locale);
      expect(
        userFacingFailure(strings, code: 'PROXY_AUTH_APPLY_FAILED'),
        strings.get('settings_failed'),
      );
      expect(
        userFacingFailure(strings, code: 'PROXY_AUTH_SAVE_FAILED'),
        strings.get('settings_save_failed'),
      );
      expect(
        userFacingFailure(strings, code: 'PROXY_AUTH_UNSUPPORTED'),
        strings.get('settings_unsupported'),
      );
    }
  });

  test('replies and asynchronous failures never expose backend text', () async {
    for (final locale in [
      LocalePreference.english,
      LocalePreference.simplifiedChinese,
    ]) {
      final app = AppController(_FailingConnection())
        ..localePreference = locale;
      addTearDown(app.dispose);
      await app.retry();
      expect(app.lastError, app.strings.get('engine_unavailable'));
      app.snapshot = const EngineSnapshot(
        phase: ConnectionPhase.error,
        errorCode: 'FUTURE_PRIVATE_ERROR',
        warning: _privateError,
      );
      expect(
        app.lastError,
        app.strings.get('operation_failed'),
      );
      expect(app.lastError, isNot(contains('192.0.2.1')));
      expect(app.lastError, isNot(contains('secret')));
    }
  });

  test(
    'unknown failures and timeouts have translated, actionable messages',
    () {
      for (final locale in LocalePreference.values.where(
        (l) => l != LocalePreference.system,
      )) {
        final strings = AppStrings(locale);
        final unknown = userFacingError(strings, StateError(_privateError));
        expect(unknown, strings.get('operation_failed'));
        expect(unknown, isNot('operation_failed'));
        expect(unknown, isNot(contains(_privateError)));
        expect(
          userFacingError(strings, TimeoutException(_privateError)),
          strings.get('operation_timeout'),
        );
        if (locale != LocalePreference.english) {
          expect(
            unknown,
            isNot(AppStrings(LocalePreference.english).get('operation_failed')),
          );
        }
      }
    },
  );

  test('a failed download names the download, not the server response', () {
    for (final locale in LocalePreference.values.where(
      (l) => l != LocalePreference.system,
    )) {
      final strings = AppStrings(locale);
      final message = userFacingError(
        strings,
        const UpdateDownloadException(
          'The update server returned HTTP 403.',
          code: 'http_403',
        ),
      );
      expect(
        message,
        '${strings.get('diag_fail_UPDATE_DOWNLOAD_FAILED')}\n'
        '${strings.get('diag_fix_retry')}',
      );
      expect(message, isNot(contains('http_')));
      expect(message, isNot(contains('403')));
      expect(message, isNot(contains('operation_failed')));
    }
  });

  test('a download of the wrong size asks for a fresh download', () {
    for (final locale in LocalePreference.values.where(
      (l) => l != LocalePreference.system,
    )) {
      final strings = AppStrings(locale);
      for (final code in ['size_mismatch', 'size_exceeded', 'size_truncated']) {
        final message = userFacingError(
          strings,
          UpdateDownloadException('The update file was 10 bytes.', code: code),
        );
        expect(
          message,
          '${strings.get('diag_fail_UPDATE_DOWNLOAD_SIZE_MISMATCH')}\n'
          '${strings.get('diag_fix_download_update_again')}',
        );
        expect(message, isNot(contains(code)));
      }
    }
  });

  test('a transitional failure keeps timeout and recovery context', () async {
    for (final error in [
      TimeoutException(_privateError),
      const EngineException(
        'WINDOWS_RECOVERY_EXHAUSTED',
        'Wintun: $_privateError',
      ),
    ]) {
      final app = AppController(_FailingConnection(error))
        ..localePreference = LocalePreference.simplifiedChinese
        ..snapshot = const EngineSnapshot(phase: ConnectionPhase.preparing);
      addTearDown(app.dispose);
      await app.retry();
      expect(app.snapshot.phase, ConnectionPhase.error);
      expect(app.lastError, userFacingError(app.strings, error));
      expect(app.lastError, isNot(contains(_privateError)));
    }
  });

  test('credential errors identify the field and retain UTF-8 byte limits', () {
    expect(proxyAuthError('', ''), isNull);
    expect(proxyAuthError('', 'password'), (key: 'required', username: true));
    expect(proxyAuthError('user', ''), (key: 'required', username: false));
    expect(proxyAuthError('user:name', 'password')?.key, 'username_colon');
    expect(proxyAuthError('user\u0000name', 'password')?.key, 'username_null');
    expect(proxyAuthError('名' * 85, '密' * 85), isNull);
    expect(proxyAuthError('名' * 86, 'password'), (
      key: 'input_too_long_bytes',
      username: true,
    ));
    expect(proxyAuthError('user', '密' * 86), (
      key: 'input_too_long_bytes',
      username: false,
    ));
  });

  test(
    'DNS errors distinguish syntax, duplicate, count and prohibited addresses',
    () {
      expect(directDnsBootstrapError(''), 'required');
      expect(directDnsBootstrapError('dns.example'), 'invalid_address');
      expect(
        directDnsBootstrapError('::1 0:0:0:0:0:0:0:1'),
        'dns_duplicate_address',
      );
      for (final address in [
        '0.0.0.0',
        '224.0.0.1',
        '255.255.255.255',
        '::',
        'ff02::1',
        'fe80::1',
      ]) {
        expect(directDnsBootstrapError(address), 'dns_address_not_allowed');
      }
      expect(
        directDnsBootstrapError(
          List.generate(9, (i) => '192.0.2.${i + 1}').join('\n'),
        ),
        'nq_dns_invalid_bootstrap',
      );
      expect(directDnsBootstrapError('192.0.2.1\n2001:db8::1'), isNull);
    },
  );
  test(
    'Proton connection failures retain their provider and accept numeric context only',
    () {
      for (final locale in [
        LocalePreference.english,
        LocalePreference.simplifiedChinese,
      ]) {
        final strings = AppStrings(locale);
        for (final suffix in [
          'AUTHENTICATION_FAILED',
          'CERTIFICATE_FAILED',
          'SERVER_RESTRICTED',
          'SESSION_LIMIT',
          'KEY_REUSED',
          'POLICY_RESTRICTED',
          'SERVER_FAILED',
          'RATE_LIMITED',
          'API_FAILED',
          'PROTOCOL_FAILED',
          'TRANSPORT_FAILED',
          'RECONNECT_REQUIRED',
        ]) {
          final message = userFacingFailure(
            strings,
            code: 'PROTON_$suffix',
            details: _privateError,
          );
          expect(message, contains('Proton'));
          expect(message, isNot(contains(_privateError)));
          expect(message, isNot(contains('设置 WARP 账号')));
          expect(message, isNot(contains('Set up WARP')));
        }
        expect(
          userFacingFailure(
            strings,
            code: 'PROTON_AUTHENTICATION_FAILED',
            protonContext: 'proton api 401 http 401',
          ),
          contains('Proton API 401 · HTTP 401'),
        );
        expect(
          userFacingFailure(
            strings,
            code: 'PROTON_CERTIFICATE_FAILED',
            protonContext: 'proton agent 86102',
          ),
          contains('Proton agent 86102'),
        );
        for (final value in [
          _privateError,
          'proton agent uid',
          'proton api 401 http 401 token',
        ]) {
          expect(
            userFacingFailure(
              strings,
              code: 'PROTON_API_FAILED',
              protonContext: value,
            ),
            isNot(contains(value)),
          );
        }
        expect(
          userFacingFailure(strings, code: 'AUTHENTICATION_FAILED'),
          strings.get('diag_fix_refresh_or_replace_identity'),
        );
      }
    },
  );

  test('a data folder Gate cannot reach names the folder, not a retry', () {
    for (final id in kCatalogs.keys) {
      final parts = id.split('_');
      final strings = AppStrings(
        LocalePreference.system,
        systemLocale: Locale(parts.first, parts.length > 1 ? parts[1] : null),
      );
      final message = userFacingFailure(strings, code: 'APP_DATA_UNAVAILABLE');
      expect(
        message,
        '${strings.get('diag_fail_APP_DATA_UNAVAILABLE')}\n'
        '${strings.get('diag_fix_check_app_data')}',
        reason: id,
      );
      // The generic fallback would tell the user to retry and export a
      // bundle, which cannot clear a blocked write.
      expect(message, isNot(contains(strings.get('operation_failed'))));
      expect(message, isNot(contains(strings.get('diag_fix_default'))));
    }
  });

  test('a quarantined engine points at the program files, not a retry', () {
    const codes = <String>[
      'ENGINE_BINARY_MISSING',
      'ENGINE_START_FAILED',
      'ENGINE_START_TIMEOUT',
    ];
    for (final id in kCatalogs.keys) {
      final parts = id.split('_');
      final strings = AppStrings(
        LocalePreference.system,
        systemLocale: Locale(parts.first, parts.length > 1 ? parts[1] : null),
      );
      for (final code in codes) {
        final message = userFacingFailure(strings, code: code);
        expect(
          message,
          '${strings.get('diag_fail_$code')}\n'
          '${strings.get('diag_fix_check_engine_files')}',
          reason: '$id/$code',
        );
      }
    }
  });

  test('a service that stopped answering keeps its own name', () {
    // The desktop client raises these four itself, so no engine code path can
    // give them a title. Without them the banner read "operation failed" for a
    // request the service never answered, which is what the user reported.
    const remedies = <String, String>{
      'ENGINE_REQUEST_TIMEOUT': 'diag_fix_retry',
      'ENGINE_CLOSED': 'diag_fix_retry',
      'ENGINE_IPC_UNAVAILABLE': 'diag_fix_check_engine_files',
      'ENGINE_REQUEST_CANCELLED': 'diag_fix_none',
    };
    for (final id in kCatalogs.keys) {
      final parts = id.split('_');
      final strings = AppStrings(
        LocalePreference.system,
        systemLocale: Locale(parts.first, parts.length > 1 ? parts[1] : null),
      );
      for (final entry in remedies.entries) {
        expect(
          userFacingFailure(strings, code: entry.key),
          '${strings.get('diag_fail_${entry.key}')}\n'
          '${strings.get(entry.value)}',
          reason: '$id/${entry.key}',
        );
      }
    }
  });

  test('an unnamed code still falls back to the neutral retry text', () {
    final strings = AppStrings(
      LocalePreference.system,
      systemLocale: const Locale('en'),
    );
    // Codes can come from platform plugins, and a plugin is free to put
    // anything in that field, so the banner prints nothing it cannot translate
    // and nothing that came from outside this app.
    expect(
      userFacingFailure(strings, code: 'SOMETHING_NEW_FAILED'),
      strings.get('operation_failed'),
    );
    expect(
      userFacingFailure(strings, code: ''),
      strings.get('operation_failed'),
    );
    expect(userFacingFailure(strings), strings.get('operation_failed'));
  });

  test('engine control failures say which part stopped, not "try again"', () {
    // The control layer collapses the engine's own failures into rolling codes
    // that never appear in Diagnostics. Without titles of their own they all
    // reached the banner as the generic operation_failed text.
    const remedies = <String, String>{
      'DATA_PLANE_FAILED': 'diag_fix_default',
      'PROXY_LISTENER_FAILED': 'diag_fix_default',
      'PLATFORM_VPN_FAILED': 'diag_fix_restore_platform_state',
      'GEO_RULES_FAILED': 'diag_fix_default',
      'PERSISTENCE_FAILED': 'diag_fix_check_app_data',
      'VPN_GATE_FAILED': 'diag_fix_default',
    };
    for (final id in kCatalogs.keys) {
      final parts = id.split('_');
      final strings = AppStrings(
        LocalePreference.system,
        systemLocale: Locale(parts.first, parts.length > 1 ? parts[1] : null),
      );
      for (final entry in remedies.entries) {
        expect(
          userFacingFailure(strings, code: entry.key),
          '${strings.get('diag_fail_${entry.key}')}\n'
          '${strings.get(entry.value)}',
          reason: '$id/${entry.key}',
        );
      }
    }
  });

  test('a refused diagnostic export names the folder it needs', () {
    // Exporting a bundle fails at the destination Gate cannot write, and a
    // cancel that raced the end of a run is already settled. Without titles of
    // their own these three reached the diagnostics banner as operation_failed.
    const remedies = <String, String>{
      'DIAGNOSTICS_EXPORT_FAILED': 'diag_fix_export_bundle',
      'DIAGNOSTICS_DESTINATION_FAILED': 'diag_fix_export_bundle',
      'DIAGNOSTICS_IN_PROGRESS': 'diag_fix_retry',
      'DIAGNOSTICS_NOT_STARTED': 'diag_fix_none',
      'DIAGNOSTIC_SESSION_MISMATCH': 'diag_fix_none',
    };
    for (final id in kCatalogs.keys) {
      final parts = id.split('_');
      final strings = AppStrings(
        LocalePreference.system,
        systemLocale: Locale(parts.first, parts.length > 1 ? parts[1] : null),
      );
      for (final entry in remedies.entries) {
        expect(
          userFacingFailure(strings, code: entry.key),
          '${strings.get('diag_fail_${entry.key}')}\n'
          '${strings.get(entry.value)}',
          reason: '$id/${entry.key}',
        );
      }
      // Android's diagnostics coordinator spells the expired-session code with
      // a plural prefix while the catalogue entry is singular.
      expect(
        userFacingFailure(strings, code: 'DIAGNOSTICS_SESSION_MISMATCH'),
        '${strings.get('diag_fail_DIAGNOSTIC_SESSION_MISMATCH')}\n'
        '${strings.get('diag_fix_none')}',
        reason: '$id/DIAGNOSTICS_SESSION_MISMATCH',
      );
    }
  });

  test('a secret that could not leave Gate names its exit', () {
    // Copying the license key and exporting config.json both hand a secret
    // out of Gate; when the clipboard is busy or the folder refuses the
    // write, the engine reports SENSITIVE_OUTPUT_FAILED for either.
    const remedies = <String, String>{
      'SENSITIVE_OUTPUT_FAILED': 'diag_fix_copy_or_save_secret',
    };
    for (final id in kCatalogs.keys) {
      final parts = id.split('_');
      final strings = AppStrings(
        LocalePreference.system,
        systemLocale: Locale(parts.first, parts.length > 1 ? parts[1] : null),
      );
      for (final entry in remedies.entries) {
        expect(
          userFacingFailure(strings, code: entry.key),
          '${strings.get('diag_fail_${entry.key}')}\n'
          '${strings.get(entry.value)}',
          reason: '$id/${entry.key}',
        );
      }
    }
  });

  test('Android refusals that never reach a prompt still name their cause', () {
    // These codes leave the Android shell without a Gate prompt in front of
    // them: a skipped confirmation, an unusable profile, an unconfirmed Proton
    // result, unaccepted Cloudflare terms or a missing WARP identity.
    const remedies = <String, String>{
      'CONFIRMATION_REQUIRED': 'diag_fix_confirm_action',
      'INVALID_PROFILE': 'diag_fix_default',
      'PROTON_RESULT_UNCONFIRMED': 'diag_fix_retry',
      'TERMS_NOT_ACCEPTED': 'diag_fix_accept_terms',
      'WARP_IDENTITY_REQUIRED': 'diag_fix_refresh_or_replace_identity',
    };
    for (final id in kCatalogs.keys) {
      final parts = id.split('_');
      final strings = AppStrings(
        LocalePreference.system,
        systemLocale: Locale(parts.first, parts.length > 1 ? parts[1] : null),
      );
      for (final entry in remedies.entries) {
        final message = userFacingFailure(strings, code: entry.key);
        expect(
          message,
          '${strings.get('diag_fail_${entry.key}')}\n'
          '${strings.get(entry.value)}',
          reason: '$id/${entry.key}',
        );
        expect(
          message,
          isNot(strings.get('operation_failed')),
          reason: '$id/${entry.key}',
        );
      }
    }
  });

  test('a broken update names its own repair, never a retry', () {
    // Retrying from inside Gate cannot fix any of these: the package is
    // already on disk, and the install shape or the helper is what failed.
    const remedies = <String, String>{
      'UPDATE_STORAGE_UNAVAILABLE': 'diag_fix_check_app_data',
      'UPDATE_PACKAGE_INVALID': 'diag_fix_download_update_again',
      'UPDATE_HELPER_UNAVAILABLE': 'diag_fix_check_engine_files',
      'UPDATE_PLATFORM_UNSUPPORTED': 'diag_fix_install_manually',
      'UPDATE_INSTALL_LAUNCH_FAILED': 'diag_fix_install_manually',
      'UPDATE_INSTALL_SESSION_FAILED': 'diag_fix_retry',
      'UPDATE_INSTALL_PERMISSION_UNAVAILABLE':
          'diag_fix_allow_install_permission',
      'UPDATE_INSTALL_PERMISSION_DENIED': 'diag_fix_allow_install_permission',
      'UPDATE_INSTALL_IN_PROGRESS': 'diag_fix_retry',
      'UPDATE_INSTALL_CANCELLED': 'diag_fix_none',
      'UPDATE_INSTALL_CONFIRM_UNAVAILABLE': 'diag_fix_download_update_again',
      'UPDATE_DISCONNECT_FAILED': 'diag_fix_retry',
    };
    for (final id in kCatalogs.keys) {
      final parts = id.split('_');
      final strings = AppStrings(
        LocalePreference.system,
        systemLocale: Locale(parts.first, parts.length > 1 ? parts[1] : null),
      );
      for (final entry in remedies.entries) {
        final message = userFacingFailure(strings, code: entry.key);
        expect(
          message,
          '${strings.get('diag_fail_${entry.key}')}\n'
          '${strings.get(entry.value)}',
          reason: '$id/${entry.key}',
        );
        expect(
          message,
          isNot(contains(strings.get('operation_failed'))),
          reason: '$id/${entry.key}',
        );
      }
    }
  });

  test('the banner repeats the advice the engine already attached', () {
    // `failure.rs` records `default_remediation` in every transport failure, so
    // a code the diagnostics page can explain must get the same remedy here.
    const remedies = <String, String>{
      'H3_UDP_UNREACHABLE': 'diag_fix_try_http2',
      'PMTU_REVALIDATION_EXHAUSTED': 'diag_fix_try_http2',
      'PHYSICAL_NETWORK_CHANGED': 'diag_fix_check_physical_network',
      'KILL_SWITCH_APPLY_FAILED': 'diag_fix_restore_platform_state',
      'SYSTEM_PROXY_STATE_MISMATCH': 'diag_fix_restore_platform_state',
      'ENDPOINT_PIN_RETRY_FAILED': 'diag_fix_export_diagnostics',
      'INTERNAL': 'diag_fix_export_diagnostics',
      'ENDPOINT_PIN_MISMATCH': 'diag_fix_refresh_or_replace_identity',
      'ADDRESS_ASSIGNMENT_INVALID': 'diag_fix_review_configuration',
      'DIAGNOSTIC_DEPENDENCY_FAILED': 'diag_fix_resolve_dependency',
      'DIAGNOSTIC_CANCELLED': 'diag_fix_none',
    };
    for (final id in kCatalogs.keys) {
      final parts = id.split('_');
      final strings = AppStrings(
        LocalePreference.system,
        systemLocale: Locale(parts.first, parts.length > 1 ? parts[1] : null),
      );
      for (final entry in remedies.entries) {
        final message = userFacingFailure(strings, code: entry.key);
        expect(
          message,
          '${strings.get('diag_fail_${entry.key}')}\n'
          '${strings.get(entry.value)}',
          reason: '$id/${entry.key}',
        );
        // Some locales phrase the specific remedy as a superset of the generic
        // retry sentence, so compare the whole message rather than a substring.
        expect(
          message,
          isNot(
            '${strings.get('diag_fail_${entry.key}')}\n'
            '${strings.get('diag_fix_default')}',
          ),
          reason: '$id/${entry.key}',
        );
      }
    }
  });

  test('the Debug spelling of an engine code still finds its handling', () {
    for (final entry in kCatalogs.entries) {
      final strings = _catalogStrings(entry.key);
      for (final code in const [
        'IPCUNAVAILABLE',
        'DNSUNAVAILABLE',
        'TRANSPORTUNAVAILABLE',
        'INVALIDCONFIGURATION',
        'PINMISMATCH',
        'PINREFRESHFAILED',
        'PLATFORMSETUPFAILED',
        'ENDPOINTUNREACHABLE',
      ]) {
        final resolved = engineCodeAlias(code)!;
        expect(resolved, isNot(code), reason: code);
        final text = userFacingFailure(strings, code: code);
        // The Debug spelling never survives on its own: either a catalogue
        // title or a direct repair answers it.
        expect(text, isNot(contains('[$code]')), reason: '${entry.key}/$code');
        expect(
          text,
          isNot(strings.get('operation_failed')),
          reason: '${entry.key}/$code',
        );
        expect(text, isNotEmpty, reason: '${entry.key}/$code');
      }
    }
  });

  test('a platform setup failure names the adapter, not just "try again"', () {
    // This is the failure behind "the connection never works": the adapter is
    // never created, so no amount of retrying helps and the banner has to say
    // so.
    const named = {
      'PLATFORMSETUPFAILED': 'diag_fail_PLATFORM_SETUP_FAILED',
      'PLATFORM_SETUP_FAILED': 'diag_fail_PLATFORM_SETUP_FAILED',
      'PLATFORMPERMISSIONDENIED': 'diag_fail_PLATFORM_PERMISSION_DENIED',
      'PLATFORM_PERMISSION_DENIED': 'diag_fail_PLATFORM_PERMISSION_DENIED',
      'ENDPOINTUNREACHABLE': 'diag_fail_ENDPOINT_UNREACHABLE',
    };
    for (final entry in kCatalogs.entries) {
      final strings = _catalogStrings(entry.key);
      for (final code in named.keys) {
        final text = userFacingFailure(strings, code: code);
        expect(
          text,
          contains(strings.get(named[code]!)),
          reason: '${entry.key}/$code',
        );
        expect(
          text,
          isNot(strings.get('operation_failed')),
          reason: '${entry.key}/$code',
        );
      }
    }
  });

  test('account setup failures name the answer the engine gave', () {
    // A failed registration used to fall through to "Operation failed" even
    // when the engine had already said which part of setup was refused.
    const named = {
      'REGISTRATION_FAILED': 'onboarding_failed',
      'ZERO_TRUST_REGISTRATION_FAILED': 'onboarding_failed',
      'INVALID_LICENSE_KEY': 'license_invalid',
      'ZERO_TRUST_LOGIN_REQUIRED': 'zero_trust_reauthenticate',
      'ZERO_TRUST_LOGIN_EXPIRED': 'zero_trust_login_expired',
      'ZERO_TRUST_LOGIN_DENIED': 'zero_trust_login_denied',
      'ZERO_TRUST_CONTRACT_CHANGED': 'zero_trust_contract_changed',
      'ZERO_TRUST_CALLBACK_INVALID': 'zero_trust_callback_invalid',
      'ZERO_TRUST_LOCAL_COMMIT_FAILED': 'identity_setup_failed',
      'INITIAL_IDENTITY_COMMIT_FAILED': 'identity_setup_failed',
      'INITIAL_IDENTITY_REPAIR_REQUIRED': 'identity_setup_failed',
      'INITIAL_IDENTITY_SUPERSEDED': 'onboarding_interrupted',
    };
    for (final entry in kCatalogs.entries) {
      final strings = _catalogStrings(entry.key);
      for (final code in named.keys) {
        final text = userFacingFailure(strings, code: code);
        expect(text, strings.get(named[code]!), reason: '${entry.key}/$code');
        expect(
          text,
          isNot(strings.get('operation_failed')),
          reason: '${entry.key}/$code',
        );
      }
    }
  });

  test('scene refusals keep the words the scene catalogue gives them', () {
    // Connecting while the previous scene switch was still being confirmed
    // used to show "Operation failed" although the catalogue named the wait.
    const named = {
      'SCENARIO_ACTIVATION_UNCONFIRMED': 'scenario_confirm_before_connect',
      'SCENARIO_UNCONFIRMED': 'scenario_unknown',
      'SCENARIO_RESULT_UNKNOWN': 'scenario_unknown',
      'SCENARIO_VPN_PERMISSION_REQUIRED': 'scenario_vpn_permission',
      'SCENARIO_RULES_UNAVAILABLE': 'scenario_rules_missing',
      'SCENARIO_ACCOUNT_UNAVAILABLE': 'scenario_reference_missing',
      'SCENARIO_PLATFORM_UNSUPPORTED': 'scenario_platform_unsupported',
      'SCENARIO_NOT_APPLIED': 'scenario_not_applied',
      'SCENARIO_INVALID_SETTINGS': 'scenario_settings_invalid',
      'SCENARIO_PROTECTION_UNAVAILABLE': 'protection_handoff_unavailable',
      'SCENARIO_LIMIT': 'scenario_limit',
      'SCENARIOS_UNSUPPORTED': 'scenario_unsupported',
    };
    for (final entry in kCatalogs.entries) {
      final strings = _catalogStrings(entry.key);
      for (final code in named.keys) {
        final text = userFacingFailure(strings, code: code);
        expect(text, strings.get(named[code]!), reason: '${entry.key}/$code');
        expect(
          text,
          isNot(strings.get('operation_failed')),
          reason: '${entry.key}/$code',
        );
      }
    }
  });

  test('a configuration the engine refuses names the contradiction', () {
    // The engine exits during startup when the system proxy is on without an
    // HTTP listener. The banner used to blame the antivirus and retry forever.
    const stderr =
        'Error: Config(SystemProxyRequiresHttpMode)\n';
    for (final entry in kCatalogs.entries) {
      final strings = _catalogStrings(entry.key);
      final text = userFacingFailure(
        strings,
        code: 'ENGINE_START_FAILED',
        details:
            'The local GateRoute engine exited during startup with code 1: $stderr',
      );
      expect(
        text,
        strings.get('engine_config_system_proxy_needs_http'),
        reason: entry.key,
      );
      final generic = userFacingFailure(
        strings,
        code: 'ENGINE_START_FAILED',
        details: 'The local GateRoute engine exited during startup with code 1: '
            'Error: Config(SystemProxyRequiresLoopback)',
      );
      expect(generic, strings.get('engine_config_system_proxy_needs_http'));
      final other = userFacingFailure(
        strings,
        code: 'ENGINE_START_FAILED',
        details: 'The local GateRoute engine exited during startup with code 1: '
            'Error: Config(EdgeDnsRequiresL4)',
      );
      expect(other, strings.get('engine_config_rejected'));
      // A crash that is not a config refusal keeps the file-level advice.
      final crash = userFacingFailure(
        strings,
        code: 'ENGINE_START_FAILED',
        details: 'The local GateRoute engine exited during startup with code 1: ',
      );
      expect(crash, isNot(strings.get('engine_config_rejected')));
    }
  });

  test('backup failures name the file to pick or the step to retry', () {
    const remedies = {
      'BACKUP_INVALID': 'diag_fix_choose_backup_file',
      'BACKUP_NOT_STAGED': 'diag_fix_choose_backup_file',
      'BACKUP_FAILED': 'diag_fix_retry',
      'BACKUP_BUSY': 'diag_fix_retry',
      'BACKUP_UNAVAILABLE': 'diag_fix_retry',
      'BACKUP_PASSWORD_REQUIRED': 'diag_fix_enter_backup_password',
      'BACKUP_PASSWORD_WRONG': 'diag_fix_enter_backup_password',
      'BACKUP_PASSWORD_WEAK': 'diag_fix_choose_backup_password',
    };
    for (final entry in kCatalogs.entries) {
      final strings = _catalogStrings(entry.key);
      for (final item in remedies.entries) {
        final text = userFacingFailure(strings, code: item.key);
        expect(
          text,
          '${strings.get('diag_fail_${item.key}')}\n${strings.get(item.value)}',
          reason: '${entry.key}/${item.key}',
        );
        expect(text, isNot(strings.get('operation_failed')));
      }
    }
  });

  test('device storage failures name the data that could not be saved', () {
    const remedies = {
      'CLEAR_ALL_FAILED': 'diag_fix_retry',
      'LOCAL_PREFERENCES_FAILED': 'diag_fix_check_app_data',
      'PROFILE_STORE_FAILED': 'diag_fix_check_app_data',
      'PER_APP_STORE_FAILED': 'diag_fix_check_app_data',
      'PER_APP_CATALOG_FAILED': 'diag_fix_retry',
      'CHAIN_FILE_READ_FAILED': 'diag_fix_choose_chain_file',
    };
    const aliases = {
      'RECENTS_SETTINGS_FAILED': 'diag_fail_LOCAL_PREFERENCES_FAILED',
      'PLATFORM_LOCALE_SAVE_FAILED': 'diag_fail_LOCAL_PREFERENCES_FAILED',
      'ENGINE_IPC_CLOSED': 'diag_fail_ENGINE_IPC_UNAVAILABLE',
      'ENGINE_IPC_TIMEOUT': 'diag_fail_ENGINE_REQUEST_TIMEOUT',
    };
    for (final entry in kCatalogs.entries) {
      final strings = _catalogStrings(entry.key);
      for (final item in remedies.entries) {
        final text = userFacingFailure(strings, code: item.key);
        expect(
          text,
          '${strings.get('diag_fail_${item.key}')}\n${strings.get(item.value)}',
          reason: '${entry.key}/${item.key}',
        );
        expect(text, isNot(strings.get('operation_failed')));
      }
      for (final alias in aliases.entries) {
        expect(
          userFacingFailure(strings, code: alias.key),
          contains(strings.get(alias.value)),
          reason: '${entry.key}/${alias.key}',
        );
      }
    }
  });

  test('subscription failures name a busy store, a failed save and an unconfirmed result', () {
    const labels = <String, String>{
      'SUBSCRIPTION_BUSY': 'sub_err_busy',
      'SUBSCRIPTION_STORAGE_UNAVAILABLE': 'sub_err_storage',
      'SUBSCRIPTION_INVALID_REQUEST': 'sub_err_invalid_request',
      'SUBSCRIPTION_PROBE_UNAVAILABLE': 'sub_err_probe_unavailable',
      'SUBSCRIPTION_RESULT_UNKNOWN': 'sub_err_result_unknown',
    };
    for (final entry in kCatalogs.entries) {
      final strings = _catalogStrings(entry.key);
      final unavailable = strings.get('sub_err_unavailable');
      for (final item in labels.entries) {
        final label = strings.subscriptionErrorLabel(item.key);
        expect(
          label,
          strings.get(item.value),
          reason: '${entry.key}/${item.key}',
        );
        expect(label, isNot(unavailable), reason: '${entry.key}/${item.key}');
      }
      expect(
        strings.subscriptionErrorLabel('SUBSCRIPTION_UNAVAILABLE'),
        unavailable,
        reason: entry.key,
      );
    }
  });

  test('Android control requests that overlap or close say so', () {
    // The Android shell rejects a second control request while one is still
    // running and reports a UI that closed mid-request. Without catalogue
    // titles all of these reached the banner as operation_failed.
    const remedies = <String, String>{
      'DISCONNECT_IN_PROGRESS': 'diag_fix_retry',
      'RECONFIGURE_IN_PROGRESS': 'diag_fix_retry',
      'CLEAR_ALL_IN_PROGRESS': 'diag_fix_retry',
      'CLEAR_ALL_CANCELLED': 'diag_fix_retry',
      'SENSITIVE_OUTPUT_IN_PROGRESS': 'diag_fix_retry',
      'SENSITIVE_OUTPUT_CANCELLED': 'diag_fix_retry',
    };
    for (final id in kCatalogs.keys) {
      final strings = _catalogStrings(id);
      for (final entry in remedies.entries) {
        expect(
          userFacingFailure(strings, code: entry.key),
          '${strings.get('diag_fail_${entry.key}')}\n'
          '${strings.get(entry.value)}',
          reason: '$id/${entry.key}',
        );
      }
      // Android's diagnostics coordinator sends the plural spelling while the
      // catalogue entry is singular.
      expect(
        userFacingFailure(strings, code: 'DIAGNOSTICS_CANCELLED'),
        '${strings.get('diag_fail_DIAGNOSTIC_CANCELLED')}\n'
        '${strings.get('diag_fix_none')}',
        reason: '$id/DIAGNOSTICS_CANCELLED',
      );
    }
  });

  test('scene failures name a busy store, a stale scene and a lost one', () {
    const labels = <String, String>{
      'SCENARIO_BUSY': 'scenario_busy',
      'SCENARIO_STALE_REVISION': 'scenario_stale_revision',
      'SCENARIO_PREVIEW_STALE': 'scenario_preview_stale',
      'SCENARIO_NOT_FOUND': 'scenario_not_found',
      'SCENARIO_STORAGE_UNAVAILABLE': 'scenario_storage_failed',
      'SCENARIO_SAVE_FAILED': 'scenario_storage_failed',
      'SCENARIO_OPERATION_REUSED': 'scenario_operation_reused',
      'SCENARIO_RESTORE_UNAVAILABLE': 'scenario_restore_unavailable',
      'SCENARIO_QUERY_FAILED': 'scenario_query_failed',
      'SCENARIO_INVALID_NAME': 'scenario_validation_name',
    };
    for (final entry in kCatalogs.entries) {
      final strings = _catalogStrings(entry.key);
      final fallback = strings.get('scenario_save_failed');
      for (final item in labels.entries) {
        final label = strings.get(scenarioErrorKey(item.key));
        expect(
          label,
          strings.get(item.value),
          reason: '${entry.key}/${item.key}',
        );
        expect(label, isNot(fallback), reason: '${entry.key}/${item.key}');
      }
    }
  });
  test('a Windows system proxy failure names the proxy, not the generic retry', () {
    // The Windows agent reports SYSTEM_PROXY_APPLY_FAILED when it cannot set
    // the system proxy; without a catalogue title and a repair the banner said
    // only "Operation failed".
    for (final id in kCatalogs.keys) {
      final strings = _catalogStrings(id);
      final text = userFacingFailure(strings, code: 'SYSTEM_PROXY_APPLY_FAILED');
      expect(
        text,
        '${strings.get('diag_fail_SYSTEM_PROXY_APPLY_FAILED')}\n'
        '${strings.get('diag_fix_restore_platform_state')}',
        reason: id,
      );
      expect(text, isNot(strings.get('operation_failed')), reason: id);
      expect(text, isNot(contains('SYSTEM_PROXY_APPLY_FAILED')));
    }
  });

}

AppStrings _catalogStrings(String id) {
  final parts = id.split('_');
  return AppStrings(
    LocalePreference.system,
    systemLocale: Locale(parts.first, parts.length > 1 ? parts[1] : null),
  );
}
