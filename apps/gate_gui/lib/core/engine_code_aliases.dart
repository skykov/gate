/// Resolves the spellings the engine uses for one failure onto one code.
///
/// `crates/gate-engine/src/lib.rs` spells a handful of failures out by hand and
/// derives the rest from the Rust variant name, so one condition can arrive as
/// `PIN_MISMATCH` while its catalogue entry is `ENDPOINT_PIN_MISMATCH`, and
/// builds older than the derivation sent `PINMISMATCH` without underscores at
/// all. Both spellings name one condition, and only some of them have a
/// catalogue title, so every lookup goes through here first.
String? engineCodeAlias(String? code) {
  if (code == null) return null;
  return _engineCodeAliases[code] ?? code;
}

const Map<String, String> _engineCodeAliases = {
  'IPCUNAVAILABLE': 'ENGINE_IPC_UNAVAILABLE',
  'DNSUNAVAILABLE': 'PHYSICAL_DNS_UNAVAILABLE',
  'TRANSPORTUNAVAILABLE': 'ALL_TRANSPORTS_FAILED',
  'INVALIDCONFIGURATION': 'CONFIGURATION_INVALID',
  'PINMISMATCH': 'ENDPOINT_PIN_MISMATCH',
  'PINREFRESHFAILED': 'ENDPOINT_PIN_REFRESH_FAILED',
  'MISSINGCREDENTIAL': 'MISSING_CREDENTIAL',
  'AUTHENTICATIONFAILED': 'AUTHENTICATION_FAILED',
  // The engine writes these with underscores, but its catalogue names differ.
  'IPC_UNAVAILABLE': 'ENGINE_IPC_UNAVAILABLE',
  'DNS_UNAVAILABLE': 'PHYSICAL_DNS_UNAVAILABLE',
  'TRANSPORT_UNAVAILABLE': 'ALL_TRANSPORTS_FAILED',
  'INVALID_CONFIGURATION': 'CONFIGURATION_INVALID',
  'PIN_MISMATCH': 'ENDPOINT_PIN_MISMATCH',
  'PIN_REFRESH_FAILED': 'ENDPOINT_PIN_REFRESH_FAILED',
  // The engine spells `PlatformSetupFailed` this way through the Debug
  // fallback, and that spelling is the one users actually hit: the adapter is
  // never created, so every retry fails the same way.
  'PLATFORMSETUPFAILED': 'PLATFORM_SETUP_FAILED',
  'PLATFORMPERMISSIONDENIED': 'PLATFORM_PERMISSION_DENIED',
  'ENDPOINTUNREACHABLE': 'ENDPOINT_UNREACHABLE',
  // The Android shell names storage conditions after the screen that hit them.
  // They are the same failure the desktop engine reports, so they share one
  // title and remediation instead of falling back to "operation failed".
  'RECENTS_SETTINGS_FAILED': 'LOCAL_PREFERENCES_FAILED',
  'PLATFORM_LOCALE_SAVE_FAILED': 'LOCAL_PREFERENCES_FAILED',
  // An IPC pipe that closed or went quiet is the engine being unreachable:
  // the catalogue already names both conditions.
  'ENGINE_IPC_CLOSED': 'ENGINE_IPC_UNAVAILABLE',
  'ENGINE_IPC_TIMEOUT': 'ENGINE_REQUEST_TIMEOUT',
  // The Android diagnostics coordinator sends the plural spelling while the
  // catalogue entry is singular. Both name one expired diagnostic session.
  'DIAGNOSTICS_SESSION_MISMATCH': 'DIAGNOSTIC_SESSION_MISMATCH',
  // The Android shell reports a UI that closed mid-export with the plural
  // spelling while the catalogue entry is singular.
  'DIAGNOSTICS_CANCELLED': 'DIAGNOSTIC_CANCELLED',
};

/// Names the catalogue entry for a configuration the engine refused to boot
/// with.
///
/// A refused configuration exits during startup, so the only evidence reaching
/// the UI is the engine's stderr inside an `ENGINE_START_FAILED` message. That
/// text names a `ConfigError` variant, which tells the user exactly which two
/// settings contradict each other; without this the banner claims the antivirus
/// quarantined the engine and retries forever.
String? engineConfigRefusalKey(String? details) {
  if (details == null || !details.contains('Config(')) return null;
  if (details.contains('SystemProxyRequiresHttpMode') ||
      details.contains('SystemProxyRequiresLoopback')) {
    return 'engine_config_system_proxy_needs_http';
  }
  return 'engine_config_rejected';
}
