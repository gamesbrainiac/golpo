package me.nafiulis.golpo.downloads

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Keeps the request of each queued transfer (URL, descriptor headers,
 * allowlist) for the worker, which may run after the process that started
 * it is gone. Descriptor headers are secrets (design D12: "kept in secure
 * storage, not the database"), so nothing of a request goes into
 * WorkManager's database: its input data holds the transfer id only, and
 * the request is stored here, AES-256-GCM encrypted with a non-exportable
 * Android Keystore key, in `noBackupFilesDir` (never in a backup). A
 * request is deleted when its transfer ends, is paused, cancelled or
 * acknowledged; on load it is validated again exactly like a `start` call.
 */
class TransferSpecStore(context: Context) {
    private val dir = File(context.noBackupFilesDir, "golpo-transfer-requests")

    private fun fileOf(id: String): File {
        val (entryId, ordinal) = splitId(id) ?: throw InvalidTransferSpec("bad transfer id")
        return File(dir, "$entryId.$ordinal.bin")
    }

    @Synchronized
    fun save(spec: TransferSpec) {
        dir.mkdirs()
        val plain = toJson(spec.toMap()).toString().toByteArray(Charsets.UTF_8)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val iv = cipher.iv
        val sealed = cipher.doFinal(plain)
        val target = fileOf(spec.id)
        val temp = File(dir, target.name + ".tmp")
        temp.outputStream().use { out ->
            out.write(iv.size)
            out.write(iv)
            out.write(sealed)
        }
        if (!temp.renameTo(target)) {
            temp.delete()
            throw java.io.IOException("could not store the transfer request")
        }
    }

    /** The stored request, validated again; null when missing or unreadable. */
    @Synchronized
    fun load(id: String, staging: StagingDirectory): TransferSpec? {
        val file = fileOf(id)
        if (!file.isFile) return null
        return try {
            val bytes = file.readBytes()
            val ivLength = bytes[0].toInt() and 0xFF
            val iv = bytes.copyOfRange(1, 1 + ivLength)
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, iv))
            val plain = cipher.doFinal(bytes, 1 + ivLength, bytes.size - 1 - ivLength)
            val map = fromJson(JSONObject(String(plain, Charsets.UTF_8)))
            val spec = TransferSpec.parse(map, staging)
            if (spec.id != id) null else spec
        } catch (e: Exception) {
            null
        }
    }

    @Synchronized
    fun delete(id: String) {
        try {
            fileOf(id).delete()
        } catch (e: InvalidTransferSpec) {
            // Not an id this store ever wrote.
        }
    }

    private fun key(): SecretKey {
        val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        (store.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE)
        generator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return generator.generateKey()
    }

    companion object {
        private const val KEYSTORE = "AndroidKeyStore"
        private const val KEY_ALIAS = "golpo.transfer.requests"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"

        private fun toJson(map: Map<String, Any?>): JSONObject {
            val o = JSONObject()
            for ((k, v) in map) {
                when (v) {
                    null -> {}
                    is Map<*, *> -> o.put(k, JSONObject(v.mapKeys { it.key.toString() }))
                    is List<*> -> o.put(k, JSONArray(v))
                    else -> o.put(k, v)
                }
            }
            return o
        }

        private fun fromJson(o: JSONObject): Map<String, Any?> {
            val out = HashMap<String, Any?>()
            for (k in o.keys()) {
                out[k] = when (val v = o.get(k)) {
                    is JSONObject -> v.keys().asSequence().associateWith { v.getString(it) }
                    is JSONArray -> (0 until v.length()).map { v.getString(it) }
                    JSONObject.NULL -> null
                    else -> v
                }
            }
            return out
        }
    }
}

/** `<entryId>/<ordinal>` split and checked, or null. */
fun splitId(id: String): Pair<String, Int>? {
    val slash = id.indexOf('/')
    if (slash <= 0 || slash != id.lastIndexOf('/')) return null
    val entryId = id.substring(0, slash)
    val ordinal = id.substring(slash + 1).toIntOrNull() ?: return null
    if (!StagingDirectory.SAFE_SEGMENT.matches(entryId)) return null
    if (ordinal < 0 || ordinal >= NativeTransferLimits.MAX_FILES) return null
    if ("$entryId/$ordinal" != id) return null
    return entryId to ordinal
}
