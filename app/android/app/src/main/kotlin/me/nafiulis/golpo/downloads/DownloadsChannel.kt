package me.nafiulis.golpo.downloads

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkInfo
import androidx.work.WorkManager
import androidx.work.workDataOf
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * The Android transfer engine's channels (add-search-and-downloads task
 * 3.16), answered on every Flutter engine (no activity needed;
 * [me.nafiulis.golpo.GolpoApplication] registers it).
 *
 * Method channel `me.nafiulis.golpo/downloads`:
 * - `start(map)`: validates the request ([TransferSpec.parse]: the part
 *   file must be the engine's own path for the entry and ordinal, headers
 *   and validators as the plugin contract allows, sizes within the limits,
 *   the allowlist in normal form), stores it encrypted
 *   ([TransferSpecStore]) and enqueues unique work `golpo-transfer:<id>`
 *   with a network constraint (unmetered when `unmeteredOnly`, else any
 *   connection). Errors: `invalid` (fixed reason text, never the value).
 * - `pause({id})`: stops the work and waits for it; the part file stays.
 * - `cancel({id})`: stops the work, waits, deletes the part file (the
 *   engine's own path for the id, never one from Dart).
 * - `recovered()`: transfers WorkManager holds from an earlier process:
 *   `[{id, state: running|finished, bytes?}]` (finished = completed while
 *   the app was not there; failed or cancelled work is not listed, the
 *   reconciler resumes those from the part file).
 * - `acknowledge({id})`: stops the work if it runs (part file kept),
 *   forgets its request and prunes finished work.
 *
 * Event channel `me.nafiulis.golpo/downloads/events`: maps
 * `{id, type: progress|restarted|completed|failed, ...}` ([TransferHub]).
 */
class DownloadsChannel private constructor(private val context: Context) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private val main = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "golpo-downloads-channel").apply { isDaemon = true }
    }
    private var sink: ((Map<String, Any?>) -> Unit)? = null

    private val work: WorkManager get() = WorkManager.getInstance(context)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val method = call.method
        if (method !in METHODS) {
            result.notImplemented()
            return
        }
        val args = call.arguments as? Map<*, *>
        executor.execute {
            try {
                val answer: Any? = when (method) {
                    "start" -> start(args ?: throw InvalidTransferSpec("arguments missing"))
                    "pause" -> stop(idOf(args), deletePart = false)
                    "cancel" -> stop(idOf(args), deletePart = true)
                    "recovered" -> recovered()
                    "acknowledge" -> acknowledge(idOf(args))
                    else -> null
                }
                main.post { result.success(answer) }
            } catch (e: InvalidTransferSpec) {
                // The message is fixed text, never a value from the request.
                TransferLog.i("$method ${idText(args)}: refused, ${e.message}")
                main.post { result.error("invalid", e.message, null) }
            } catch (e: Exception) {
                TransferLog.i("$method ${idText(args)}: failed, ${TransferLog.describe(e)}")
                main.post { result.error("failed", e.javaClass.simpleName, null) }
            }
        }
    }

    private fun idText(args: Map<*, *>?): String =
        (args?.get("id") as? String)?.takeIf { splitId(it) != null } ?: "(no valid id)"

    private fun idOf(args: Map<*, *>?): String {
        val id = args?.get("id") as? String ?: throw InvalidTransferSpec("id missing")
        splitId(id) ?: throw InvalidTransferSpec("bad transfer id")
        return id
    }

    private fun start(args: Map<*, *>): Any? {
        val staging = TransferWorker.stagingDirectory(context)
        val spec = TransferSpec.parse(args, staging)
        // A work item of this id still stopping in this process is waited
        // for first, so two workers never append to one part file.
        waitStopped(spec.id)
        TransferSpecStore(context).save(spec)
        TransferHub.unsilence(spec.id)
        val request = OneTimeWorkRequestBuilder<TransferWorker>()
            .setInputData(workDataOf(TransferWorker.KEY_ID to spec.id))
            .setConstraints(
                Constraints.Builder()
                    .setRequiredNetworkType(if (spec.unmeteredOnly) NetworkType.UNMETERED else NetworkType.CONNECTED)
                    .build(),
            )
            .addTag(TAG)
            .addTag(ID_TAG_PREFIX + spec.id)
            .build()
        work.enqueueUniqueWork(nameOf(spec.id), ExistingWorkPolicy.REPLACE, request).result.get()
        TransferLog.i(
            "${spec.id}: enqueued, host ${spec.url.host}, ${spec.expectedBytes} bytes, " +
                if (spec.unmeteredOnly) "unmetered only" else "any network",
        )
        return null
    }

    private fun stop(id: String, deletePart: Boolean): Any? {
        TransferLog.i("$id: ${if (deletePart) "cancel" else "stop"} requested")
        TransferHub.silence(id)
        work.cancelUniqueWork(nameOf(id)).result.get()
        waitStopped(id)
        TransferSpecStore(context).delete(id)
        if (deletePart) {
            val (entryId, ordinal) = splitId(id)!!
            TransferWorker.stagingDirectory(context).partFile(entryId, ordinal).delete()
        }
        return null
    }

    private fun waitStopped(id: String) {
        val deadline = System.currentTimeMillis() + STOP_WAIT_MS
        while (TransferHub.isRunning(id) && System.currentTimeMillis() < deadline) {
            Thread.sleep(STOP_POLL_MS)
        }
    }

    private fun recovered(): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        for (info in work.getWorkInfosByTag(TAG).get(QUERY_TIMEOUT_S, TimeUnit.SECONDS)) {
            val id = info.tags.firstOrNull { it.startsWith(ID_TAG_PREFIX) }?.removePrefix(ID_TAG_PREFIX) ?: continue
            if (splitId(id) == null) continue
            when (info.state) {
                WorkInfo.State.ENQUEUED, WorkInfo.State.RUNNING, WorkInfo.State.BLOCKED ->
                    out.add(mapOf("id" to id, "state" to "running"))
                WorkInfo.State.SUCCEEDED ->
                    if (info.outputData.getString(TransferWorker.KEY_OUTCOME) == TransferWorker.OUTCOME_COMPLETED) {
                        out.add(
                            mapOf(
                                "id" to id,
                                "state" to "finished",
                                "bytes" to info.outputData.getLong(TransferWorker.KEY_BYTES, -1),
                            ),
                        )
                    }
                else -> {}
            }
        }
        TransferLog.i("recovered: ${out.joinToString { "${it["id"]} ${it["state"]}" }.ifEmpty { "none" }}")
        return out
    }

    private fun acknowledge(id: String): Any? {
        stop(id, deletePart = false)
        work.pruneWork().result.get()
        return null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink?.let(TransferHub::removeSink)
        val s: (Map<String, Any?>) -> Unit = { events.success(it) }
        sink = s
        TransferHub.addSink(s)
    }

    override fun onCancel(arguments: Any?) {
        sink?.let(TransferHub::removeSink)
        sink = null
    }

    companion object {
        const val CHANNEL = "me.nafiulis.golpo/downloads"
        const val EVENTS = "me.nafiulis.golpo/downloads/events"
        const val TAG = "golpo-transfer"
        private const val ID_TAG_PREFIX = "golpo-transfer-id:"
        private val METHODS = setOf("start", "pause", "cancel", "recovered", "acknowledge")
        private const val STOP_WAIT_MS = 10_000L
        private const val STOP_POLL_MS = 20L
        private const val QUERY_TIMEOUT_S = 10L

        fun nameOf(id: String): String = "golpo-transfer:$id"

        fun register(messenger: BinaryMessenger, context: Context) {
            val channel = DownloadsChannel(context.applicationContext)
            MethodChannel(messenger, CHANNEL).setMethodCallHandler(channel)
            EventChannel(messenger, EVENTS).setStreamHandler(channel)
        }
    }
}
