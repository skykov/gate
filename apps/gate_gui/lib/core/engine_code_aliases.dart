/// Resolves the spellings the engine uses for one failure onto one code.
///
/// `crates/gate-engine/src/lib.rs` spells a handful of failures out by hand and
/// falls back to `format!("{code:?}")` for the rest, so `PlatformSetupFailed`
/// reaches the UI as `PLATFORMSETUPFAILED` while `MISSING_CREDENTIAL` and
/// `WINDOWS_RECOVERY_TIMEOUT` keep their contract spelling. Both spellings name
/// one condition, and only some of them have a catalogue title, so every lookup
/// goes through here first.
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
};
