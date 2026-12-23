package me.nafiulis.golpo.downloads

import android.util.Log

/**
 * The transfer engine's log, tag `GolpoTransfer` (`adb logcat -s GolpoTransfer`).
 * Every state change and failure leaves one line naming the transfer id
 * (`<entryId>/<ordinal>`, host-generated), host names and exception
 * classes. Never a path, a query string, a header or a token: messages of
 * exceptions go through [clean] first.
 */
object TransferLog {
    const val TAG = "GolpoTransfer"

    /** Replaced in JVM unit tests (android.util.Log is a stub there). */
    @Volatile
    var sink: (String) -> Unit = { line ->
        try {
            Log.i(TAG, line)
        } catch (e: RuntimeException) {
            // No Android logger (JVM unit test).
        }
    }

    fun i(line: String) = sink(line)

    /** `Class: message` with anything path-, query- or credential-like removed. */
    fun describe(e: Throwable): String {
        val message = clean(e.message)
        return if (message.isEmpty()) e.javaClass.simpleName else "${e.javaClass.simpleName}: $message"
    }

    private val pathLike = Regex("(?:[A-Za-z][A-Za-z0-9+.-]*://)?[^\\s]*/[^\\s]*")
    private val queryLike = Regex("[?&#][^\\s]*")
    private val secretLike =
        Regex("(?i)(bearer|basic|token|key|auth\\w*|cookie|sig\\w*)(?:\\s*[=:]\\s*|\\s+)(?:bearer\\s+|basic\\s+)?\\S+")

    fun clean(text: String?): String {
        if (text.isNullOrBlank()) return ""
        return text
            .replace(pathLike, "<path>")
            .replace(queryLike, "")
            .replace(secretLike, "$1 <hidden>")
            .take(200)
    }
}
