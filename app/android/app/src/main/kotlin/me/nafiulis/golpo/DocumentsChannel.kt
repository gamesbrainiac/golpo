package me.nafiulis.golpo

import android.content.ContentResolver
import android.content.Intent
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.FileNotFoundException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/**
 * Read-only access to documents the user granted through the system picker
 * (add-library design L1, L3). Channel `me.nafiulis.golpo/documents`:
 *
 * - `persistedGrants()`: `[{uri, persistedAtMs}]`, read grants only.
 * - `takeGrant(uri)` / `releaseGrant(uri)`: read-only persistable grant.
 * - `stat(uris)`: per uri `{uri, displayName, size, lastModified, flags,
 *   mimeType}` or `{uri, error, message}` with error `revoked`, `notFound`
 *   or `other`.
 * - `listTree(treeUri, maxDepth, maxEntries, ignoreDeeper)`: every child, recursively,
 *   as `{uri, displayName, relativePath, isDirectory, size, lastModified,
 *   mimeType}`; child uris come from `buildDocumentUriUsingTree`.
 * - `open(uri)`: `{handle, fd, size}` for a regular seekable file, else the
 *   error `notSeekable`. The descriptor stays open until `close(handle)`.
 * - `openStream(uri)`: `{handle}` for a sequential read of any document,
 *   including the non-seekable and virtual ones `open` refuses (the import
 *   copies those once into storage). `read(handle, length)` answers the next
 *   bytes (empty at the end). Nothing is cached.
 * - `close(handle)` (descriptors and streams).
 *
 * Errors surface as `PlatformException` codes `revoked`, `notFound`,
 * `notSeekable`, `other`. Everything runs on a background executor and
 * answers on the main thread. There is no write call and nothing here ever
 * calls `DocumentsContract.deleteDocument`: no path can delete a user file.
 */
class DocumentsChannel private constructor(context: Context) :
    MethodChannel.MethodCallHandler {
    private val resolver: ContentResolver = context.applicationContext.contentResolver
    private val main = Handler(Looper.getMainLooper())
    private val executor = Executors.newFixedThreadPool(2)
    private val handles = ConcurrentHashMap<Int, ParcelFileDescriptor>()
    private val streams = ConcurrentHashMap<Int, java.io.InputStream>()
    private val nextHandle = AtomicInteger(1)

    private class Failure(val kind: String, message: String) : Exception(message)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        executor.execute {
            try {
                val answer = channelReply(dispatch(call))
                main.post { result.success(answer) }
            } catch (e: NotImplementedError) {
                main.post { result.notImplemented() }
            } catch (e: Failure) {
                main.post { result.error(e.kind, e.message, null) }
            } catch (e: Exception) {
                val kind = kindOf(e)
                main.post { result.error(kind, e.message, null) }
            }
        }
    }

    private fun dispatch(call: MethodCall): Any? = when (call.method) {
        "persistedGrants" -> persistedGrants()
        // Android 8 to 10 keep 128 persisted grants, Android 11+ keep 512
        // (design L2); beyond that the system drops the oldest silently.
        "platformGrantLimit" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) 512 else 128
        "takeGrant" -> {
            take(uriArg(call))
            null
        }
        "releaseGrant" -> {
            release(uriArg(call))
            null
        }
        "stat" -> {
            val uris = call.argument<List<String>>("uris") ?: throw Failure("other", "uris missing")
            uris.map { stat(it) }
        }
        "listTree" -> {
            val tree = call.argument<String>("treeUri") ?: throw Failure("other", "treeUri missing")
            listTree(
                Uri.parse(tree),
                call.argument<Int>("maxDepth") ?: 8,
                call.argument<Int>("maxEntries") ?: 20000,
                call.argument<Boolean>("ignoreDeeper") ?: false,
            )
        }
        "open" -> open(uriArg(call))
        "openStream" -> openStream(uriArg(call))
        "read" -> {
            val handle = call.argument<Int>("handle") ?: throw Failure("other", "handle missing")
            val length = call.argument<Int>("length") ?: throw Failure("other", "length missing")
            read(handle, length)
        }
        "close" -> {
            val handle = call.argument<Int>("handle") ?: throw Failure("other", "handle missing")
            handles.remove(handle)?.close()
            streams.remove(handle)?.close()
            null
        }
        else -> throw NotImplementedError()
    }

    private fun uriArg(call: MethodCall): Uri =
        Uri.parse(call.argument<String>("uri") ?: throw Failure("other", "uri missing"))

    private fun kindOf(e: Exception): String = when (e) {
        is SecurityException -> "revoked"
        is FileNotFoundException -> "notFound"
        else -> "other"
    }

    private fun persistedGrants(): List<Map<String, Any?>> =
        resolver.persistedUriPermissions.filter { it.isReadPermission }.map {
            mapOf("uri" to it.uri.toString(), "persistedAtMs" to it.persistedTime)
        }

    private fun take(uri: Uri) {
        // Read only: never ask for write access.
        resolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }

    private fun release(uri: Uri) {
        try {
            resolver.releasePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (_: SecurityException) {
            // Already gone: releasing an absent grant is not an error.
        }
    }

    /** A tree uri names a folder only; its document uri is what can be queried. */
    private fun queryable(uri: Uri): Uri {
        val segments = uri.pathSegments
        val isTree = segments.size == 2 && segments[0] == "tree"
        return if (isTree) {
            DocumentsContract.buildDocumentUriUsingTree(uri, DocumentsContract.getTreeDocumentId(uri))
        } else {
            uri
        }
    }

    private fun stat(raw: String): Map<String, Any?> {
        return try {
            val uri = queryable(Uri.parse(raw))
            // Every column: a provider that knows fewer answers fewer.
            val cursor = resolver.query(uri, null, null, null, null)
                ?: return failed(raw, "notFound", "No provider answer")
            cursor.use {
                if (!it.moveToFirst()) return failed(raw, "notFound", "Document is gone")
                // A document of a documents provider answers every column; a
                // file another app shared (a FileProvider or the media store)
                // answers the name and size only, so each column is optional.
                fun text(name: String): String? =
                    it.getColumnIndex(name).let { i -> if (i < 0 || it.isNull(i)) null else it.getString(i) }
                fun number(name: String): Long? =
                    it.getColumnIndex(name).let { i -> if (i < 0 || it.isNull(i)) null else it.getLong(i) }
                mapOf(
                    "uri" to raw,
                    "displayName" to (text(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                        ?: text(OpenableColumns.DISPLAY_NAME)),
                    "size" to (number(DocumentsContract.Document.COLUMN_SIZE)
                        ?: number(OpenableColumns.SIZE)),
                    "lastModified" to number(DocumentsContract.Document.COLUMN_LAST_MODIFIED),
                    "flags" to (number(DocumentsContract.Document.COLUMN_FLAGS)?.toInt() ?: 0),
                    "mimeType" to (text(DocumentsContract.Document.COLUMN_MIME_TYPE)
                        ?: resolver.getType(uri)),
                )
            }
        } catch (e: Exception) {
            failed(raw, kindOf(e), e.message ?: "")
        }
    }

    private fun failed(uri: String, kind: String, message: String): Map<String, Any?> =
        mapOf("uri" to uri, "error" to kind, "message" to message)

    private fun listTree(tree: Uri, maxDepth: Int, maxEntries: Int, ignoreDeeper: Boolean): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        fun walk(parentId: String, prefix: String, depth: Int) {
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentId)
            val cursor = resolver.query(children, projection, null, null, null)
                ?: throw Failure("notFound", "Folder is gone")
            cursor.use {
                while (it.moveToNext()) {
                    if (out.size >= maxEntries) {
                        throw Failure("limitExceeded", "The folder has more than $maxEntries entries.")
                    }
                    val id = it.getString(0)
                    val name = it.getString(1) ?: id
                    val mime = it.getString(2)
                    val isDir = mime == DocumentsContract.Document.MIME_TYPE_DIR
                    val path = prefix + name
                    out.add(
                        mapOf(
                            "uri" to DocumentsContract.buildDocumentUriUsingTree(tree, id).toString(),
                            "displayName" to name,
                            "relativePath" to path,
                            "isDirectory" to isDir,
                            "size" to if (it.isNull(3)) null else it.getLong(3),
                            "lastModified" to if (it.isNull(4)) null else it.getLong(4),
                            "mimeType" to mime,
                        ),
                    )
                    if (isDir) {
                        if (depth + 1 > maxDepth) {
                            // The watched folder lists its top level only.
                            if (ignoreDeeper) continue
                            throw Failure("limitExceeded", "The folder is nested deeper than $maxDepth levels.")
                        }
                        walk(id, "$path/", depth + 1)
                    }
                }
            }
        }
        walk(DocumentsContract.getTreeDocumentId(tree), "", 0)
        return out
    }

    private fun open(uri: Uri): Map<String, Any?> {
        val info = stat(uri.toString())
        (info["error"] as String?)?.let { throw Failure(it, info["message"] as String? ?: "") }
        val flags = info["flags"] as Int
        if (flags and DocumentsContract.Document.FLAG_VIRTUAL_DOCUMENT != 0) {
            throw Failure("notSeekable", "Virtual document")
        }
        val pfd = resolver.openFileDescriptor(uri, "r")
            ?: throw Failure("notFound", "Provider returned no descriptor")
        try {
            val st = Os.fstat(pfd.fileDescriptor)
            if (!OsConstants.S_ISREG(st.st_mode)) throw Failure("notSeekable", "Not a regular file")
            Os.lseek(pfd.fileDescriptor, 0, OsConstants.SEEK_CUR)
            val handle = nextHandle.getAndIncrement()
            handles[handle] = pfd
            return mapOf("handle" to handle, "fd" to pfd.fd, "size" to st.st_size)
        } catch (e: ErrnoException) {
            pfd.close()
            throw Failure(if (e.errno == OsConstants.ESPIPE) "notSeekable" else "other", e.message ?: "")
        } catch (e: Failure) {
            pfd.close()
            throw e
        }
    }

    private fun openStream(uri: Uri): Map<String, Any?> {
        val info = stat(uri.toString())
        (info["error"] as String?)?.let { throw Failure(it, info["message"] as String? ?: "") }
        val flags = info["flags"] as Int
        val input = if (flags and DocumentsContract.Document.FLAG_VIRTUAL_DOCUMENT != 0) {
            // A virtual document (a cloud-native file) streams an export of itself.
            val type = resolver.getStreamTypes(uri, "*/*")?.firstOrNull()
                ?: throw Failure("other", "The document has no readable form")
            resolver.openTypedAssetFileDescriptor(uri, type, null)?.createInputStream()
        } else {
            resolver.openInputStream(uri)
        } ?: throw Failure("notFound", "Provider returned no stream")
        val handle = nextHandle.getAndIncrement()
        streams[handle] = input
        return mapOf("handle" to handle)
    }

    private fun read(handle: Int, length: Int): ByteArray {
        val input = streams[handle] ?: throw Failure("other", "Unknown stream")
        val buffer = ByteArray(length)
        val n = input.read(buffer, 0, length)
        return if (n <= 0) ByteArray(0) else buffer.copyOf(n)
    }

    companion object {
        const val CHANNEL = "me.nafiulis.golpo/documents"

        fun register(messenger: BinaryMessenger, context: Context) {
            MethodChannel(messenger, CHANNEL).setMethodCallHandler(DocumentsChannel(context))
        }
    }
}
