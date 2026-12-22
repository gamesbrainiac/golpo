package me.nafiulis.golpo

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Free space for downloads and companion texts (task 3.39 of
 * add-search-and-downloads). Channel `me.nafiulis.golpo/free_space`:
 *
 * - `freeBytes(path)`: the bytes this app can still write under `path`, a
 *   64-bit integer. `path` must lie inside the app's own storage (its data
 *   folder or its external files folders); any other path is the error
 *   `outside`. Failures are the error `other`.
 *
 * It uses `StatFs.availableBytes`, the conservative figure: it is what a
 * plain write can use now, and does not count cache the system might evict
 * (`StorageManager.getAllocatableBytes` would, and a download must not
 * rely on that). Runs on a background executor, answers on the main
 * thread, and needs no activity: [GolpoApplication] registers it on every
 * engine.
 */
class FreeSpaceChannel private constructor(private val context: Context) :
    MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "freeBytes") {
            result.notImplemented()
            return
        }
        val path = call.argument<String>("path")
        executor.execute {
            try {
                if (path == null) throw IllegalArgumentException("path missing")
                val dir = File(path).canonicalFile
                if (!insideOwnStorage(dir)) {
                    main.post { result.error("outside", "Not inside the app's storage", null) }
                    return@execute
                }
                // The folder may not exist yet: measure its nearest parent.
                var probe: File? = dir
                while (probe != null && !probe.exists()) probe = probe.parentFile
                val bytes = StatFs((probe ?: dir).path).availableBytes
                main.post { result.success(bytes) }
            } catch (e: Exception) {
                main.post { result.error("other", e.message, null) }
            }
        }
    }

    private fun insideOwnStorage(dir: File): Boolean {
        val roots = mutableListOf<File?>(context.dataDir)
        roots.addAll(context.getExternalFilesDirs(null))
        return roots.filterNotNull().any {
            val root = it.canonicalFile
            dir == root || dir.path.startsWith(root.path + File.separator)
        }
    }

    companion object {
        private const val CHANNEL = "me.nafiulis.golpo/free_space"

        fun register(messenger: BinaryMessenger, context: Context) {
            MethodChannel(messenger, CHANNEL).setMethodCallHandler(FreeSpaceChannel(context))
        }
    }
}
