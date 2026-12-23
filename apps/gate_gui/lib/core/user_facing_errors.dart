import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../services/engine_client.dart';
import '../services/update_downloader.dart';
import 'app_strings.dart';
import 'engine_code_aliases.dart';
import 'proton_strings.dart';
import 'scenario_errors.dart';

/// Translate structured failure codes, never backend messages or exception text.
/// Raw diagnostics may contain paths, addresses or credentials. The existing
/// diagnostic view and sanitized export provide structured technical evidence.
String userFacingError(AppStrings strings, Object error) {
  if (error is TimeoutException) return strings.get('operation_timeout');
  return switch (error) {
    // The download message names a file, a host or a status code, so it never
    // reaches the user. Its token picks the named failure the update card can
    // act on; the log keeps the token itself.
    UpdateDownloadException() => userFacingFailure(
      strings,
      code: updateDownloadFailureCode(error.code),
    ),
    EngineException() => userFacingFailure(
      strings,
      code: error.code,
      details: error.message,
    ),
    PlatformException() => userFacingFailure(
      strings,
      code: error.code,
      details: error.message,
    ),
    _ => strings.get('operation_failed'),
  };
}

/// Maps an update downloader token onto a failure code the catalogue names.
/// The downloader keeps its specific token (`http_403`, `transport_...`) for
/// the log; the banner only names what the user can act on.
String updateDownloadFailureCode(String code) => switch (code) {
  'size_mismatch' ||
  'size_exceeded' ||
  'size_truncated' => 'UPDATE_DOWNLOAD_SIZE_MISMATCH',
  _ => 'UPDATE_DOWNLOAD_FAILED',
};

String userFacingFailure(
  AppStrings strings, {
  String? code,
  String? details,
  String? protonContext,
}) {
  final proton = protonConnectionFailure(strings, code);
  if (proton != null) {
    final context = protonContext;
    if (context != null &&
        RegExp(
          r'^proton api [0-9]{1,10} http [1-5][0-9]{2}$',
        ).hasMatch(context)) {
      final parts = context.split(' ');
      return '$proton\nProton API ${parts[2]} · HTTP ${parts[4]}';
    }
    if (context != null &&
        RegExp(r'^proton agent [0-9]{1,10}$').hasMatch(context)) {
      return '$proton\nProton agent ${context.split(' ').last}';
    }
    return proton;
  }
  final recovery = strings.windowsRecoveryError(code, details: details);
  if (recovery != null) return recovery;
  // A configuration the engine refused to boot with is not a crash and not a
  // quarantined binary: name the contradiction instead of blaming antivirus.
  final refusal = engineConfigRefusalKey(details);
  if (refusal != null) return strings.get(refusal);
  // The engine names several failures with the Debug spelling of its error
  // enum (`PLATFORMSETUPFAILED`, `DNSUNAVAILABLE`). No catalogue carries those
  // keys, so resolve them onto the codes the catalogues do name before lookup.
  final resolved = engineCodeAlias(code);
  // An empty code means the platform handed us nothing to work with, and the
  // banner has no failure to name.
  if (resolved != null && resolved.isEmpty) {
    return strings.get('operation_failed');
  }
  // Scene refusals reach the banner from connecting and applying, not only
  // from the scene screens; use the words the scene catalogue gives them.
  if (resolved != null &&
      (resolved.startsWith('SCENARIO_') ||
          resolved == 'SCENARIOS_UNSUPPORTED')) {
    return strings.get(scenarioErrorKey(resolved));
  }
  final key = switch (resolved) {
    'DISCONNECT_CLEANUP_FAILED' ||
    'DISCONNECT_CLEANUP_UNCONFIRMED' => 'disconnect_cleanup_failed',
    'MACOS_PROXY_AGENT_REQUIRED' => 'macos_proxy_agent_required',
    'MACOS_KEYCHAIN_ACCESS_REQUIRED' => 'macos_keychain_permission',
    'MACOS_INSTALL_REQUIRED' => 'macos_install_required',
    'MACOS_AGENT_RECOVERY_UNCONFIRMED' => 'macos_agent_quit_failed',
    'MACOS_LOGIN_APPROVAL_REQUIRED' => 'macos_login_approval',
    'MACOS_LOGIN_ITEM_FAILED' => 'macos_login_failed',
    'MACOS_WARP_CONNECTION_REQUIRED' => 'macos_warp_connection_required',
    'SYSTEM_PROXY_PERMISSION_CANCELLED' || 'SYSTEM_PROXY_PERMISSION_REQUIRED'
        when defaultTargetPlatform == TargetPlatform.macOS =>
      'macos_proxy_permission',
    'SYSTEM_PROXY_RECOVERY_PENDING'
        when defaultTargetPlatform == TargetPlatform.macOS =>
      'macos_proxy_recovery',
    'SYSTEM_PROXY_CONFLICT' ||
    'SYSTEM_PROXY_NO_NETWORK_SERVICE' ||
    'SYSTEM_PROXY_UNAVAILABLE'
        when defaultTargetPlatform == TargetPlatform.macOS =>
      'macos_proxy_failed',
    'SYSTEM_PROXY_UNSUPPORTED_DESKTOP' => 'linux_proxy_unavailable',
    'SYSTEM_PROXY_CONFLICT' ||
    'SYSTEM_PROXY_UNAVAILABLE' ||
    'SYSTEM_PROXY_INVALID_LISTENER'
        when defaultTargetPlatform == TargetPlatform.linux =>
      'linux_proxy_failed',
    'SECURE_STORAGE_FAILED'
        when defaultTargetPlatform == TargetPlatform.linux =>
      'linux_keyring_unavailable',
    'TRAY_UNAVAILABLE' => 'linux_tray_unavailable',
    'LINUX_PLATFORM_FAILED' => 'linux_platform_failed',
    'LINUX_SERVICE_DEPENDENCIES_MISSING' => 'linux_service_dependencies',
    'LINUX_USER_SESSION_REQUIRED' => 'linux_user_session_required',
    'ENGINE_UNAVAILABLE' ||
    'ENGINE_IPC_INVALID_RESPONSE' ||
    'AGENT_UNREACHABLE' ||
    'VPN_SERVICE_UNAVAILABLE' => 'engine_unavailable',
    'DIAGNOSTIC_TIMEOUT' => 'operation_timeout',
    'UPDATE_CHECK_FAILED' => 'update_check_failed',
    'UPDATE_CHECK_NETWORK' => 'update_check_network',
    'UPDATE_CHECK_RATE_LIMITED' => 'update_check_rate_limited',
    'UPDATE_CHECK_UNAVAILABLE' => 'update_check_unavailable',
    'UPDATE_CHECK_RESPONSE_TOO_LARGE' => 'update_check_response_too_large',
    'UPDATE_CHECK_INVALID_RESPONSE' => 'update_check_invalid_response',
    'INITIAL_IDENTITY_UNSUPPORTED' => 'onboarding_unavailable',
    'INITIAL_IDENTITY_INTERRUPTED' => 'onboarding_interrupted',
    'INITIAL_IDENTITY_CLEANUP_REQUIRED' => 'onboarding_cleanup_required',
    'VPN_PERMISSION_DENIED' => 'onboarding_vpn_required',
    'VPN_PERMISSION_LAUNCH_FAILED' => 'vpn_permission_request_failed',
    'VPN_PERMISSION_IN_PROGRESS' => 'vpn_permission_request_busy',
    'IDENTITY_SETUP_REQUIRED' ||
    'IDENTITY_INVALID' ||
    'INVALID_STORED_IDENTITY' ||
    'MISSING_CREDENTIAL' ||
    'MISSINGCREDENTIAL' ||
    'AUTHENTICATION_FAILED' ||
    'AUTHENTICATIONFAILED' => 'diag_fix_refresh_or_replace_identity',
    'CONFIGURATION_INVALID' => 'diag_fix_review_configuration',
    'IMPORT_CONFIG_INVALID' => 'cfg_err_invalid',
    'IMPORT_CONFIG_TOO_LARGE' => 'cfg_err_too_large',
    'IMPORT_ZERO_TRUST_TEAM_REQUIRED' => 'cfg_err_team_required',
    'IMPORT_ZERO_TRUST_ENDPOINT_REQUIRED' => 'cfg_err_zero_trust_endpoint',
    'IMPORT_CREDENTIALS_REJECTED' => 'cfg_err_rejected',
    'IMPORT_IDENTITY_EXISTS' => 'cfg_err_exists',
    'IMPORT_UNAVAILABLE' => 'cfg_err_unavailable',
    'IMPORT_FILE_UNAVAILABLE' || 'IMPORT_FILE_BUSY' => 'cfg_err_picker',
    'IMPORT_FILE_READ_FAILED' => 'cfg_err_read_failed',
    'IMPORT_FILE_REQUIRED' => 'cfg_err_file_required',
    'ZERO_TRUST_TEAM_INVALID' => 'zero_trust_team_invalid',
    // The engine names the answer account registration got: a wrong license,
    // a login that expired, or terms that changed. Without these keys the
    // onboarding banner said only "Operation failed".
    'ZERO_TRUST_CALLBACK_INVALID' => 'zero_trust_callback_invalid',
    'ZERO_TRUST_LOGIN_REQUIRED' => 'zero_trust_reauthenticate',
    'ZERO_TRUST_LOGIN_EXPIRED' => 'zero_trust_login_expired',
    'ZERO_TRUST_LOGIN_DENIED' => 'zero_trust_login_denied',
    'ZERO_TRUST_CONTRACT_CHANGED' => 'zero_trust_contract_changed',
    'ZERO_TRUST_REGISTRATION_FAILED' ||
    'REGISTRATION_FAILED' => 'onboarding_failed',
    'ZERO_TRUST_LOCAL_COMMIT_FAILED' ||
    'INITIAL_IDENTITY_COMMIT_FAILED' ||
    'INITIAL_IDENTITY_REPAIR_REQUIRED' => 'identity_setup_failed',
    'INITIAL_IDENTITY_SUPERSEDED' => 'onboarding_interrupted',
    'INVALID_LICENSE_KEY' => 'license_invalid',
    'IDENTITY_PROVIDER_CHANGE_UNSUPPORTED' =>
      'identity_provider_change_unsupported',
    // The same refusal from a config.json import, named by the controller.
    'IMPORT_PROVIDER_MISMATCH' => 'cfg_err_provider_mismatch',
    'L4_UNSUPPORTED' => 'l4_unsupported',
    'AUTOMATIC_ENDPOINTS_UNSUPPORTED' => 'endpoint_unsupported',
    'ENDPOINT_PRESETS_UNSUPPORTED' => 'endpoint_preset_unsupported',
    'ENDPOINT_PRESET_REQUIRES_IPV6' => 'endpoint_preset_policy',
    'ENDPOINT_PRESET_REQUIRES_CUSTOM' => 'endpoint_custom',
    'NETWORK_SETTINGS_UNSUPPORTED' ||
    'ACCOUNT_PROTECTION_UNAVAILABLE' ||
    'ACCOUNT_HANDOFF_UNCONFIRMED' ||
    'SCENARIO_PROTECTION_UNAVAILABLE' => 'protection_handoff_unavailable',
    'PROXY_AUTH_UNSUPPORTED' => 'settings_unsupported',
    'PROXY_AUTH_APPLY_FAILED' => 'settings_failed',
    'PROXY_AUTH_SAVE_FAILED' => 'settings_save_failed',
    _ => null,
  };
  if (key != null) return strings.get(key);
  if (resolved == 'VPN_GATE_UNSUPPORTED') return strings.vpnGateUnsupported;
  // Only translate known diagnostic codes. Never turn an unknown code into
  // English prose or append it to the user's message.
  if (resolved != null) {
    final titleKey = 'diag_fail_$resolved';
    final title = strings.get(titleKey);
    if (title != titleKey) {
      // A data folder Gate cannot write to needs its own advice: retrying or
      // exporting a bundle cannot clear an antivirus rule.
      final remediation = switch (resolved) {
        'H3_DATAGRAM_UNAVAILABLE' => 'diag_fix_try_http2',
        'APP_DATA_UNAVAILABLE' ||
        'PERSISTENCE_FAILED' => 'diag_fix_check_app_data',
        'ENGINE_BINARY_MISSING' ||
        'ENGINE_START_FAILED' ||
        'ENGINE_START_TIMEOUT' ||
        'ENGINE_IPC_UNAVAILABLE' => 'diag_fix_check_engine_files',
        // The service is running but stopped answering: a second attempt is the
        // only thing the user can act on, and it clears most of these.
        'ENGINE_REQUEST_TIMEOUT' || 'ENGINE_CLOSED' => 'diag_fix_retry',
        // The user cancelled: advising anything would be noise.
        'ENGINE_REQUEST_CANCELLED' => 'diag_fix_none',
        // Retrying from Gate cannot repair a truncated package or an install
        // shape that has no writable update directory.
        'UPDATE_STORAGE_UNAVAILABLE' => 'diag_fix_check_app_data',
        'UPDATE_PACKAGE_INVALID' => 'diag_fix_download_update_again',
        'UPDATE_HELPER_UNAVAILABLE' => 'diag_fix_check_engine_files',
        'UPDATE_PLATFORM_UNSUPPORTED' ||
        'UPDATE_INSTALL_LAUNCH_FAILED' => 'diag_fix_install_manually',
        // Android's installer names its own refusals. Only the permission
        // needs a trip to the settings screen; a second prompt can be retried
        // and a cancellation needs no advice at all.
        'UPDATE_INSTALL_PERMISSION_UNAVAILABLE' ||
        'UPDATE_INSTALL_PERMISSION_DENIED' =>
          'diag_fix_allow_install_permission',
        'UPDATE_INSTALL_SESSION_FAILED' ||
        'UPDATE_INSTALL_IN_PROGRESS' => 'diag_fix_retry',
        'UPDATE_INSTALL_CANCELLED' => 'diag_fix_none',
        // The system installer never took the package: the cached file is gone,
        // so the next attempt starts with a fresh download.
        'UPDATE_INSTALL_CONFIRM_UNAVAILABLE' =>
          'diag_fix_download_update_again',
        // The tunnel stayed up, so the verified package is still on disk and a
        // second attempt is the whole remedy.
        'UPDATE_DISCONNECT_FAILED' => 'diag_fix_retry',
        // The bytes that arrived were not the published package, so only a
        // fresh download from the release page can verify.
        'UPDATE_DOWNLOAD_SIZE_MISMATCH' => 'diag_fix_download_update_again',
        // A blocked, slow or briefly unavailable server clears on its own; the
        // Download button retries right here.
        'UPDATE_DOWNLOAD_FAILED' => 'diag_fix_retry',
        // A chain profile Gate cannot read is almost always the wrong file;
        // only a file another program still holds open is worth a retry.
        'CHAIN_FILE_BUSY' => 'diag_fix_retry',
        'CHAIN_FILE_UNAVAILABLE' ||
        'CHAIN_FILE_TOO_LARGE' ||
        'CHAIN_FILE_COUNT_LIMIT' ||
        'CHAIN_FILE_ENCODING_INVALID' => 'diag_fix_choose_chain_file',
        // The engine already carries this advice for every transport failure
        // (`failure.rs` `default_remediation` feeds `remediation_key`), so the
        // banner and the diagnostics page must not answer the same code with
        // two different suggestions.
        'H3_CONNECTION_CLOSED' ||
        'H3_HANDSHAKE_TIMEOUT' ||
        'H3_PROTOCOL_ERROR' ||
        'H3_UDP_UNREACHABLE' ||
        'PMTU_REVALIDATION_EXHAUSTED' => 'diag_fix_try_http2',
        'PHYSICAL_DNS_UNAVAILABLE' ||
        'PHYSICAL_IPV4_UNAVAILABLE' ||
        'PHYSICAL_IPV6_UNAVAILABLE' ||
        'PHYSICAL_NETWORK_CHANGED' ||
        'SOCKET_AFFINITY_INVALID' => 'diag_fix_check_physical_network',
        'DNS_APPLY_FAILED' ||
        'DNS_RESTORE_INCOMPLETE' ||
        'KILL_SWITCH_APPLY_FAILED' ||
        'KILL_SWITCH_STATE_MISMATCH' ||
        'ROUTE_APPLY_FAILED' ||
        'ROUTE_RESTORE_INCOMPLETE' ||
        'SOCKET_PROTECTION_FAILED' ||
        'SYSTEM_PROXY_APPLY_FAILED' ||
        'SYSTEM_PROXY_STALE' ||
        'SYSTEM_PROXY_STATE_MISMATCH' => 'diag_fix_restore_platform_state',
        'ENDPOINT_PIN_REFRESH_FAILED' ||
        'ENDPOINT_PIN_RETRY_FAILED' ||
        'INTERNAL' => 'diag_fix_export_diagnostics',
        'ENDPOINT_PIN_MISMATCH' => 'diag_fix_refresh_or_replace_identity',
        'ADDRESS_ASSIGNMENT_INVALID' => 'diag_fix_review_configuration',
        // The adapter itself never came up, so nothing on the network side is
        // worth checking again until Gate can create it.
        'PLATFORM_SETUP_FAILED' ||
        'PLATFORM_PERMISSION_DENIED' ||
        'PLATFORM_VPN_FAILED' => 'diag_fix_restore_platform_state',
        'ENDPOINT_UNREACHABLE' => 'diag_fix_check_physical_network',
        'DIAGNOSTIC_DEPENDENCY_FAILED' => 'diag_fix_resolve_dependency',
        'DIAGNOSTIC_CANCELLED' => 'diag_fix_none',
        // The bundle is written by the engine into the folder chosen in the
        // save dialog: only another folder or its write permission helps.
        'DIAGNOSTICS_EXPORT_FAILED' ||
        'DIAGNOSTICS_DESTINATION_FAILED' => 'diag_fix_export_bundle',
        // The document picker is already open for another export: only the
        // user can finish or dismiss that one before retrying.
        'DIAGNOSTICS_IN_PROGRESS' => 'diag_fix_retry',
        // Cancelling a run that just ended is not an error to act on; the
        // screen re-reads the current session by itself.
        'DIAGNOSTICS_NOT_STARTED' ||
        'DIAGNOSTIC_SESSION_MISMATCH' => 'diag_fix_none',
        // The secret leaves Gate either through the clipboard (license key)
        // or a file the user picked (config.json): only a free clipboard or
        // a folder Gate can write to clears it.
        'SENSITIVE_OUTPUT_FAILED' => 'diag_fix_copy_or_save_secret',
        // A backup that is unreadable, not a Gate backup, or no longer staged
        // needs another file picked; the remaining failures are worth a retry.
        'BACKUP_INVALID' ||
        'BACKUP_NOT_STAGED' => 'diag_fix_choose_backup_file',
        'BACKUP_FAILED' ||
        'BACKUP_BUSY' ||
        'BACKUP_UNAVAILABLE' => 'diag_fix_retry',
        // An encrypted backup needs the password it was exported with; a
        // password Gate rejects for its length needs a longer one or none.
        'BACKUP_PASSWORD_REQUIRED' ||
        'BACKUP_PASSWORD_WRONG' => 'diag_fix_enter_backup_password',
        'BACKUP_PASSWORD_WEAK' => 'diag_fix_choose_backup_password',
        // Data on this device that Gate could not write: clearing is worth
        // another attempt, a setting or account list needs the storage free.
        'CLEAR_ALL_FAILED' ||
        'PER_APP_CATALOG_FAILED' => 'diag_fix_retry',
        'LOCAL_PREFERENCES_FAILED' ||
        'PROFILE_STORE_FAILED' ||
        'PER_APP_STORE_FAILED' => 'diag_fix_check_app_data',
        'CHAIN_FILE_READ_FAILED' => 'diag_fix_choose_chain_file',
        // The Android shell rejected one control request because another was
        // still running, or its UI closed before the request finished: none of
        // these need anything beyond trying again.
        'DISCONNECT_IN_PROGRESS' ||
        'RECONFIGURE_IN_PROGRESS' ||
        'CLEAR_ALL_IN_PROGRESS' ||
        'CLEAR_ALL_CANCELLED' ||
        'SENSITIVE_OUTPUT_IN_PROGRESS' ||
        'SENSITIVE_OUTPUT_CANCELLED' => 'diag_fix_retry',
        // The Android shell only asks for confirmation when a request skipped
        // the Gate prompt, and Cloudflare registration needs its terms accepted
        // or an identity set up on this device before anything can continue.
        'CONFIRMATION_REQUIRED' => 'diag_fix_confirm_action',
        'TERMS_NOT_ACCEPTED' => 'diag_fix_accept_terms',
        'PROTON_RESULT_UNCONFIRMED' => 'diag_fix_retry',
        'WARP_IDENTITY_REQUIRED' => 'diag_fix_refresh_or_replace_identity',
        _ => 'diag_fix_default',
      };
      return '$title\n${strings.get(remediation)}';
    }
  }
  return strings.get('operation_failed');
}
