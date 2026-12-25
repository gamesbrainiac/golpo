package me.nafiulis.golpo.downloads

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.work.CoroutineWorker
import androidx.work.Data
import androidx.work.ForegroundInfo
import androidx.work.WorkerParameters
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArraySet

/**
 * The in-process meeting point of the workers and the Flutter engines:
 * events go to every listening engine (on the main thread); ids Dart
 * paused or cancelled are silenced, so no event of a stopped transfer
 * reaches Dart (the `TransferEngine` contract: "No event follows"); and
 * one transfer id runs at most once at a time in this process ([exclusive]),
 * so a replaced work item can never write the part file while its
 * successor does.
 */
object TransferHub {
    private val main = Handler(Looper.getMainLooper())
    private val sinks = CopyOnWriteArraySet<(Map<String, Any?>) -> Unit>()
    private val silenced: MutableSet<String> = ConcurrentHashMap.newKeySet()
    private val locks = ConcurrentHashMap<String, Mutex>()
    private val running: MutableSet<String> = ConcurrentHashMap.newKeySet()

    fun addSink(sink: (Map<String, Any?>) -> Unit) {
        sinks.add(sink)
    }

    fun removeSink(sink: (Map<String, Any?>) -> Unit) {
        sinks.remove(sink)
    }

    fun silence(id: String) {
        silenced.add(id)
    }

    fun unsilence(id: String) {
        silenced.remove(id)
    }

    fun isRunning(id: String): Boolean = running.contains(id)

    suspend fun <T> exclusive(id: String, block: suspend () -> T): T {
        val lock = locks.getOrPut(id) { Mutex() }
        return lock.withLock {
            // Stopped while waiting for the lock: never start.
            kotlin.coroutines.coroutineContext.ensureActive()
            running.add(id)
            try {
                block()
            } finally {
                running.remove(id)
            }
        }
    }

    fun emit(id: String, event: NativeEvent) {
        if (silenced.contains(id)) return
        val map = eventMap(id, event)
        main.post {
            if (!silenced.contains(id)) for (s in sinks) s(map)
        }
    }

    // ---- The queue-summary notification (task 3.27) ----

    private val queueSinks = CopyOnWriteArraySet<(Map<String, Any?>) -> Unit>()
    private val progress = ConcurrentHashMap<String, RunningTransfer>()
    private val keptActions = java.util.concurrent.CopyOnWriteArrayList<Map<String, Any?>>()

    fun addQueueSink(sink: (Map<String, Any?>) -> Unit) {
        queueSinks.add(sink)
    }

    fun removeQueueSink(sink: (Map<String, Any?>) -> Unit) {
        queueSinks.remove(sink)
    }

    /** A Dart side listens to the queue events now. */
    val queueAttached: Boolean get() = queueSinks.isNotEmpty()

    /** Sends a queue event (`{type: queueAction|timeLimit, ...}`) to every listening Dart side. */
    fun emitQueue(event: Map<String, Any?>) {
        main.post { for (s in queueSinks) s(event) }
    }

    /** Keeps a queue action until the Dart side takes it. */
    fun keepQueueAction(action: Map<String, Any?>) {
        if (keptActions.size < MAX_KEPT_ACTIONS) keptActions.add(action)
    }

    /** The kept queue actions, oldest first; forgotten once taken. */
    fun takeQueueActions(): List<Map<String, Any?>> {
        val out = ArrayList(keptActions)
        keptActions.removeAll(out.toSet())
        return out
    }

    /** What the notification may read of a running transfer: title and bytes. */
    fun noteProgress(transfer: RunningTransfer) {
        progress[transfer.id] = transfer
    }

    fun forgetProgress(id: String) {
        progress.remove(id)
    }

    /** The running transfers, ids in order (the fallback summary's source). */
    fun runningTransfers(): List<RunningTransfer> =
        progress.values.filter { running.contains(it.id) }.sortedBy { it.id }

    fun runningIds(): List<String> = running.toList().sorted()

    private const val MAX_KEPT_ACTIONS = 16

    fun eventMap(id: String, event: NativeEvent): Map<String, Any?> = when (event) {
        is NativeEvent.Progress -> mapOf(
            "id" to id,
            "type" to "progress",
            "bytesDone" to event.bytesDone,
            "etag" to event.etag,
            "lastModified" to event.lastModified,
        )
        NativeEvent.Restarted -> mapOf("id" to id, "type" to "restarted")
        is NativeEvent.Completed -> mapOf("id" to id, "type" to "completed", "bytes" to event.bytes)
        is NativeEvent.Failed -> mapOf(
            "id" to id,
            "type" to "failed",
            "kind" to event.kind.name,
            "detail" to event.detail,
        )
    }
}

/** What [runStored] found. */
internal sealed interface StoredRun {
    /** No readable stored request (its file, if any, is deleted). */
    object Missing : StoredRun

    class Ended(val event: NativeEvent) : StoredRun
}

/**
 * Runs the stored request of [id] with [run] and ends its life in the
 * store (design D9 of add-librivox-debrid: a TorBox link carries the
 * listener's key, so the request is deleted the moment its transfer ends):
 * after a completion, after a failure of any kind, after an unexpected
 * exception, and when the file cannot be read. Only a stop by the system
 * (cancellation) keeps it: WorkManager runs the work again and resumes.
 */
internal suspend fun runStored(
    id: String,
    store: TransferSpecStore,
    staging: StagingDirectory,
    around: suspend (TransferSpec, suspend () -> StoredRun) -> StoredRun = { _, body -> body() },
    run: suspend (TransferSpec) -> NativeEvent,
): StoredRun {
    val spec = store.load(id, staging)
    if (spec == null) {
        store.delete(id)
        return StoredRun.Missing
    }
    // [around] is the worker's per-id lock: the delete happens inside it, so
    // a restart of the same id (which waits for the lock to be free) saves
    // its new request only after this one is gone, never before.
    return around(spec) {
        val event = try {
            run(spec)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            store.delete(id)
            throw e
        }
        // The request (with its headers) is not needed any more.
        store.delete(id)
        StoredRun.Ended(event)
    }
}

/**
 * Pause and cancel (the channel's `stop`): the stored request is deleted
 * either way; the part file only on cancel.
 */
internal fun forgetStopped(store: TransferSpecStore, staging: StagingDirectory, id: String, deletePart: Boolean) {
    store.delete(id)
    if (deletePart) {
        val (entryId, ordinal) = splitId(id)!!
        staging.partFile(entryId, ordinal).delete()
    }
}

/**
 * One file's transfer as WorkManager work (design D13): a [CoroutineWorker]
 * promoted to a foreground service of type `dataSync` with a progress
 * notification, running [RangeTransfer] with [HopPolicy] over the system
 * resolver and [PinnedTlsTransport]. Input data is the transfer id only;
 * the request comes from [TransferSpecStore] and is validated again.
 *
 * Results: always `success` with output `outcome` = `completed` (with
 * `bytes`) or `failed` (with `kind`, `detail`), so the outcome survives the
 * process for the restart reconciliation; `failure` only when the stored
 * request is missing or invalid. A stop by the system (constraint lost,
 * quota, process death) cancels the coroutine; WorkManager runs the work
 * again later and it resumes from the part file.
 */
class TransferWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    private var notifiedAt = 0L
    private var title = ""

    override suspend fun doWork(): Result {
        val id = inputData.getString(KEY_ID) ?: return Result.failure()
        TransferLog.i("$id: worker started (attempt ${runAttemptCount + 1})")
        try {
            return work(id)
        } catch (e: CancellationException) {
            TransferLog.i("$id: worker stopped (${stopReasonText()})")
            // The request and part file stay (runStored keeps them on a
            // cancellation); on the foreground time limit Dart is told too.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                QueueNotifications.stopHandler(applicationContext).onStopped(id, stopReason)
            }
            throw e
        } catch (e: Throwable) {
            // Never a silent end: Dart hears an engine failure, not a
            // network one, and the log names the exception class.
            TransferLog.i("$id: engine error ${TransferLog.describe(e)}")
            val event = NativeEvent.Failed(FailureKind.unknown, "engine error (${e.javaClass.simpleName})")
            TransferHub.emit(id, event)
            TransferSpecStore(applicationContext).delete(id)
            return Result.success(failedData(event.kind, event.detail))
        } finally {
            TransferHub.forgetProgress(id)
        }
    }

    private fun stopReasonText(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) "reason $stopReason" else "stopped"

    private suspend fun work(id: String): Result {
        val staging = stagingDirectory(applicationContext)
        val store = TransferSpecStore(applicationContext)
        val run = runStored(
            id,
            store,
            staging,
            around = { spec, body ->
                title = spec.title
                TransferHub.noteProgress(RunningTransfer(id, spec.title, 0, spec.expectedBytes))
                promote()
                TransferHub.exclusive(id, body)
            },
        ) { spec ->
            RangeTransfer(
                spec,
                HopPolicy(SystemHostResolver),
                PinnedTlsTransport,
                emit = { event ->
                    TransferHub.emit(id, event)
                    if (event is NativeEvent.Progress) progress(spec, event.bytesDone)
                },
                log = TransferLog::i,
            ).run()
        }
        if (run !is StoredRun.Ended) {
            val event = NativeEvent.Failed(FailureKind.unknown, "transfer details missing or unreadable")
            TransferLog.i("$id: failed: ${event.detail}")
            TransferHub.emit(id, event)
            return Result.success(failedData(event.kind, event.detail))
        }
        val result = when (val event = run.event) {
            is NativeEvent.Completed -> Result.success(
                Data.Builder().putString(KEY_OUTCOME, OUTCOME_COMPLETED).putLong(KEY_BYTES, event.bytes).build(),
            )
            is NativeEvent.Failed -> Result.success(failedData(event.kind, event.detail))
            else -> Result.success(failedData(FailureKind.unknown, "transfer ended without a result"))
        }
        TransferLog.i("$id: worker done")
        return result
    }

    override suspend fun getForegroundInfo(): ForegroundInfo =
        QueueNotifications.foregroundInfo(applicationContext, title)

    /**
     * Notes the bytes for the summary and, at most once a
     * [NOTIFICATION_INTERVAL_MS], refreshes the notification: the Dart
     * side's summary when it sends one (it updates the notification itself,
     * so nothing is done here), the engine's own otherwise.
     */
    private fun progress(spec: TransferSpec, bytes: Long) {
        val id = inputData.getString(KEY_ID) ?: return
        TransferHub.noteProgress(RunningTransfer(id, spec.title, bytes, spec.expectedBytes))
        val now = System.currentTimeMillis()
        if (now - notifiedAt < NOTIFICATION_INTERVAL_MS) return
        notifiedAt = now
        QueueNotifications.refreshFallback(applicationContext)
    }

    private suspend fun promote() {
        val id = inputData.getString(KEY_ID)
        // After the Android 15 dataSync time limit no second foreground
        // service may start until the app is opened: run as plain work.
        if (!QueueNotifications.timeLimit(applicationContext).mayPromote()) {
            TransferLog.i("$id: no foreground service: time limit used up until the app is opened")
            return
        }
        try {
            setForeground(QueueNotifications.foregroundInfo(applicationContext, title))
            TransferLog.i("${inputData.getString(KEY_ID)}: foreground service started")
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Android 12 and later refuse to start a foreground service from
            // the background (ForegroundServiceStartNotAllowedException is
            // an IllegalStateException), and a missing permission is a
            // SecurityException: the transfer runs as plain work either way.
            TransferLog.i("${inputData.getString(KEY_ID)}: no foreground service: ${TransferLog.describe(e)}")
        }
    }

    companion object {
        const val KEY_ID = "id"
        const val KEY_OUTCOME = "outcome"
        const val KEY_BYTES = "bytes"
        const val KEY_KIND = "kind"
        const val KEY_DETAIL = "detail"
        const val OUTCOME_COMPLETED = "completed"
        const val OUTCOME_FAILED = "failed"
        private const val NOTIFICATION_INTERVAL_MS = 1_000L

        fun failedData(kind: FailureKind, detail: String): Data =
            Data.Builder().putString(KEY_OUTCOME, OUTCOME_FAILED).putString(KEY_KIND, kind.name)
                .putString(KEY_DETAIL, detail).build()

        /** `<filesDir>/Downloads`: path_provider's support directory plus `downloadsDirectoryName`. */
        fun stagingDirectory(context: Context): StagingDirectory =
            StagingDirectory(File(context.filesDir, "Downloads"))
    }
}
