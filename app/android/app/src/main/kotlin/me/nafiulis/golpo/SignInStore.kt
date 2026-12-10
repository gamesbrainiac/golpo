package me.nafiulis.golpo

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.WebStorage
import android.webkit.WebView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The sign-in web view's data store (add-plugin-runtime design D7, task
 * 4.8). Channel `me.nafiulis.golpo/sign_in_store`:
 *
 * - `wipe`: removes every cookie, all web storage (local and session
 *   storage, IndexedDB, Web SQL) and the HTTP cache of the app's WebView
 *   data directory, then flushes; answers `true`. The app has no other
 *   WebView, so this store belongs to the sign-in sheet alone.
 * - `cookies` (`url`): the cookies WebView would send to `url` now, as
 *   `{name, value}` maps. `CookieManager.getCookie` includes `HttpOnly`
 *   cookies; Android does not report their attributes.
 *
 * Nothing here logs a URL or a cookie value.
 */
class SignInStore private constructor(private val context: Context) :
    MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "wipe" -> wipe(result)
            "cookies" -> cookies(call.argument<String>("url"), result)
            else -> result.notImplemented()
        }
    }

    private fun wipe(result: MethodChannel.Result) {
        WebStorage.getInstance().deleteAllData()
        // The HTTP cache is shared by every WebView of the app; any instance
        // clears it (the channel is called on the main thread).
        WebView(context).apply {
            clearCache(true)
            destroy()
        }
        val cookies = CookieManager.getInstance()
        cookies.removeAllCookies { _ ->
            cookies.removeSessionCookies { _ ->
                cookies.flush()
                main.post { result.success(true) }
            }
        }
    }

    private fun cookies(url: String?, result: MethodChannel.Result) {
        if (url == null || !(url.startsWith("https://") || url.startsWith("http://"))) {
            result.success(emptyList<Map<String, Any>>())
            return
        }
        val header = CookieManager.getInstance().getCookie(url)
        if (header.isNullOrEmpty()) {
            result.success(emptyList<Map<String, Any>>())
            return
        }
        val out = ArrayList<Map<String, Any>>()
        for (part in header.split(";")) {
            val pair = part.trim()
            val eq = pair.indexOf('=')
            if (eq <= 0) continue
            // Split at the first '=' only: values may contain '=' (base64).
            out.add(mapOf("name" to pair.substring(0, eq), "value" to pair.substring(eq + 1)))
        }
        result.success(out)
    }

    companion object {
        private const val CHANNEL = "me.nafiulis.golpo/sign_in_store"

        fun register(messenger: BinaryMessenger, context: Context) {
            MethodChannel(messenger, CHANNEL)
                .setMethodCallHandler(SignInStore(context.applicationContext))
        }
    }
}
