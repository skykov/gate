"""Android backup contract: sealed archive, staged restore, Dart client surface."""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
ANDROID = ROOT / "apps" / "gate_gui" / "android" / "app" / "src" / "main" / "kotlin" / "xyz" / "gate" / "vpn"
BACKUP_KT = ANDROID / "AndroidBackup.kt"
ACTIVITY_KT = ANDROID / "MainActivity.kt"
ENGINE_DART = ROOT / "apps" / "gate_gui" / "lib" / "services" / "engine_client.dart"
BACKUP_DART = ROOT / "apps" / "gate_gui" / "lib" / "screens" / "backup_screen.dart"
BACKUP_TEST = ANDROID.parents[4] / "test" / "kotlin" / "xyz" / "gate" / "vpn" / "AndroidBackupTest.kt"
WORKFLOW = ROOT / ".github" / "workflows" / "gate-build.yml"


class AndroidBackupContract(unittest.TestCase):
    def test_archive_is_versioned_and_only_known_preferences_travel(self):
        text = BACKUP_KT.read_text(encoding="utf-8")
        for anchor in (
            '"gate-backup"',
            "const val VERSION = 1",
            '"profiles-v2.json"',
            '"gate_config"',
            '"policy-v2"',
            'PREFERENCE_NAMES = setOf("FlutterSharedPreferences", "gate_identity_v1")',
            "MAX_BYTES",
        ):
            self.assertIn(anchor, text)

    def test_restore_is_staged_then_applied_before_engine_start(self):
        backup = BACKUP_KT.read_text(encoding="utf-8")
        for anchor in ("stageRestore(", "applyPendingRestoreOnce(", "restoreNow(", "snapshot.clear()"):
            self.assertIn(anchor, backup)
        activity = ACTIVITY_KT.read_text(encoding="utf-8")
        for method in ('"exportBackup"', '"importBackup"', '"restoreBackup"', '"takeBackupRestoreResult"'):
            self.assertIn(method, activity)
        self.assertIn("AndroidBackup.applyPendingRestoreOnce(applicationContext)", activity)
        create_start = activity.index("override fun onCreate(")
        create_body = activity[create_start:activity.index("override fun onSaveInstanceState(")]
        self.assertLess(
            create_body.index("applyPendingRestoreOnce"),
            create_body.index("ensureEngineComponents()"),
        )
        self.assertIn("scheduleRestartAfterRestore", activity)

    def test_dart_client_and_screen_share_the_channel_names(self):
        client = ENGINE_DART.read_text(encoding="utf-8")
        for anchor in (
            "abstract interface class BackupClient",
            "Future<String?> exportBackup();",
            "Future<BackupPreview?> importBackup();",
            "Future<BackupPreview> restoreBackup();",
            "Future<String?> takeBackupRestoreResult();",
        ):
            self.assertIn(anchor, client)
        screen = BACKUP_DART.read_text(encoding="utf-8")
        for key in ("backup_confirm_body", "backup_restore", "backup_export_done"):
            self.assertIn(f"'{key}'", screen)

    def test_android_unit_tests_run_in_the_release_build(self):
        self.assertTrue(BACKUP_TEST.is_file())
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn('--tests "xyz.gate.vpn.AndroidBackupTest"', workflow)
        self.assertIn('--tests "xyz.gate.vpn.AndroidUpdateCheckTest"', workflow)


if __name__ == "__main__":
    unittest.main()
