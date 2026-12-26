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
 * Android Keystore key, in `noBackupFilesDir` (never in a backup). Held are
 * the running file of an entry and the ones handed over behind it (task
 * 3.46). A request is deleted when its transfer ends; all of an entry's when
 * it is paused, cancelled or acknowledged or one of its files fails; on load it is validated again exactly like a `start` call.
 */
class TransferSpecStore internal constructor(
    private val dir: File,
    private val sealer: RequestSealer,
    private val codec: RequestCodec,
    /** Whether a stored request's development names are read back (debuggable builds; task 4.19). */
    private val devHostsAllowed: Boolean = false,
) {
    constructor(context: Context) : this(
        File(context.noBackupFilesDir, "golpo-transfer-requests"),
        KeystoreSealer,
        OrgJsonCodec,
        DevHostExemptions.allowedIn(context),
    )

    private fun fileOf(id: String): File {
        val (entryId, ordinal) = splitId(id) ?: throw InvalidTransferSpec("bad transfer id")
        return File(dir, "$entryId.$ordinal.bin")
    }

    @Synchronized
    fun save(spec: TransferSpec) {
        dir.mkdirs()
        val sealed = sealer.seal(codec.encode(spec.toMap()))
        val target = fileOf(spec.id)
        val temp = File(dir, target.name + ".tmp")
        temp.outputStream().use { out -> out.write(sealed) }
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
            val map = codec.decode(sealer.open(file.readBytes()))
            val spec = TransferSpec.parse(map, staging, devHostsAllowed)
            if (spec.id != id) null else spec
        } catch (e: Exception) {
            null
        }
    }

    /** The ordinals of [entryId] with a stored request, in order. */
    fun ordinals(entryId: String): List<Int> =
        names().filter { it.first == entryId }.map { it.second }.sorted()

    /** The entries with a stored request. */
    fun entries(): Set<String> = names().map { it.first }.toSet()

    private fun names(): List<Pair<String, Int>> = (dir.list() ?: emptyArray())
        .filter { it.endsWith(".bin") }
        .mapNotNull { splitId(it.removeSuffix(".bin").replaceFirst('.', '/')) }

    /** Deletes every request of [entryId] (stopped, cancelled, or one of its files failed). */
    @Synchronized
    fun deleteEntry(entryId: String) {
        // An entry id has no dot, so the prefix names this entry only.
        for (name in dir.list() ?: return) if (name.startsWith("$entryId.")) File(dir, name).delete()
    }

    @Synchronized
    fun delete(id: String) {
        try {
            val file = fileOf(id)
            file.delete()
            // A save that died before its rename leaves only this.
            File(dir, file.name + ".tmp").delete()
        } catch (e: InvalidTransferSpec) {
            // Not an id this store ever wrote.
        }
    }
}

/** Seals and opens the stored bytes; production is the Keystore (an AES-256-GCM key that cannot be exported). */
internal interface RequestSealer {
    fun seal(plain: ByteArray): ByteArray
    fun open(sealed: ByteArray): ByteArray
}

/** The request map as bytes and back. */
internal interface RequestCodec {
    fun encode(map: Map<String, Any?>): ByteArray
    fun decode(bytes: ByteArray): Map<String, Any?>
}

/** File layout: iv length (1 byte), iv, AES-GCM ciphertext. */
internal object KeystoreSealer : RequestSealer {
    private const val KEYSTORE = "AndroidKeyStore"
    private const val KEY_ALIAS = "golpo.transfer.requests"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"

    override fun seal(plain: ByteArray): ByteArray {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val iv = cipher.iv
        val sealed = cipher.doFinal(plain)
        return byteArrayOf(iv.size.toByte()) + iv + sealed
    }

    override fun open(sealed: ByteArray): ByteArray {
        val ivLength = sealed[0].toInt() and 0xFF
        val iv = sealed.copyOfRange(1, 1 + ivLength)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, iv))
        return cipher.doFinal(sealed, 1 + ivLength, sealed.size - 1 - ivLength)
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
}

/** The production codec: `org.json` (a stub on the JVM, so unit tests bring their own). */
internal object OrgJsonCodec : RequestCodec {
    override fun encode(map: Map<String, Any?>): ByteArray =
        toJson(map).toString().toByteArray(Charsets.UTF_8)

    override fun decode(bytes: ByteArray): Map<String, Any?> =
        fromJson(JSONObject(String(bytes, Charsets.UTF_8)))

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
