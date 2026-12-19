package xyz.gate.vpn

import java.io.File
import java.nio.file.Files
import org.json.JSONObject
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AndroidBackupTest {
    private fun profiles(vararg ids: String): ByteArray {
        val root = JSONObject()
        val list = org.json.JSONArray()
        for (id in ids) list.put(JSONObject().put("id", id))
        root.put("profiles", list)
        return root.toString().toByteArray(Charsets.UTF_8)
    }

    private fun snapshot(): BackupSnapshot = BackupSnapshot(
        configFiles = mapOf("profiles-v2.json" to profiles("p1")),
        policyFiles = mapOf("ui.json" to "{\"perApp\":true}".toByteArray(Charsets.UTF_8)),
        identities = mapOf(
            "p1" to mapOf(
                SecureIdentityStore.Record.WARP_SECRET to byteArrayOf(1, 2, 3),
                SecureIdentityStore.Record.DEVICE_ID to "device-1".toByteArray(Charsets.UTF_8),
            ),
        ),
        preferences = mapOf(
            "FlutterSharedPreferences" to mapOf(
                "flutter.locale" to "zh_CN",
                "flutter.onboarding" to true,
                "flutter.count" to 7L,
                "flutter.ratio" to 0.5f,
                "flutter.tags" to linkedSetOf("a", "b"),
            ),
        ),
    )

    @Test
    fun archiveRoundTripsFilesIdentitiesAndPreferences() {
        val original = snapshot()
        val bytes = BackupArchiveCodec.encode(original, "1.0.63", "2026-12-18T12:00:00Z")
        val restored = BackupArchiveCodec.decode(bytes)
        assertArrayEquals(original.configFiles.getValue("profiles-v2.json"), restored.configFiles.getValue("profiles-v2.json"))
        assertArrayEquals(original.policyFiles.getValue("ui.json"), restored.policyFiles.getValue("ui.json"))
        assertEquals("p1", restored.identities.keys.single())
        assertArrayEquals(
            byteArrayOf(1, 2, 3),
            restored.identities.getValue("p1").getValue(SecureIdentityStore.Record.WARP_SECRET),
        )
        val prefs = restored.preferences.getValue("FlutterSharedPreferences")
        assertEquals("zh_CN", prefs["flutter.locale"])
        assertEquals(true, prefs["flutter.onboarding"])
        assertEquals(7L, prefs["flutter.count"])
        assertEquals(0.5f, prefs["flutter.ratio"])
        assertEquals(setOf("a", "b"), prefs["flutter.tags"])
        assertEquals(listOf("p1"), BackupArchiveCodec.profileIds(restored.configFiles))
    }

    @Test(expected = BackupInvalidException::class)
    fun archiveRejectsSomethingThatIsNotABackup() {
        BackupArchiveCodec.decode("{\"hello\":1}".toByteArray(Charsets.UTF_8))
    }

    @Test(expected = BackupInvalidException::class)
    fun archiveRejectsAFutureVersion() {
        val root = JSONObject()
        root.put("format", "gate-backup")
        root.put("version", 2)
        BackupArchiveCodec.decode(root.toString().toByteArray(Charsets.UTF_8))
    }

    @Test(expected = BackupInvalidException::class)
    fun archiveRejectsPathsThatLeaveTheConfigFolder() {
        val root = JSONObject()
        root.put("format", "gate-backup")
        root.put("version", 1)
        root.put("config", JSONObject().put("profiles-v2.json", "e30=").put("../escape.json", "e30="))
        BackupArchiveCodec.decode(root.toString().toByteArray(Charsets.UTF_8))
    }

    @Test(expected = BackupInvalidException::class)
    fun archiveRejectsAnInvalidProfileId() {
        val root = JSONObject()
        root.put("format", "gate-backup")
        root.put("version", 1)
        root.put("config", JSONObject().put("profiles-v2.json", "e30="))
        root.put("identities", JSONObject().put("bad id!", JSONObject()))
        BackupArchiveCodec.decode(root.toString().toByteArray(Charsets.UTF_8))
    }

    @Test(expected = BackupInvalidException::class)
    fun archiveRejectsAnUnknownIdentityRecord() {
        val root = JSONObject()
        root.put("format", "gate-backup")
        root.put("version", 1)
        root.put("config", JSONObject().put("profiles-v2.json", "e30="))
        root.put("identities", JSONObject().put("p1", JSONObject().put("not-a-record", "AQID")))
        BackupArchiveCodec.decode(root.toString().toByteArray(Charsets.UTF_8))
    }

    @Test(expected = BackupInvalidException::class)
    fun archiveWithoutProfilesIsRejected() {
        val root = JSONObject()
        root.put("format", "gate-backup")
        root.put("version", 1)
        root.put("config", JSONObject())
        BackupArchiveCodec.decode(root.toString().toByteArray(Charsets.UTF_8))
    }

    @Test
    fun replacingAFolderRemovesStaleFilesAndKeepsNestedPaths() {
        val root = Files.createTempDirectory("gate-backup-test").toFile()
        try {
            File(root, "old.json").writeText("old")
            assertTrue(BackupFiles.validRelativePath("nested/new.json", allowNested = true))
            assertFalse(BackupFiles.validRelativePath("nested/new.json", allowNested = false))
            assertFalse(BackupFiles.validRelativePath("../escape.json", allowNested = true))
            BackupFiles.replaceDirectory(
                root,
                mapOf(
                    "profiles-v2.json" to "new".toByteArray(Charsets.UTF_8),
                    "nested/geo.json" to "geo".toByteArray(Charsets.UTF_8),
                ),
                allowNested = true,
            )
            assertFalse(File(root, "old.json").exists())
            assertEquals("new", File(root, "profiles-v2.json").readText())
            assertEquals("geo", File(root, "nested/geo.json").readText())
            val read = BackupFiles.readDirectory(root, allowNested = true)
            assertEquals(setOf("profiles-v2.json", "nested/geo.json"), read.keys)
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun downloadedGeoDatabasesStayOutOfTheBackupAndSurviveARestore() {
        val root = Files.createTempDirectory("gate-backup-geo").toFile()
        try {
            val geoFile = File(root, "geo/geoip/geoip.dat")
            geoFile.parentFile?.mkdirs()
            val huge = ByteArray(BackupFiles.MAX_FILE_BYTES + 1) { 7 }
            geoFile.writeBytes(huge)
            File(root, "profiles-v2.json").writeBytes(profiles("p1"))

            val read = BackupFiles.readDirectory(
                root,
                allowNested = true,
                skipTopDirectories = BackupFiles.CACHE_TOP_DIRECTORIES,
            )
            assertEquals(setOf("profiles-v2.json"), read.keys)

            BackupFiles.replaceDirectory(
                root,
                mapOf("profiles-v2.json" to profiles("p2")),
                allowNested = true,
                keepTopDirectories = BackupFiles.CACHE_TOP_DIRECTORIES,
            )
            assertTrue(geoFile.isFile)
            assertEquals(huge.size.toLong(), geoFile.length())
            assertEquals("p2", BackupArchiveCodec.profileIds(
                mapOf("profiles-v2.json" to File(root, "profiles-v2.json").readBytes()),
            ).single())
        } finally {
            root.deleteRecursively()
        }
    }

    private fun sealedArchive(password: String): ByteArray {
        val plain = BackupArchiveCodec.encode(snapshot(), "1.0.67", "2026-12-19T01:00:00Z")
        return BackupCipher.encrypt(plain, password.toCharArray())
    }

    @Test
    fun encryptedArchiveOpensOnlyWithItsPassword() {
        val plain = BackupArchiveCodec.encode(snapshot(), "1.0.67", "2026-12-19T01:00:00Z")
        val sealed = BackupCipher.encrypt(plain, "correct horse".toCharArray())
        assertFalse(BackupCipher.isEncrypted(plain))
        assertTrue(BackupCipher.isEncrypted(sealed))
        val envelope = String(sealed, Charsets.UTF_8)
        assertTrue(envelope.contains("\"format\":\"gate-backup-encrypted\""))
        assertFalse(envelope.contains("profiles-v2"))
        assertArrayEquals(plain, BackupCipher.decrypt(sealed, "correct horse".toCharArray()))
    }

    @Test(expected = BackupPasswordException::class)
    fun encryptedArchiveRejectsTheWrongPassword() {
        val sealed = sealedArchive("correct horse")
        BackupCipher.decrypt(sealed, "wrong horse".toCharArray())
    }

    @Test(expected = BackupPasswordRequiredException::class)
    fun encryptedArchiveNeedsAPassword() {
        val sealed = sealedArchive("correct horse")
        BackupCipher.decrypt(sealed, CharArray(0))
    }

    @Test(expected = BackupPasswordException::class)
    fun encryptedArchiveAuthenticatesItsKeySettings() {
        val sealed = sealedArchive("correct horse")
        val root = JSONObject(String(sealed, Charsets.UTF_8))
        root.put("iterations", BackupCipher.ITERATIONS + 1)
        BackupCipher.decrypt(root.toString().toByteArray(Charsets.UTF_8), "correct horse".toCharArray())
    }

    @Test(expected = BackupInvalidException::class)
    fun encryptedArchiveRejectsAnUnknownCipher() {
        val sealed = sealedArchive("correct horse")
        val root = JSONObject(String(sealed, Charsets.UTF_8))
        root.put("cipher", "rot13")
        BackupCipher.decrypt(root.toString().toByteArray(Charsets.UTF_8), "correct horse".toCharArray())
    }

    @Test(expected = BackupInvalidException::class)
    fun encryptedArchiveRefusesAShortPassword() {
        val plain = BackupArchiveCodec.encode(snapshot(), "1.0.67", "2026-12-19T01:00:00Z")
        BackupCipher.encrypt(plain, "short".toCharArray())
    }

    @Test
    fun backupPasswordLengthIsBounded() {
        assertFalse(BackupCipher.validPassword(CharArray(0)))
        assertFalse(BackupCipher.validPassword("1234567".toCharArray()))
        assertTrue(BackupCipher.validPassword("12345678".toCharArray()))
        assertTrue(BackupCipher.validPassword(CharArray(BackupCipher.MAX_PASSWORD_LENGTH) { 'a' }))
        assertFalse(BackupCipher.validPassword(CharArray(BackupCipher.MAX_PASSWORD_LENGTH + 1) { 'a' }))
    }
}
