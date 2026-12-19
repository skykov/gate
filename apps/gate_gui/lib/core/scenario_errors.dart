/// Names a scene failure with the scene catalogue key that explains it.
///
/// The scene screens, the profiles banner and the connection banner all report
/// the same engine codes, so they share this one mapping instead of each
/// carrying its own switch.
String scenarioErrorKey(String? code) => switch (code) {
  'SCENARIO_ACCOUNT_UNAVAILABLE' ||
  'SCENARIO_DEPENDENCY_UNAVAILABLE' => 'scenario_reference_missing',
  'SCENARIO_VPN_PERMISSION_REQUIRED' => 'scenario_vpn_permission',
  'SCENARIO_RULES_UNAVAILABLE' => 'scenario_rules_missing',
  'SCENARIO_UNCONFIRMED' ||
  'SCENARIO_COMMIT_UNCONFIRMED' ||
  'SCENARIO_RESULT_UNKNOWN' => 'scenario_unknown',
  // Connecting while the previous scene switch is still being confirmed.
  'SCENARIO_ACTIVATION_UNCONFIRMED' => 'scenario_confirm_before_connect',
  'SCENARIO_PLATFORM_UNSUPPORTED' => 'scenario_platform_unsupported',
  'SCENARIO_NOT_APPLIED' => 'scenario_not_applied',
  'SCENARIO_INVALID_SETTINGS' => 'scenario_settings_invalid',
  'SCENARIO_PROTECTION_UNAVAILABLE' => 'protection_handoff_unavailable',
  'SCENARIO_LIMIT' => 'scenario_limit',
  'SCENARIOS_UNSUPPORTED' => 'scenario_unsupported',
  'SCENARIO_INVALID_NAME' => 'scenario_validation_name',
  // A refusal or an unfinished write is not the same as an unconfirmed
  // result, so each keeps its own sentence.
  'SCENARIO_BUSY' => 'scenario_busy',
  'SCENARIO_STALE_REVISION' => 'scenario_stale_revision',
  'SCENARIO_PREVIEW_STALE' => 'scenario_preview_stale',
  'SCENARIO_NOT_FOUND' => 'scenario_not_found',
  'SCENARIO_STORAGE_UNAVAILABLE' ||
  'SCENARIO_SAVE_FAILED' => 'scenario_storage_failed',
  'SCENARIO_OPERATION_REUSED' => 'scenario_operation_reused',
  'SCENARIO_RESTORE_UNAVAILABLE' => 'scenario_restore_unavailable',
  'SCENARIO_QUERY_FAILED' => 'scenario_query_failed',
  _ => 'scenario_save_failed',
};
