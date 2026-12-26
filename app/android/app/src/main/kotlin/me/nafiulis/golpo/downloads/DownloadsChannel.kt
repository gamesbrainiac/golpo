package me.nafiulis.golpo.downloads

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkRequest
import androidx.work.workDataOf
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import me.nafiulis.golpo.channelReply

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
 *   ([TransferSpecStore]) for the entry's worker: the one it has, or new
 *   unique work `golpo-transfer:<entryId>` with a network constraint
 *   (unmetered when `unmeteredOnly`, else any connection). Errors:
 *   `invalid` (fixed reason text, never the value).
 * - `handOver({entryId, requests})`: the files behind the one started, each
 *   as in `start`, stored to follow it in order without the Dart side
 *   (task 3.46). All or none. Answers false when the entry takes none (it
 *   failed or was stopped meanwhile).
 * - `networkRule({entryId, unmeteredOnly})`: the setting changed; the work
 *   of the entry is replaced with the new constraint, its files stay.
 * - `pause({id})`: stops the whole entry of `id` and waits for it; every
 *   stored request of it is deleted, the part files stay.
 * - `cancel({id})`: the same, and the part files go too (the engine's own
 *   paths, never one from Dart).
 * - `recovered()`: called at launch. Stops what an earlier process left
 *   running or waiting (as `pause`), then answers the files that finished
 *   while nobody listened: `[{id, state: finished, bytes}]`
 *   ([TransferJournal]). Failed and broken off files are not listed; the
 *   reconciler resumes those from the part file.
 * - `acknowledge({id})`: a finished file is recorded and forgotten; any
 *   other id is stopped as by `pause`.
 * - `summary(map)`, `clearSummary()`: the queue-summary notification
 *   ([QueueSummary.fromChannel], [QueueNotifications]; task 3.27).
 * - `foregrounded()`: the app is in the foreground again (gives back the
 *   foreground time after the Android 15 `dataSync` limit, [ForegroundTimeLimit]).
 * - `takeQueueActions()`: the notification buttons tapped while no Dart
 *   side listened, `[{action, entryId?, ids}]`, once.
 *
 * Event channel `me.nafiulis.golpo/downloads/events`: maps
 * `{id, type: progress|restarted|completed|failed, ...}` ([TransferHub]).
 * Event channel `me.nafiulis.golpo/downloads/queue_events`: the queue
 * events of the notification ([QueueEventsHandler]).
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
                    "handOver" -> handOver(args ?: throw InvalidTransferSpec("arguments missing"))
                    "networkRule" -> networkRule(args)
                    "recovered" -> recovered()
                    "acknowledge" -> acknowledge(idOf(args))
                    "summary" -> summary(args)
                    "clearSummary" -> QueueNotifications.clear(context)
                    "foregrounded" -> QueueNotifications.foregrounded(context)
                    "takeQueueActions" -> QueueNotifications.takeActions(context)
                    else -> null
                }
                // Handlers that return nothing yield kotlin.Unit, which the codec cannot encode.
                val reply = channelReply(answer)
                main.post { result.success(reply) }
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

    private fun parse(args: Map<*, *>): TransferSpec =
        TransferSpec.parse(args, TransferWorker.stagingDirectory(context), DevHostExemptions.allowedIn(context))

    private fun start(args: Map<*, *>): Any? {
        val spec = parse(args)
        TransferHub.unsilence(spec.entryId)
        val added = TransferHub.gate.add(spec.entryId, started = true, spec.unmeteredOnly) {
            TransferSpecStore(context).save(spec)
        }
        TransferLog.i(
            "${spec.id}: start, host ${spec.url.host}, ${spec.expectedBytes} bytes, " +
                if (spec.unmeteredOnly) "unmetered only" else "any network",
        )
        if (added == EntryGate.Added.ENQUEUE) enqueue(spec.entryId, spec.unmeteredOnly)
        return null
    }

    private fun handOver(args: Map<*, *>): Boolean {
        val entryId = (args["entryId"] as? String)?.takeIf { TransferIds.isEntryId(it) }
            ?: throw InvalidTransferSpec("entryId missing")
        val specs = (args["requests"] as? List<*> ?: throw InvalidTransferSpec("requests missing"))
            .map { parse(it as? Map<*, *> ?: throw InvalidTransferSpec("bad request")) }
        if (specs.isEmpty() || specs.any { it.entryId != entryId || it.unmeteredOnly != specs[0].unmeteredOnly }) {
            throw InvalidTransferSpec("requests of more than one kind")
        }
        val store = TransferSpecStore(context)
        val added = TransferHub.gate.add(entryId, started = false, specs[0].unmeteredOnly) {
            try {
                for (s in specs) store.save(s)
            } catch (e: Exception) {
                for (s in specs) store.delete(s.id)
                throw e
            }
        }
        TransferLog.i(
            "$entryId: files ${specs.first().ordinal} to ${specs.last().ordinal} handed over" +
                if (added == EntryGate.Added.REFUSED) ", refused (the title was stopped)" else "",
        )
        if (added == EntryGate.Added.ENQUEUE) enqueue(entryId, specs[0].unmeteredOnly)
        return added != EntryGate.Added.REFUSED
    }

    private fun networkRule(args: Map<*, *>?): Any? {
        val entryId = (args?.get("entryId") as? String)?.takeIf { TransferIds.isEntryId(it) }
            ?: throw InvalidTransferSpec("entryId missing")
        val unmeteredOnly = args["unmeteredOnly"] as? Boolean ?: throw InvalidTransferSpec("unmeteredOnly missing")
        val store = TransferSpecStore(context)
        if (TransferHub.gate.ruleChanged(entryId, unmeteredOnly) { store.ordinals(entryId).isNotEmpty() }) {
            TransferLog.i("$entryId: network rule changed: ${if (unmeteredOnly) "unmetered only" else "any network"}")
            enqueue(entryId, unmeteredOnly)
        }
        return null
    }

    private fun enqueue(entryId: String, unmeteredOnly: Boolean) {
        val request = OneTimeWorkRequestBuilder<TransferWorker>()
            .setInputData(workDataOf(TransferWorker.KEY_ENTRY to entryId))
            .setConstraints(
                Constraints.Builder()
                    .setRequiredNetworkType(if (unmeteredOnly) NetworkType.UNMETERED else NetworkType.CONNECTED)
                    .build(),
            )
            // Without a foreground service Android stops the work every ten
            // minutes or so: it goes on soon, not after a growing wait.
            .setBackoffCriteria(BackoffPolicy.LINEAR, WorkRequest.MIN_BACKOFF_MILLIS, TimeUnit.MILLISECONDS)
            .addTag(TAG)
            .addTag(ENTRY_TAG_PREFIX + entryId)
            .build()
        try {
            work.enqueueUniqueWork(nameOf(entryId), ExistingWorkPolicy.REPLACE, request).result.get()
        } catch (e: Exception) {
            TransferHub.gate.notEnqueued(entryId)
            throw e
        }
    }

    private fun stop(id: String, deletePart: Boolean): Any? {
        stopTransfer(context, id, deletePart)
        return null
    }

    /** The Dart side's `summary` (task 3.27): shown at once. */
    private fun summary(args: Map<*, *>?): Any? {
        val summary = QueueSummary.fromChannel(args) ?: throw InvalidTransferSpec("bad summary")
        QueueNotifications.post(context, summary)
        return null
    }

    private fun recovered(): List<Map<String, Any?>> {
        val infos = work.getWorkInfosByTag(TAG).get(QUERY_TIMEOUT_S, TimeUnit.SECONDS)
        val left = infos.filterNot { it.state.isFinished }
            .mapNotNull { info -> info.tags.firstOrNull { it.startsWith(ENTRY_TAG_PREFIX) }?.removePrefix(ENTRY_TAG_PREFIX) }
            .filter { TransferIds.isEntryId(it) }
        // Stopped before anything is reported and measured, so no part file
        // grows and no file begins under the reconciliation. Also a request
        // with no work of its own any more goes here.
        val store = TransferSpecStore(context)
        for (entryId in (left + store.entries()).toSortedSet()) {
            stopTransfer(context, "$entryId/${store.ordinals(entryId).firstOrNull() ?: 0}", deletePart = false)
        }
        work.pruneWork().result.get()
        val journal = TransferWorker.journal(context)
        val staging = TransferWorker.stagingDirectory(context)
        val out = ArrayList<Map<String, Any?>>()
        for (id in journal.ids()) {
            val bytes = journal.bytesOf(id)
            val (entryId, ordinal) = splitId(id)!!
            if (bytes != null) {
                out.add(mapOf("id" to id, "state" to "finished", "bytes" to bytes))
            } else if (!staging.partFile(entryId, ordinal).isFile) {
                journal.forget(id)
            }
        }
        TransferLog.i("recovered: finished ${out.joinToString { "${it["id"]}" }.ifEmpty { "none" }}")
        return out
    }

    private fun acknowledge(id: String): Any? {
        val journal = TransferWorker.journal(context)
        if (journal.bytesOf(id) != null) journal.forget(id) else stop(id, deletePart = false)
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
        private const val ENTRY_TAG_PREFIX = "golpo-transfer-entry:"
        const val QUEUE_EVENTS = "me.nafiulis.golpo/downloads/queue_events"
        private val METHODS = setOf(
            "start", "handOver", "networkRule", "pause", "cancel", "recovered", "acknowledge",
            "summary", "clearSummary", "foregrounded", "takeQueueActions",
        )
        private const val QUERY_TIMEOUT_S = 10L

        fun nameOf(entryId: String): String = "golpo-transfer:$entryId"

        fun register(messenger: BinaryMessenger, context: Context) {
            val channel = DownloadsChannel(context.applicationContext)
            MethodChannel(messenger, CHANNEL).setMethodCallHandler(channel)
            EventChannel(messenger, EVENTS).setStreamHandler(channel)
            val queueEvents = QueueEventsHandler()
            EventChannel(messenger, QUEUE_EVENTS).setStreamHandler(queueEvents)
            synchronized(engines) { engines[messenger] = channel to queueEvents }
        }

        private val engines = HashMap<BinaryMessenger, Pair<DownloadsChannel, QueueEventsHandler>>()

        /**
         * The Flutter engine of [messenger] is gone. Its Dart side never
         * said so (a destroyed engine cancels no stream), so its listeners
         * are removed here; with the last one the notification is the
         * engine's own again.
         */
        fun unregister(messenger: BinaryMessenger, context: Context) {
            val (channel, queueEvents) = synchronized(engines) { engines.remove(messenger) } ?: return
            channel.onCancel(null)
            queueEvents.onCancel(null)
            if (!TransferHub.queueAttached) QueueNotifications.appGone(context.applicationContext)
        }
    }
}

/**
 * The queue event channel (task 3.27): `{type: queueAction, action:
 * pause|resume|confirmCancel, entryId?}` from the notification's buttons and
 * `{type: timeLimit, id}` when Android ended the foreground time. Separate
 * from the transfer events, whose single listener is the transfer engine.
 */
private class QueueEventsHandler : EventChannel.StreamHandler {
    private var sink: ((Map<String, Any?>) -> Unit)? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink?.let(TransferHub::removeQueueSink)
        val s: (Map<String, Any?>) -> Unit = { events.success(it) }
        sink = s
        TransferHub.addQueueSink(s)
    }

    override fun onCancel(arguments: Any?) {
        sink?.let(TransferHub::removeQueueSink)
        sink = null
    }
}

private const val STOP_WAIT_MS = 10_000L
private const val STOP_POLL_MS = 20L

/** Waits (at most [STOP_WAIT_MS]) until no worker of [entryId] runs in this process. */
private fun waitEntryStopped(entryId: String) {
    val deadline = System.currentTimeMillis() + STOP_WAIT_MS
    while (TransferHub.isRunning(entryId) && System.currentTimeMillis() < deadline) {
        Thread.sleep(STOP_POLL_MS)
    }
}

/**
 * Pause (part files kept) or cancel (part files deleted) of the entry of
 * transfer [id], with every file handed over for it: the channel's
 * `pause`/`cancel` and the notification's Pause without the app share it.
 * Blocks; never call it on the main thread.
 */
internal fun stopTransfer(context: Context, id: String, deletePart: Boolean) {
    TransferLog.i("$id: ${if (deletePart) "cancel" else "stop"} requested")
    val entryId = splitId(id)!!.first
    val store = TransferSpecStore(context)
    val staging = TransferWorker.stagingDirectory(context)
    val journal = TransferWorker.journal(context)
    TransferHub.silence(entryId)
    TransferHub.gate.stop(entryId)
    // The requests go first: if the process dies in here, the work that is
    // run again finds nothing to do. Again after the worker has stopped,
    // with the part files it may have been writing.
    val ordinals = store.ordinals(entryId)
    forgetStopped(store, staging, id, deletePart = false, journal = journal)
    WorkManager.getInstance(context).cancelUniqueWork(DownloadsChannel.nameOf(entryId)).result.get()
    waitEntryStopped(entryId)
    forgetStopped(store, staging, id, deletePart, journal)
    if (deletePart) for (o in ordinals) staging.partFile(entryId, o).delete()
}
