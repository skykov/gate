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
        for anchor in (
            "stageRestore(",
            "applyPendingRestoreOnce(",
            "restoreNow(",
            "snapshot.clear()",
            'STAGED_FILE = "backup-restore-staged.json"',
            "discardStagedRestore(",
            "promoteStagedRestore(",
        ):
            self.assertIn(anchor, backup)
        activity = ACTIVITY_KT.read_text(encoding="utf-8")
        for method in (
            '"exportBackup"',
            '"importBackup"',
            '"restoreBackup"',
            '"discardBackup"',
            '"takeBackupRestoreResult"',
        ):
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
            "Future<String?> exportBackup({String? password});",
            "Future<BackupPreview?> importBackup({String? password});",
            "Future<BackupPreview> restoreBackup();",
            "Future<void> discardBackup();",
            "Future<String?> takeBackupRestoreResult();",
        ):
            self.assertIn(anchor, client)
        screen = BACKUP_DART.read_text(encoding="utf-8")
        for key in (
            "backup_confirm_body",
            "backup_restore",
            "backup_export_done",
            "backup_export_password_title",
            "backup_unlock_title",
            "backup-unlock-password",
        ):
            self.assertIn(key, screen)

    def test_a_password_sealed_backup_never_writes_the_plain_archive(self):
        cipher = (ANDROID / "BackupCipher.kt").read_text(encoding="utf-8")
        for anchor in (
            'FORMAT = "gate-backup-encrypted"',
            'KDF = "pbkdf2-hmac-sha256"',
            'CIPHER = "aes-256-gcm"',
            "PBKDF2WithHmacSHA256",
            "AES/GCM/NoPadding",
            "updateAAD(",
            "AEADBadTagException",
            "MIN_PASSWORD_LENGTH = 8",
            "MAX_ENVELOPE_BYTES",
        ):
            self.assertIn(anchor, cipher)
        backup = BACKUP_KT.read_text(encoding="utf-8")
        for anchor in (
            "BackupCipher.encrypt(plain, password)",
            "BackupCipher.isEncrypted(bytes)",
            "BackupPasswordRequiredException",
            "plain.fill(0)",
        ):
            self.assertIn(anchor, backup)
        activity = ACTIVITY_KT.read_text(encoding="utf-8")
        for anchor in (
            "BACKUP_PASSWORD_REQUIRED",
            "BACKUP_PASSWORD_WRONG",
            "BACKUP_PASSWORD_WEAK",
            "pickBackupOrUnlock(",
            "BackupCipher.MAX_ENVELOPE_BYTES",
            "pendingEncryptedBackup",
        ):
            self.assertIn(anchor, activity)
        controller = (ROOT / "apps" / "gate_gui" / "lib" / "state" / "app_controller.dart").read_text(
            encoding="utf-8"
        )
        for anchor in (
            "Future<String?> exportAppBackup({String? password})",
            "Future<BackupPreview?> pickAppBackup({String? password})",
        ):
            self.assertIn(anchor, controller)
        errors = (ROOT / "apps" / "gate_gui" / "lib" / "core" / "user_facing_errors.dart").read_text(
            encoding="utf-8"
        )
        for anchor in (
            "'BACKUP_PASSWORD_REQUIRED'",
            "'BACKUP_PASSWORD_WRONG'",
            "'diag_fix_enter_backup_password'",
            "'BACKUP_PASSWORD_WEAK' => 'diag_fix_choose_backup_password'",
        ):
            self.assertIn(anchor, errors)
        locale = (ROOT / "apps" / "gate_gui" / "lib" / "core" / "l10n" / "en.dart").read_text(
            encoding="utf-8"
        )
        for key in (
            "backup_export_password_title",
            "backup_unlock_title",
            "backup_password_wrong",
            "diag_fail_BACKUP_PASSWORD_REQUIRED",
            "diag_fail_BACKUP_PASSWORD_WRONG",
            "diag_fail_BACKUP_PASSWORD_WEAK",
        ):
            self.assertIn(f"'{key}'", locale)
        tests = BACKUP_TEST.read_text(encoding="utf-8")
        for name in (
            "encryptedArchiveOpensOnlyWithItsPassword",
            "encryptedArchiveRejectsTheWrongPassword",
            "encryptedArchiveNeedsAPassword",
            "encryptedArchiveAuthenticatesItsKeySettings",
        ):
            self.assertIn(name, tests)

    def test_android_unit_tests_run_in_the_release_build(self):
        self.assertTrue(BACKUP_TEST.is_file())
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn('--tests "xyz.gate.vpn.AndroidBackupTest"', workflow)
        self.assertIn('--tests "xyz.gate.vpn.AndroidUpdateCheckTest"', workflow)

    def test_a_cancelled_restore_is_dropped_and_geo_cache_stays_on_the_device(self):
        backup = BACKUP_KT.read_text(encoding="utf-8")
        for anchor in (
            'CACHE_TOP_DIRECTORIES = setOf("geo")',
            "skipTopDirectories",
            "keepTopDirectories",
        ):
            self.assertIn(anchor, backup)
        # Startup must drop a staged file that was never confirmed, before it
        # considers applying a pending (confirmed) one.
        start = backup.index("fun applyPendingRestoreOnce(")
        body = backup[start:backup.index("fun restoreNow(", start)]
        self.assertLess(
            body.index("discardStagedRestore(context)"),
            body.index("applyPendingRestore(context)"),
        )
        # Only an explicit restore promotes staged bytes to pending.
        restore = backup.index("fun restoreNow(")
        restore_body = backup[restore:backup.index("private fun promoteStagedRestore(", restore)]
        self.assertIn("promoteStagedRestore(context.applicationContext)", restore_body)
        activity = ACTIVITY_KT.read_text(encoding="utf-8")
        self.assertIn("hasStagedRestore(applicationContext)", activity)
        self.assertIn(
            "AndroidBackup.discardStagedRestore(applicationContext)",
            activity,
        )
        screen = BACKUP_DART.read_text(encoding="utf-8")
        self.assertIn("controller.discardAppBackup()", screen)

    def test_startup_reports_the_last_restore_outcome(self):
        controller = (ROOT / "apps" / "gate_gui" / "lib" / "state" / "app_controller.dart").read_text(
            encoding="utf-8"
        )
        # The restore finishes across a cold start, so startup itself has to
        # read the stored outcome; otherwise Home never says what happened.
        start = controller.index("Future<void> _initializeOnce()")
        body = controller[start:controller.index("Future<void> _finishBootstrap()", start)]
        self.assertLess(
            body.index("_consumeBackupRestoreResult()"),
            body.index("initialized = true;"),
        )
        consume = controller[
            controller.index("Future<void> _consumeBackupRestoreResult()") :
        ]
        for anchor in ("takeBackupRestoreResult()", "'backup_restored'", "'backup_restore_failed'"):
            self.assertIn(anchor, consume)
        # A failure already shown by the screen must not come back next start.
        restore = controller.index("Future<BackupPreview> restoreAppBackup()")
        restore_body = controller[restore:controller.index("Future<void> discardAppBackup()", restore)]
        self.assertIn("client.takeBackupRestoreResult()", restore_body)
        tests = (ROOT / "apps" / "gate_gui" / "test" / "backup_test.dart").read_text(
            encoding="utf-8"
        )
        self.assertIn("'a finished restore reports success on the next start'", tests)
        self.assertIn("'a failed restore says so on the next start'", tests)


if __name__ == "__main__":
    unittest.main()
