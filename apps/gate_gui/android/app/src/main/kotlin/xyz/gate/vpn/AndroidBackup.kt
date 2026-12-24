package xyz.gate.vpn

import android.content.Context
import java.io.File
import java.io.IOException
import java.text.SimpleDateFormat
import java.util.Base64
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

internal class BackupInvalidException(message: String) : Exception(message)

internal data class BackupSnapshot(
    val configFiles: Map<String, ByteArray>,
    val policyFiles: Map<String, ByteArray>,
    val identities: Map<String, Map<SecureIdentityStore.Record, ByteArray>>,
    val preferences: Map<String, Map<String, Any?>>,
) {
    fun clear() {
        configFiles.values.forEach { it.fill(0) }
        policyFiles.values.forEach { it.fill(0) }
        identities.values.forEach { records -> records.values.forEach { it.fill(0) } }
    }
}

internal object BackupFiles {
    const val MAX_FILE_BYTES = 8 * 1024 * 1024
    const val MAX_TOTAL_BYTES = 16 * 1024 * 1024
    // Downloaded geo databases live inside the config folder; they are
    // re-downloadable cache, can be tens of megabytes, and stay on the device
    // when a backup is restored.
    val CACHE_TOP_DIRECTORIES = setOf("geo")
    private const val MAX_DEPTH = 4

    private fun isTemporary(name: String): Boolean = name.endsWith(".tmp") || name.endsWith(".lock")

    fun validRelativePath(path: String, allowNested: Boolean): Boolean {
        if (path.isEmpty() || path.length > 200) return false
        if (path.startsWith("/") || path.contains('\\') || path.contains('\u0000')) return false
        val parts = path.split('/')
        if (!allowNested && parts.size != 1) return false
        if (parts.size > MAX_DEPTH) return false
        return parts.all { part ->
            part.isNotEmpty() &&
                part.length <= 80 &&
                part != "." &&
                part != ".." &&
                part.all { ch -> ch.isLetterOrDigit() || ch == '-' || ch == '_' || ch == '.' }
        }
    }

    fun readDirectory(
        root: File,
        allowNested: Boolean,
        skipTopDirectories: Set<String> = emptySet(),
    ): Map<String, ByteArray> {
        if (!root.isDirectory) return emptyMap()
        val collected = sortedMapOf<String, ByteArray>()
        var total = 0L
        root.walkTopDown().forEach { file ->
            if (!file.isFile) return@forEach
            val relative = file.relativeTo(root).invariantSeparatorsPath
            if (relative.substringBefore('/') in skipTopDirectories) return@forEach
            if (!validRelativePath(relative, allowNested) || isTemporary(relative)) return@forEach
            if (file.length() > MAX_FILE_BYTES) throw IOException("Config file is too large: $relative")
            val bytes = file.readBytes()
            total += bytes.size
            if (total > MAX_TOTAL_BYTES) {
                bytes.fill(0)
                collected.values.forEach { it.fill(0) }
                throw IOException("The configuration directory is too large to back up")
            }
            collected[relative] = bytes
        }
        return collected
    }

    fun replaceDirectory(
        root: File,
        files: Map<String, ByteArray>,
        allowNested: Boolean,
        keepTopDirectories: Set<String> = emptySet(),
    ) {
        if (!root.isDirectory && !root.mkdirs() && !root.isDirectory) {
            throw IOException("Could not create the configuration directory")
        }
        val rootPath = root.canonicalFile
        for ((relative, bytes) in files) {
            if (!validRelativePath(relative, allowNested)) {
                throw BackupInvalidException("The backup contains an invalid file path")
            }
            if (bytes.size > MAX_FILE_BYTES) throw BackupInvalidException("A file in the backup is too large")
            val destination = File(rootPath, relative).canonicalFile
            if (!destination.path.startsWith(rootPath.path + File.separator)) {
                throw BackupInvalidException("The backup contains a file outside its folder")
            }
        }
        rootPath.listFiles()?.forEach { entry ->
            if (entry.name in keepTopDirectories) return@forEach
            if (!entry.deleteRecursively()) throw IOException("Could not clear ${entry.name}")
        }
        for ((relative, bytes) in files) {
            val destination = File(rootPath, relative)
            val parent = destination.parentFile
            if (parent != null && !parent.isDirectory && !parent.mkdirs() && !parent.isDirectory) {
                throw IOException("Could not create a folder for ${destination.name}")
            }
            val temp = File(parent, destination.name + ".restore.tmp")
            temp.writeBytes(bytes)
            if (destination.exists() && !destination.delete()) {
                temp.delete()
                throw IOException("Could not replace ${destination.name}")
            }
            if (!temp.renameTo(destination)) {
                temp.delete()
                throw IOException("Could not write ${destination.name}")
            }
        }
    }
}

internal object BackupArchiveCodec {
    const val FORMAT = "gate-backup"
    const val VERSION = 1
    const val MAX_BYTES = 24 * 1024 * 1024
    const val MAX_IDENTITY_BYTES = 128 * 1024
    val PREFERENCE_NAMES = setOf("FlutterSharedPreferences", "gate_identity_v1")
    private const val CONFIG_FILE = "profiles-v2.json"
    private val profileIdPattern = Regex("^[A-Za-z0-9._-]{1,64}$")

    fun profileIds(configFiles: Map<String, ByteArray>): List<String> {
        val raw = configFiles[CONFIG_FILE] ?: return emptyList()
        return try {
            val root = JSONObject(String(raw, Charsets.UTF_8))
            val profiles = root.optJSONArray("profiles") ?: return emptyList()
            val ids = mutableListOf<String>()
            for (index in 0 until profiles.length()) {
                val id = profiles.optJSONObject(index)?.optString("id", "") ?: ""
                if (id.isNotEmpty() && id !in ids) ids += id
            }
            ids
        } catch (_: JSONException) {
            emptyList()
        }
    }

    fun encode(snapshot: BackupSnapshot, appVersion: String, createdAt: String): ByteArray {
        val root = JSONObject()
        root.put("format", FORMAT)
        root.put("version", VERSION)
        root.put("created_at", createdAt)
        root.put("app_version", appVersion)
        root.put("config", encodeFiles(snapshot.configFiles))
        root.put("policy", encodeFiles(snapshot.policyFiles))
        val identities = JSONObject()
        for ((profileId, records) in snapshot.identities) {
            val recordMap = JSONObject()
            for ((record, bytes) in records) {
                recordMap.put(record.key, Base64.getEncoder().encodeToString(bytes))
            }
            identities.put(profileId, recordMap)
        }
        root.put("identities", identities)
        val preferences = JSONObject()
        for ((name, values) in snapshot.preferences) {
            val entries = JSONObject()
            for ((key, value) in values) {
                val encoded = encodePreference(value) ?: continue
                entries.put(key, encoded)
            }
            preferences.put(name, entries)
        }
        root.put("preferences", preferences)
        return root.toString().toByteArray(Charsets.UTF_8)
    }

    private fun encodeFiles(files: Map<String, ByteArray>): JSONObject {
        val json = JSONObject()
        for ((name, bytes) in files) json.put(name, Base64.getEncoder().encodeToString(bytes))
        return json
    }

    private fun encodePreference(value: Any?): JSONObject? = when (value) {
        is String -> JSONObject().put("type", "string").put("value", value)
        is Boolean -> JSONObject().put("type", "bool").put("value", value)
        is Long -> JSONObject().put("type", "long").put("value", value)
        is Int -> JSONObject().put("type", "long").put("value", value.toLong())
        is Float -> JSONObject().put("type", "float").put("value", value.toDouble())
        is Set<*> -> {
            val array = JSONArray()
            for (item in value) {
                if (item !is String) return null
                array.put(item)
            }
            JSONObject().put("type", "string_set").put("value", array)
        }
        else -> null
    }

    fun decode(bytes: ByteArray): BackupSnapshot {
        if (bytes.isEmpty()) throw BackupInvalidException("The backup file is empty")
        if (bytes.size > MAX_BYTES) throw BackupInvalidException("The backup file is too large")
        val root = try {
            JSONObject(String(bytes, Charsets.UTF_8))
        } catch (_: JSONException) {
            throw BackupInvalidException("The backup file is not valid JSON")
        }
        if (root.optString("format") != FORMAT) throw BackupInvalidException("The file is not a GateRoute backup")
        if (root.optInt("version", -1) != VERSION) {
            throw BackupInvalidException("This backup version is not supported")
        }
        val config = decodeFiles(root.optJSONObject("config") ?: JSONObject(), "config", allowNested = true)
        val profileBytes = config[CONFIG_FILE]
        if (profileBytes == null || profileBytes.isEmpty()) {
            throw BackupInvalidException("The backup does not contain GateRoute's profiles")
        }
        val policy = decodeFiles(root.optJSONObject("policy") ?: JSONObject(), "policy", allowNested = false)
        val identities = decodeIdentities(root.optJSONObject("identities") ?: JSONObject())
        val preferences = decodePreferences(root.optJSONObject("preferences") ?: JSONObject())
        return BackupSnapshot(config, policy, identities, preferences)
    }

    private fun decodeFiles(
        json: JSONObject,
        label: String,
        allowNested: Boolean,
    ): Map<String, ByteArray> {
        val files = linkedMapOf<String, ByteArray>()
        val names = json.keys()
        var total = 0L
        while (names.hasNext()) {
            val name = names.next()
            if (!BackupFiles.validRelativePath(name, allowNested)) {
                throw BackupInvalidException("The backup contains an invalid $label file name")
            }
            val data = decodeBase64(json.optString(name, ""))
                ?: throw BackupInvalidException("The backup contains invalid $label data")
            if (data.size > BackupFiles.MAX_FILE_BYTES) {
                throw BackupInvalidException("A $label file in the backup is too large")
            }
            total += data.size
            if (total > BackupFiles.MAX_TOTAL_BYTES) {
                throw BackupInvalidException("The $label data in the backup is too large")
            }
            files[name] = data
        }
        return files
    }

    private fun decodeIdentities(json: JSONObject): Map<String, Map<SecureIdentityStore.Record, ByteArray>> {
        val recordsByKey = SecureIdentityStore.Record.entries.associateBy { it.key }
        val result = linkedMapOf<String, Map<SecureIdentityStore.Record, ByteArray>>()
        val ids = json.keys()
        while (ids.hasNext()) {
            val profileId = ids.next()
            if (!profileIdPattern.matches(profileId)) {
                throw BackupInvalidException("The backup contains an invalid profile id")
            }
            val recordJson = json.optJSONObject(profileId)
                ?: throw BackupInvalidException("The backup contains an invalid identity record")
            val records = linkedMapOf<SecureIdentityStore.Record, ByteArray>()
            val recordKeys = recordJson.keys()
            while (recordKeys.hasNext()) {
                val key = recordKeys.next()
                val record = recordsByKey[key]
                    ?: throw BackupInvalidException("The backup contains an unknown identity record type")
                val data = decodeBase64(recordJson.optString(key, ""))
                    ?: throw BackupInvalidException("The backup contains invalid identity data")
                if (data.isEmpty() || data.size > MAX_IDENTITY_BYTES) {
                    throw BackupInvalidException("The backup contains invalid identity data")
                }
                records[record] = data
            }
            if (records.isNotEmpty()) result[profileId] = records
        }
        return result
    }

    private fun decodePreferences(json: JSONObject): Map<String, Map<String, Any?>> {
        val result = linkedMapOf<String, Map<String, Any?>>()
        val names = json.keys()
        while (names.hasNext()) {
            val name = names.next()
            if (name !in PREFERENCE_NAMES) {
                throw BackupInvalidException("The backup contains unknown preferences")
            }
            val entriesJson = json.optJSONObject(name)
                ?: throw BackupInvalidException("The backup contains invalid preferences data")
            val values = linkedMapOf<String, Any?>()
            val keys = entriesJson.keys()
            while (keys.hasNext()) {
                val key = keys.next()
                if (key.isEmpty() || key.length > 256) {
                    throw BackupInvalidException("The backup contains an invalid preference key")
                }
                val entry = entriesJson.optJSONObject(key)
                    ?: throw BackupInvalidException("The backup contains invalid preference data")
                values[key] = decodePreference(entry)
                    ?: throw BackupInvalidException("The backup contains invalid preference data")
            }
            result[name] = values
        }
        return result
    }

    private fun decodePreference(entry: JSONObject): Any? = when (entry.optString("type", "")) {
        "string" -> entry.optString("value", "")
        "bool" -> entry.optBoolean("value")
        "long" -> entry.optLong("value")
        "float" -> entry.optDouble("value").toFloat()
        "string_set" -> {
            val array = entry.optJSONArray("value") ?: return null
            val set = linkedSetOf<String>()
            for (index in 0 until array.length()) {
                val item = array.opt(index)
                if (item !is String) return null
                set += item
            }
            set
        }
        else -> null
    }

    private fun decodeBase64(value: String): ByteArray? {
        if (value.isEmpty()) return null
        return try {
            Base64.getDecoder().decode(value)
        } catch (_: IllegalArgumentException) {
            null
        }
    }
}

internal object AndroidBackup {
    const val STAGED_FILE = "backup-restore-staged.json"
    const val PENDING_FILE = "backup-restore-pending.json"
    const val STATE_PREFERENCES = "gate_backup_state"
    const val RESULT_OK = "ok"
    const val RESULT_FAILED = "failed"
    private const val LAST_RESULT_KEY = "last_result"
    private val lock = Any()
    private var appliedInThisProcess = false

    private fun configDirectory(context: Context): File =
        File(context.applicationContext.noBackupFilesDir, "gate_config")

    private fun policyDirectory(context: Context): File =
        File(context.applicationContext.filesDir, "policy-v2")

    private fun pendingFile(context: Context): File =
        File(context.applicationContext.filesDir, PENDING_FILE)

    private fun stagedFile(context: Context): File =
        File(context.applicationContext.filesDir, STAGED_FILE)

    private fun timestamp(): String {
        val format = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US)
        format.timeZone = TimeZone.getTimeZone("UTC")
        return format.format(Date())
    }

    fun defaultFileName(): String {
        val format = SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US)
        format.timeZone = TimeZone.getTimeZone("UTC")
        return "gate-backup-${format.format(Date())}.json"
    }

    fun export(
        context: Context,
        identityStore: SecureIdentityStore,
        appVersion: String,
        password: CharArray? = null,
    ): ByteArray {
        val app = context.applicationContext
        val configFiles = BackupFiles.readDirectory(
            configDirectory(app),
            allowNested = true,
            skipTopDirectories = BackupFiles.CACHE_TOP_DIRECTORIES,
        )
        val policyFiles = BackupFiles.readDirectory(policyDirectory(app), allowNested = false)
        try {
            if (!configFiles.containsKey("profiles-v2.json")) {
                throw IOException("GateRoute has no profile data to back up")
            }
            val identities = linkedMapOf<String, Map<SecureIdentityStore.Record, ByteArray>>()
            for (profileId in BackupArchiveCodec.profileIds(configFiles)) {
                if (profileId.length > 64) continue
                val records = linkedMapOf<SecureIdentityStore.Record, ByteArray>()
                for (record in SecureIdentityStore.Record.entries) {
                    val value = identityStore.get(profileId, record) ?: continue
                    if (value.isEmpty() || value.size > BackupArchiveCodec.MAX_IDENTITY_BYTES) {
                        value.fill(0)
                        continue
                    }
                    records[record] = value
                }
                if (records.isNotEmpty()) identities[profileId] = records
            }
            val preferences = linkedMapOf<String, Map<String, Any?>>()
            for (name in BackupArchiveCodec.PREFERENCE_NAMES) {
                val values = linkedMapOf<String, Any?>()
                for ((key, value) in app.getSharedPreferences(name, Context.MODE_PRIVATE).all) {
                    if (key.length <= 256) values[key] = value
                }
                if (values.isNotEmpty()) preferences[name] = values
            }
            val snapshot = BackupSnapshot(configFiles, policyFiles, identities, preferences)
            return try {
                val plain = BackupArchiveCodec.encode(snapshot, appVersion, timestamp())
                if (password == null) {
                    plain
                } else {
                    try {
                        BackupCipher.encrypt(plain, password)
                    } finally {
                        plain.fill(0)
                    }
                }
            } finally {
                snapshot.clear()
            }
        } catch (error: Exception) {
            configFiles.values.forEach { it.fill(0) }
            policyFiles.values.forEach { it.fill(0) }
            throw error
        }
    }

    /**
     * Decodes a picked backup and stages it for the confirm step. An encrypted
     * backup opens only with its password; without one the caller is told to
     * ask for it. A plain archive ignores any password supplied by mistake.
     */
    fun stageRestore(
        context: Context,
        bytes: ByteArray,
        password: CharArray? = null,
    ): Map<String, Any?> {
        val app = context.applicationContext
        val plain = openArchive(bytes, password)
        try {
            val snapshot = BackupArchiveCodec.decode(plain)
            try {
                val staged = stagedFile(app)
                val temp = File(staged.parentFile, "$STAGED_FILE.tmp")
                temp.writeBytes(plain)
                if (staged.exists() && !staged.delete()) {
                    temp.delete()
                    throw IOException("Could not replace the staged restore")
                }
                if (!temp.renameTo(staged)) {
                    temp.delete()
                    throw IOException("Could not stage the backup restore")
                }
                var identityCount = 0
                for (records in snapshot.identities.values) identityCount += records.size
                return mapOf(
                    "config_files" to snapshot.configFiles.size,
                    "policy_files" to snapshot.policyFiles.size,
                    "identities" to identityCount,
                )
            } finally {
                snapshot.clear()
            }
        } finally {
            if (plain !== bytes) plain.fill(0)
        }
    }

    private fun openArchive(bytes: ByteArray, password: CharArray?): ByteArray {
        if (!BackupCipher.isEncrypted(bytes)) return bytes
        if (password == null || password.isEmpty()) throw BackupPasswordRequiredException()
        return BackupCipher.decrypt(bytes, password)
    }

    fun hasPendingRestore(context: Context): Boolean = pendingFile(context).isFile

    fun hasStagedRestore(context: Context): Boolean = stagedFile(context).isFile

    /**
     * Drops a backup the user picked but did not confirm. Staged files are
     * never applied on their own; only a confirmed restore becomes pending.
     */
    fun discardStagedRestore(context: Context) {
        val staged = stagedFile(context)
        if (staged.isFile) staged.delete()
        val temp = File(staged.parentFile, "$STAGED_FILE.tmp")
        if (temp.isFile) temp.delete()
    }

    /**
     * A staged backup is applied on the first Activity creation of a fresh
     * process. Later activities in the same process must not overwrite live
     * data that the engine has already started writing.
     */
    fun applyPendingRestoreOnce(context: Context): Boolean {
        synchronized(lock) {
            if (appliedInThisProcess) return false
            appliedInThisProcess = true
            // A staged file left by an earlier process was never confirmed.
            discardStagedRestore(context)
            return applyPendingRestore(context) != null
        }
    }

    /**
     * Applies the staged backup while the app is still running. The caller
     * restarts the process right after, so the engine never sees a mix of old
     * in-memory profiles and restored files.
     */
    fun restoreNow(context: Context): Map<String, Any?>? {
        synchronized(lock) {
            appliedInThisProcess = true
            try {
                promoteStagedRestore(context.applicationContext)
            } catch (_: IOException) {
                discardStagedRestore(context)
                return null
            }
            return applyPendingRestore(context)
        }
    }

    /**
     * Promotes a confirmed staged backup to pending before restoring, so a
     * crash halfway through is finished from the same bytes on next launch.
     */
    private fun promoteStagedRestore(app: Context) {
        val staged = stagedFile(app)
        if (!staged.isFile) return
        val pending = pendingFile(app)
        if (pending.exists() && !pending.delete()) {
            throw IOException("Could not replace the pending restore")
        }
        if (!staged.renameTo(pending)) {
            throw IOException("Could not confirm the staged restore")
        }
    }

    fun consumeRestoreResult(context: Context): String? {
        val state = context.applicationContext.getSharedPreferences(STATE_PREFERENCES, Context.MODE_PRIVATE)
        val result = state.getString(LAST_RESULT_KEY, null) ?: return null
        state.edit().remove(LAST_RESULT_KEY).commit()
        return result
    }

    private fun applyPendingRestore(context: Context): Map<String, Any?>? {
        val app = context.applicationContext
        val pending = pendingFile(app)
        if (!pending.isFile) return null
        val state = app.getSharedPreferences(STATE_PREFERENCES, Context.MODE_PRIVATE)
        return try {
            if (pending.length() > BackupArchiveCodec.MAX_BYTES) {
                throw BackupInvalidException("The backup file is too large")
            }
            val snapshot = BackupArchiveCodec.decode(pending.readBytes())
            val summary = try {
                restoreSnapshot(app, snapshot)
            } finally {
                snapshot.clear()
            }
            pending.delete()
            state.edit().putString(LAST_RESULT_KEY, RESULT_OK).commit()
            summary
        } catch (_: Exception) {
            pending.delete()
            state.edit().putString(LAST_RESULT_KEY, RESULT_FAILED).commit()
            null
        }
    }

    private fun restoreSnapshot(app: Context, snapshot: BackupSnapshot): Map<String, Any?> {
        val configDir = configDirectory(app)
        val policyDir = policyDirectory(app)
        val previousIds = previousProfileIds(configDir)
        // Preferences first: identity writes remove their legacy preference keys.
        for ((name, values) in snapshot.preferences) {
            val preferences = app.getSharedPreferences(name, Context.MODE_PRIVATE)
            val editor = preferences.edit().clear()
            for ((key, value) in values) {
                when (value) {
                    is String -> editor.putString(key, value)
                    is Boolean -> editor.putBoolean(key, value)
                    is Long -> editor.putLong(key, value)
                    is Float -> editor.putFloat(key, value)
                    is Set<*> -> editor.putStringSet(key, value.filterIsInstance<String>().toSet())
                }
            }
            if (!editor.commit()) throw IOException("Could not restore preferences")
        }
        BackupFiles.replaceDirectory(
            configDir,
            snapshot.configFiles,
            allowNested = true,
            keepTopDirectories = BackupFiles.CACHE_TOP_DIRECTORIES,
        )
        BackupFiles.replaceDirectory(policyDir, snapshot.policyFiles, allowNested = false)
        val store = SecureIdentityStore(app)
        val restoredIds = snapshot.identities.keys
        for (profileId in previousIds) {
            if (profileId !in restoredIds) store.deleteIdentity(profileId)
        }
        var identityCount = 0
        for (profileId in restoredIds) {
            val records = snapshot.identities.getValue(profileId)
            for (record in SecureIdentityStore.Record.entries) {
                val value = records[record]
                if (value != null) {
                    store.put(profileId, record, value)
                    identityCount += 1
                } else {
                    store.delete(profileId, record)
                }
            }
        }
        return mapOf(
            "config_files" to snapshot.configFiles.size,
            "policy_files" to snapshot.policyFiles.size,
            "identities" to identityCount,
        )
    }

    private fun previousProfileIds(configDir: File): List<String> {
        val file = File(configDir, "profiles-v2.json")
        if (!file.isFile || file.length() > BackupFiles.MAX_FILE_BYTES) return emptyList()
        val bytes = file.readBytes()
        return try {
            BackupArchiveCodec.profileIds(mapOf("profiles-v2.json" to bytes))
        } finally {
            bytes.fill(0)
        }
    }
}
