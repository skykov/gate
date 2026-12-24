package xyz.gate.vpn

import org.json.JSONException
import org.json.JSONObject
import java.security.GeneralSecurityException
import java.security.SecureRandom
import java.util.Base64
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

/** The picked backup is encrypted and needs its password before it can open. */
internal class BackupPasswordRequiredException : Exception("The backup is password protected")

/** The supplied password did not open the backup. */
internal class BackupPasswordException : Exception("The backup password is wrong or the file is damaged")

/**
 * Password envelope around a Gate backup.
 *
 * The plain archive is sealed with AES-256-GCM under a key derived from the
 * user's password with PBKDF2-HMAC-SHA256. The envelope only carries public
 * key-derivation parameters (salt, iterations), the IV and the ciphertext; the
 * plain archive never touches the file. The header fields are authenticated as
 * additional data so they cannot be rewritten without breaking the tag.
 */
internal object BackupCipher {
    const val FORMAT = "gate-backup-encrypted"
    const val VERSION = 1
    const val KDF = "pbkdf2-hmac-sha256"
    const val CIPHER = "aes-256-gcm"
    const val ITERATIONS = 210_000
    const val MIN_ITERATIONS = 10_000
    const val MAX_ITERATIONS = 2_000_000
    const val MIN_PASSWORD_LENGTH = 8
    const val MAX_PASSWORD_LENGTH = 128
    const val SALT_BYTES = 16
    const val IV_BYTES = 12
    const val TAG_BITS = 128
    /** Base64 and the JSON envelope add about a third to the sealed archive. */
    const val MAX_ENVELOPE_BYTES = 2 * BackupArchiveCodec.MAX_BYTES
    private const val TAG_BYTES = TAG_BITS / 8
    private const val HEADER = "gate-backup-encrypted|1|pbkdf2-hmac-sha256|"
    private const val MAX_FIELD_LENGTH = 64 * 1024 * 1024

    private val random = SecureRandom()
    private val encoder: Base64.Encoder = Base64.getEncoder()
    private val decoder: Base64.Decoder = Base64.getDecoder()

    fun validPassword(password: CharArray): Boolean =
        password.size in MIN_PASSWORD_LENGTH..MAX_PASSWORD_LENGTH

    private fun parse(bytes: ByteArray): JSONObject? =
        try {
            if (bytes.isEmpty()) null else JSONObject(String(bytes, Charsets.UTF_8))
        } catch (_: JSONException) {
            null
        }

    fun isEncrypted(bytes: ByteArray): Boolean =
        parse(bytes)?.optString("format", "") == FORMAT

    private fun aad(iterations: Int): ByteArray = "$HEADER$iterations".toByteArray(Charsets.UTF_8)

    private fun deriveKey(password: CharArray, salt: ByteArray, iterations: Int): ByteArray {
        val spec = PBEKeySpec(password, salt, iterations, 256)
        try {
            return SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded
        } finally {
            spec.clearPassword()
        }
    }

    fun encrypt(plain: ByteArray, password: CharArray): ByteArray {
        if (!validPassword(password)) {
            throw BackupInvalidException(
                "The backup password must be between $MIN_PASSWORD_LENGTH and $MAX_PASSWORD_LENGTH characters",
            )
        }
        val salt = ByteArray(SALT_BYTES).also { random.nextBytes(it) }
        val iv = ByteArray(IV_BYTES).also { random.nextBytes(it) }
        val key = deriveKey(password, salt, ITERATIONS)
        try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(
                Cipher.ENCRYPT_MODE,
                SecretKeySpec(key, "AES"),
                GCMParameterSpec(TAG_BITS, iv),
            )
            cipher.updateAAD(aad(ITERATIONS))
            val sealed = cipher.doFinal(plain)
            try {
                val root = JSONObject()
                root.put("format", FORMAT)
                root.put("version", VERSION)
                root.put("kdf", KDF)
                root.put("iterations", ITERATIONS)
                root.put("salt", encoder.encodeToString(salt))
                root.put("cipher", CIPHER)
                root.put("iv", encoder.encodeToString(iv))
                root.put("data", encoder.encodeToString(sealed))
                return root.toString().toByteArray(Charsets.UTF_8)
            } finally {
                sealed.fill(0)
            }
        } finally {
            key.fill(0)
        }
    }

    fun decrypt(envelope: ByteArray, password: CharArray): ByteArray {
        if (password.isEmpty()) throw BackupPasswordRequiredException()
        val root = parse(envelope) ?: throw BackupInvalidException("The backup file is not valid JSON")
        if (root.optString("format", "") != FORMAT) {
            throw BackupInvalidException("The backup file is not an encrypted GateRoute backup")
        }
        if (root.optInt("version", 0) != VERSION) {
            throw BackupInvalidException("The encrypted backup has an unsupported version")
        }
        if (root.optString("kdf", "") != KDF || root.optString("cipher", "") != CIPHER) {
            throw BackupInvalidException("The encrypted backup uses unsupported protection")
        }
        val iterations = root.optInt("iterations", 0)
        if (iterations !in MIN_ITERATIONS..MAX_ITERATIONS) {
            throw BackupInvalidException("The encrypted backup has invalid key settings")
        }
        val salt = decodeField(root.optString("salt", ""))
            ?: throw BackupInvalidException("The encrypted backup has an invalid salt")
        val iv = decodeField(root.optString("iv", ""))
            ?: throw BackupInvalidException("The encrypted backup has an invalid IV")
        val data = decodeField(root.optString("data", ""))
            ?: throw BackupInvalidException("The encrypted backup has no encrypted data")
        if (salt.size != SALT_BYTES || iv.size != IV_BYTES || data.size <= TAG_BYTES) {
            throw BackupInvalidException("The encrypted backup has invalid protection data")
        }
        if (data.size > BackupArchiveCodec.MAX_BYTES + TAG_BYTES) {
            throw BackupInvalidException("The encrypted backup is too large")
        }
        val key = deriveKey(password, salt, iterations)
        try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(
                Cipher.DECRYPT_MODE,
                SecretKeySpec(key, "AES"),
                GCMParameterSpec(TAG_BITS, iv),
            )
            cipher.updateAAD(aad(iterations))
            return try {
                cipher.doFinal(data)
            } catch (_: AEADBadTagException) {
                throw BackupPasswordException()
            } catch (_: GeneralSecurityException) {
                throw BackupInvalidException("The encrypted backup could not be opened")
            }
        } finally {
            key.fill(0)
        }
    }

    private fun decodeField(value: String): ByteArray? {
        if (value.isEmpty() || value.length > MAX_FIELD_LENGTH) return null
        return try {
            decoder.decode(value)
        } catch (_: IllegalArgumentException) {
            null
        }
    }
}
