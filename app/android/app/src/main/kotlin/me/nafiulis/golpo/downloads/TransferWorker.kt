package me.nafiulis.golpo.downloads

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.os.SystemClock
import androidx.work.CoroutineWorker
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
 * paused or cancelled are silenced (by entry: an entry stops as a whole),
 * so no event of a stopped transfer reaches Dart (the `TransferEngine`
 * contract: "No event follows"); and one entry runs at most once at a time
 * in this process ([exclusive]), so a replaced work item can never write a
 * part file while its successor does.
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

    /** A Dart side listens to the transfer events now. */
    val attached: Boolean get() = sinks.isNotEmpty()

    /** Who takes a stored request ([EntryGate]); one for the process. */
    val gate = EntryGate()

    fun silence(entryId: String) {
        silenced.add(entryId)
    }

    fun unsilence(entryId: String) {
        silenced.remove(entryId)
    }

    private fun isSilenced(id: String) = silenced.contains(id.substringBefore('/'))

    fun isRunning(entryId: String): Boolean = running.contains(entryId)

    suspend fun <T> exclusive(entryId: String, block: suspend () -> T): T {
        val lock = locks.getOrPut(entryId) { Mutex() }
        return lock.withLock {
            // Stopped while waiting for the lock: never start.
            kotlin.coroutines.coroutineContext.ensureActive()
            running.add(entryId)
            try {
                block()
            } finally {
                progress.remove(entryId)
                running.remove(entryId)
            }
        }
    }

    fun emit(id: String, event: NativeEvent) {
        if (isSilenced(id)) return
        val map = eventMap(id, event)
        main.post {
            if (!isSilenced(id)) for (s in sinks) s(map)
        }
    }

    // ---- The queue-summary notification (task 3.27) ----

    private val queueSinks = CopyOnWriteArraySet<(Map<String, Any?>) -> Unit>()
    private val progress = ConcurrentHashMap<String, RunningTransfer>()

    /** Entries whose worker holds the foreground service. */
    private val foreground: MutableSet<String> = ConcurrentHashMap.newKeySet()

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

    /**
     * What the notification may read of a running entry: its title and
     * bytes, under the id of the file it is at.
     */
    fun noteProgress(transfer: RunningTransfer) {
        progress[transfer.id.substringBefore('/')] = transfer
    }

    fun forgetProgress(entryId: String) {
        progress.remove(entryId)
    }

    /** The running transfers, ids in order (the fallback summary's source). */
    fun runningTransfers(): List<RunningTransfer> =
        progress.filterKeys { running.contains(it) }.values.sortedBy { it.id }

    /** The entries a worker of this process runs. */
    fun runningEntries(): List<String> = running.toList().sorted()

    fun noteForeground(entryId: String, held: Boolean) {
        if (held) foreground.add(entryId) else foreground.remove(entryId)
    }

    /** A foreground service of a transfer is up. */
    val foregroundHeld: Boolean get() = foreground.isNotEmpty()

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
 * (cancellation) keeps it, and an end [keep] says to try again (a network
 * failure without the app): WorkManager runs the work again and resumes.
 */
internal suspend fun runStored(
    id: String,
    store: TransferSpecStore,
    staging: StagingDirectory,
    around: suspend (TransferSpec, suspend () -> StoredRun) -> StoredRun = { _, body -> body() },
    keep: (TransferSpec, NativeEvent) -> Boolean = { _, _ -> false },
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
        if (!keep(spec, event)) store.delete(id)
        StoredRun.Ended(event)
    }
}

/**
 * Pause and cancel (the channel's `stop`) of the entry of [id]: every stored
 * request of it is deleted either way, the running file's and those handed
 * over behind it (design D9 of add-librivox-debrid); the part files of all
 * of them, and what was remembered of the entry, only on cancel (how often
 * it was tried again without the app goes either way).
 */
internal fun forgetStopped(
    store: TransferSpecStore,
    staging: StagingDirectory,
    id: String,
    deletePart: Boolean,
    journal: TransferJournal? = null,
) {
    val (entryId, ordinal) = splitId(id)!!
    val ordinals = store.ordinals(entryId) + ordinal
    store.deleteEntry(entryId)
    journal?.forgetRetries(entryId)
    if (deletePart) {
        for (o in ordinals.toSet()) staging.partFile(entryId, o).delete()
        journal?.forgetEntry(entryId)
    }
}

/**
 * One entry's transfers as WorkManager work (design D13, task 3.46): a
 * [CoroutineWorker] promoted to a foreground service of type `dataSync`
 * with the queue notification, held from the entry's first stored file to
 * its last, running [EntryQueue] over [RangeTransfer] with [HopPolicy], the
 * system resolver and [PinnedTlsTransport]. Input data is the entry id
 * only; the requests come from [TransferSpecStore] and are validated again.
 *
 * What finished is in [TransferJournal], so it survives the process for the
 * restart reconciliation. A stop by the system (constraint lost, quota,
 * process death) cancels the coroutine; WorkManager runs the work again
 * later and it goes on from the part file of the file it was at.
 */
class TransferWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    private var notifiedAt = 0L
    private var title = ""
    private var id = ""
    private val service = ForegroundHold(
        isUp = { ForegroundHold.serviceIsUp(applicationContext) },
        now = SystemClock::elapsedRealtime,
    )

    override suspend fun doWork(): Result {
        val entryId = inputData.getString(KEY_ENTRY)?.takeIf { TransferIds.isEntryId(it) } ?: return Result.failure()
        val store = TransferSpecStore(applicationContext)
        val files = store.ordinals(entryId)
        id = "$entryId/${files.firstOrNull() ?: 0}"
        TransferLog.i("$id: worker started (attempt ${runAttemptCount + 1}), ${files.size} file(s) stored")
        try {
            val end = TransferHub.exclusive(entryId) {
                EntryQueue(
                    entryId,
                    store,
                    journal(applicationContext),
                    stagingDirectory(applicationContext),
                    TransferHub.gate,
                    Effects(entryId),
                ).run()
            }
            if (end == EntryQueue.End.RETRY) {
                // A new job of its own, with the network constraint and a
                // growing wait (10 s more each time): it has the network
                // access that a worker outliving its job loses.
                TransferLog.i("$id: worker ends and runs again")
                return Result.retry()
            }
            TransferLog.i("$id: worker done, nothing left for this title")
            return Result.success()
        } catch (e: CancellationException) {
            TransferLog.i("$id: worker stopped (${stopReasonText()})")
            // The requests and part files stay (runStored keeps them on a
            // cancellation); on the foreground time limit Dart is told too.
            // Not when this worker never got to ask for the service: then
            // Android ended the one of the process before, which it had
            // started again by itself.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && service.asked) {
                QueueNotifications.stopHandler(applicationContext).onStopped(id, stopReason)
            }
            throw e
        } finally {
            TransferHub.noteForeground(entryId, held = false)
            QueueNotifications.workerEnded(applicationContext)
        }
    }

    private fun stopReasonText(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) "reason $stopReason" else "stopped"

    private inner class Effects(private val entryId: String) : QueueEffects {
        override suspend fun beginFile(spec: TransferSpec) {
            id = spec.id
            title = spec.title
            TransferHub.noteProgress(entryProgress(spec, spec.partFile.length()))
            // Asked for once; again at a later file when Android refused it
            // (the app may have been opened since) or took it away.
            look(entryId)
            if (service.held) TransferLog.i("$id: next file, foreground service held") else promote(entryId)
        }

        override suspend fun transfer(spec: TransferSpec, emit: (NativeEvent) -> Unit): NativeEvent =
            RangeTransfer(
                spec,
                HopPolicy(SystemHostResolver),
                PinnedTlsTransport,
                emit = { event ->
                    emit(event)
                    if (event is NativeEvent.Progress) progress(entryId, spec, event.bytesDone)
                },
                log = TransferLog::i,
            ).run()

        override fun emit(id: String, event: NativeEvent) = TransferHub.emit(id, event)

        override fun endFile() = TransferHub.forgetProgress(entryId)

        override fun freeBytes(): Long? = try {
            // What the app's own check reads ([me.nafiulis.golpo.FreeSpaceChannel]).
            StatFs(applicationContext.filesDir.path).availableBytes
        } catch (e: IllegalArgumentException) {
            null
        }

        override fun appThere(): Boolean = TransferHub.attached

        override fun moreMayCome(): Boolean {
            if (!QueueNotifications.appHasActiveQueue) return false
            look(entryId)
            return service.held
        }
    }

    override suspend fun getForegroundInfo(): ForegroundInfo =
        QueueNotifications.foregroundInfo(applicationContext, title)

    /**
     * Notes the bytes for the summary and, at most once a
     * [NOTIFICATION_INTERVAL_MS], refreshes the notification and looks
     * whether the service is still there.
     */
    private fun progress(entryId: String, spec: TransferSpec, bytes: Long) {
        TransferHub.noteProgress(entryProgress(spec, bytes))
        val now = System.currentTimeMillis()
        if (now - notifiedAt < NOTIFICATION_INTERVAL_MS) return
        notifiedAt = now
        look(entryId)
        QueueNotifications.workerProgress(applicationContext)
    }

    /** What the rest of the engine believes about the service follows the system's own state. */
    private fun look(entryId: String) {
        val change = service.look()
        if (change == ForegroundHold.Change.NONE) return
        TransferHub.noteForeground(entryId, service.held)
        TransferLog.i(
            if (service.held) "$id: foreground service started (late)" else "$id: foreground service lost; goes on as plain work",
        )
    }

    private suspend fun promote(entryId: String) {
        if (!service.mayAsk(appThere = TransferHub.attached)) return
        // After the Android 15 dataSync time limit no second foreground
        // service may start until the app is opened: run as plain work.
        if (!QueueNotifications.timeLimit(applicationContext).mayPromote()) {
            TransferLog.i("$id: no foreground service: time limit used up until the app is opened")
            return
        }
        try {
            val held = service.ask { setForeground(QueueNotifications.foregroundInfo(applicationContext, title)) }
            TransferHub.noteForeground(entryId, held)
            TransferLog.i(if (held) "$id: foreground service started" else "$id: no foreground service: asked for, but Android did not start it")
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Android 12 and later refuse to start a foreground service from
            // the background (ForegroundServiceStartNotAllowedException is
            // an IllegalStateException), and a missing permission is a
            // SecurityException: the transfer runs as plain work either way.
            TransferLog.i("$id: no foreground service: ${TransferLog.describe(e)}")
        }
    }

    companion object {
        const val KEY_ENTRY = "entry"
        private const val NOTIFICATION_INTERVAL_MS = 1_000L

        /** `<filesDir>/Downloads`: path_provider's support directory plus `downloadsDirectoryName`. */
        fun stagingDirectory(context: Context): StagingDirectory =
            StagingDirectory(File(context.filesDir, "Downloads"))

        fun journal(context: Context): TransferJournal =
            TransferJournal(File(context.noBackupFilesDir, "golpo-transfer-journal"))
    }
}
