package me.nafiulis.golpo

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import java.io.File

/**
 * Serves book covers and the default artwork, read-only, to the system UI
 * (PLY-604). The system media controls draw a resume card's artwork from the
 * browse item's icon URI in the system UI's own process, which cannot read
 * Golpo's private `file:` paths; this provider is not exported and opens a
 * file only for a URI Golpo granted ([share]).
 *
 * URIs: `content://<applicationId>.artwork/<dir>/<file>`, where `<dir>` is
 * `Covers` (stored covers) or `media` (the default artwork), both under the
 * app's files directory (the Flutter application support directory).
 */
class ArtworkProvider : ContentProvider() {
    override fun onCreate(): Boolean = true

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor? {
        if (mode != "r") throw SecurityException("Read only")
        val file = fileFor(requireNotNull(context), uri)
            ?: throw java.io.FileNotFoundException(uri.toString())
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    override fun getType(uri: Uri): String = "image/*"

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor? = null

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ): Int = 0

    companion object {
        private val DIRS = setOf("Covers", "media")
        private const val SYSTEM_UI = "com.android.systemui"

        private fun authority(context: Context) = "${context.packageName}.artwork"

        /** The file behind [uri], or null when it is not a served artwork file. */
        fun fileFor(context: Context, uri: Uri): File? {
            if (uri.authority != authority(context)) return null
            val segments = uri.pathSegments
            if (segments.size != 2 || segments[0] !in DIRS) return null
            val root = File(context.filesDir, segments[0]).canonicalFile
            val file = File(root, segments[1]).canonicalFile
            if (file.parentFile != root || !file.isFile) return null
            return file
        }

        /**
         * A content URI for the artwork file at [path] that the system UI may
         * read, or null when [path] is not a cover or the default artwork.
         */
        fun share(context: Context, path: String): Uri? {
            val file = File(path).canonicalFile
            val dir = file.parentFile ?: return null
            if (dir.name !in DIRS || dir.parentFile != context.filesDir.canonicalFile) return null
            if (!file.isFile) return null
            val uri = Uri.Builder()
                .scheme("content")
                .authority(authority(context))
                .appendPath(dir.name)
                .appendPath(file.name)
                .build()
            context.grantUriPermission(SYSTEM_UI, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            return uri
        }
    }
}
