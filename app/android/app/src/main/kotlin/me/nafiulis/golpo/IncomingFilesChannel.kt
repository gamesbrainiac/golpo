package me.nafiulis.golpo

import android.content.Intent
import android.net.Uri
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Collections
import java.util.WeakHashMap

/**
 * Hands the files other apps share with Golpo, or open with it, to Dart
 * (task 2.13, add-library design L9). The activity owns it: it is created
 * while [MainActivity] is attached to an engine and sees the launching intent
 * (cold start) and every later one (`onNewIntent`).
 *
 * Channel `me.nafiulis.golpo/incoming_files`:
 * - Dart calls `takeInitial()`: the files that arrived before Dart listened,
 *   as a list of `{uri, mimeType}`; from then on they are pushed;
 * - Kotlin calls `incoming(list)`: files that arrive while Dart listens.
 *
 * Only `content:` URIs of `ACTION_VIEW`, `ACTION_SEND` and
 * `ACTION_SEND_MULTIPLE` are passed on (never a `file:` path). Nothing is
 * read here: the bytes are read by Dart through the documents channel's
 * descriptor reader and copied once into Golpo's storage, and the temporary
 * read permission the sender granted is never persisted. No storage
 * permission is involved.
 */
class IncomingFilesChannel private constructor(private val channel: MethodChannel) {
    private val pending = ArrayList<Map<String, Any?>>()
    private var listening = false

    /** Takes the files [intent] carries; it is consumed so it is handled once. */
    fun accept(intent: Intent?) {
        val files = parse(intent)
        if (files.isEmpty()) return
        // A restored or re-delivered intent must not import twice.
        intent?.apply {
            action = null
            data = null
            clipData = null
            removeExtra(Intent.EXTRA_STREAM)
        }
        if (listening) {
            channel.invokeMethod("incoming", files)
        } else {
            pending.addAll(files)
        }
    }

    private fun takeInitial(): List<Map<String, Any?>> {
        listening = true
        synchronized(known) { known.add(messenger) }
        val out = ArrayList(pending)
        pending.clear()
        return out
    }

    private lateinit var messenger: BinaryMessenger

    fun detach() {
        channel.setMethodCallHandler(null)
    }

    companion object {
        const val CHANNEL = "me.nafiulis.golpo/incoming_files"

        /** Engines whose Dart side already called `takeInitial`. */
        private val known: MutableSet<BinaryMessenger> =
            Collections.newSetFromMap(WeakHashMap<BinaryMessenger, Boolean>())

        fun register(messenger: BinaryMessenger): IncomingFilesChannel {
            val channel = MethodChannel(messenger, CHANNEL)
            val incoming = IncomingFilesChannel(channel)
            incoming.messenger = messenger
            incoming.listening = synchronized(known) { messenger in known }
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeInitial" -> result.success(incoming.takeInitial())
                    else -> result.notImplemented()
                }
            }
            return incoming
        }

        /** The `{uri, mimeType}` of every shared or opened `content:` URI of [intent]. */
        fun parse(intent: Intent?): List<Map<String, Any?>> {
            if (intent == null) return emptyList()
            if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return emptyList()
            val uris = ArrayList<Uri>()
            when (intent.action) {
                Intent.ACTION_VIEW -> intent.data?.let { uris.add(it) }
                Intent.ACTION_SEND -> streamExtra(intent)?.let { uris.add(it) }
                Intent.ACTION_SEND_MULTIPLE -> uris.addAll(streamExtras(intent))
                else -> return emptyList()
            }
            if (uris.isEmpty()) {
                val clip = intent.clipData
                if (clip != null) {
                    for (i in 0 until clip.itemCount) clip.getItemAt(i).uri?.let { uris.add(it) }
                }
            }
            return uris
                .filter { it.scheme == "content" }
                .distinct()
                .map { mapOf("uri" to it.toString(), "mimeType" to intent.type) }
        }

        @Suppress("DEPRECATION")
        private fun streamExtra(intent: Intent): Uri? =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }

        @Suppress("DEPRECATION")
        private fun streamExtras(intent: Intent): List<Uri> =
            (
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                }
                ) ?: emptyList()
    }
}
