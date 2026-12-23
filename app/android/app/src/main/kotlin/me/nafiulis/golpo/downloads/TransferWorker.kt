package me.nafiulis.golpo.downloads

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.pm.ServiceInfo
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
import me.nafiulis.golpo.R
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
            throw e
        } catch (e: Throwable) {
            // Never a silent end: Dart hears an engine failure, not a
            // network one, and the log names the exception class.
            TransferLog.i("$id: engine error ${TransferLog.describe(e)}")
            val event = NativeEvent.Failed(FailureKind.unknown, "engine error (${e.javaClass.simpleName})")
            TransferHub.emit(id, event)
            TransferSpecStore(applicationContext).delete(id)
            return Result.success(failedData(event.kind, event.detail))
        }
    }

    private fun stopReasonText(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) "reason $stopReason" else "stopped"

    private suspend fun work(id: String): Result {
        val staging = stagingDirectory(applicationContext)
        val store = TransferSpecStore(applicationContext)
        val spec = store.load(id, staging)
        if (spec == null) {
            val event = NativeEvent.Failed(FailureKind.unknown, "transfer details missing or unreadable")
            TransferLog.i("$id: failed: ${event.detail}")
            TransferHub.emit(id, event)
            return Result.success(failedData(event.kind, event.detail))
        }
        title = spec.title
        promote(null)
        return TransferHub.exclusive(id) {
            val transfer = RangeTransfer(
                spec,
                HopPolicy(SystemHostResolver),
                PinnedTlsTransport,
                emit = { event ->
                    TransferHub.emit(id, event)
                    if (event is NativeEvent.Progress) progress(spec, event.bytesDone)
                },
                log = TransferLog::i,
            )
            val result = when (val event = transfer.run()) {
                is NativeEvent.Completed -> Result.success(
                    Data.Builder().putString(KEY_OUTCOME, OUTCOME_COMPLETED).putLong(KEY_BYTES, event.bytes).build(),
                )
                is NativeEvent.Failed -> Result.success(failedData(event.kind, event.detail))
                else -> Result.success(failedData(FailureKind.unknown, "transfer ended without a result"))
            }
            // The request (with its headers) is not needed any more.
            store.delete(id)
            TransferLog.i("$id: worker done")
            result
        }
    }

    override suspend fun getForegroundInfo(): ForegroundInfo =
        DownloadNotifications.foregroundInfo(applicationContext, title, null)

    private fun progress(spec: TransferSpec, bytes: Long) {
        val now = System.currentTimeMillis()
        if (now - notifiedAt < NOTIFICATION_INTERVAL_MS) return
        notifiedAt = now
        val percent = if (spec.expectedBytes > 0) (bytes * 100 / spec.expectedBytes).toInt().coerceIn(0, 100) else null
        try {
            setForegroundAsync(DownloadNotifications.foregroundInfo(applicationContext, title, percent))
        } catch (e: IllegalStateException) {
            // Not allowed in the background right now; the work goes on.
        }
    }

    private suspend fun promote(percent: Int?) {
        try {
            setForeground(DownloadNotifications.foregroundInfo(applicationContext, title, percent))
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

/**
 * The progress notification of the transfer workers: one notification id
 * shared by every worker (the queue-summary notification with Pause and
 * Cancel is task 3.27), in the "Download progress" channel (low importance,
 * silent, design D16). Title and percent only; no URL, host or size.
 */
object DownloadNotifications {
    const val CHANNEL_ID = "me.nafiulis.golpo.download_progress"
    const val NOTIFICATION_ID = 3160

    fun foregroundInfo(context: Context, title: String, percent: Int?): ForegroundInfo {
        val notification = build(context, title, percent)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ForegroundInfo(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            ForegroundInfo(NOTIFICATION_ID, notification)
        }
    }

    private fun build(context: Context, title: String, percent: Int?): Notification {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager?.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "Download progress", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Shows the download in progress"
                setSound(null, null)
                setShowBadge(false)
            },
        )
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val open = launch?.let {
            PendingIntent.getActivity(
                context,
                0,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val shown = title.ifEmpty { "Downloading" }
        return Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_golpo)
            .setContentTitle(shown)
            .setContentText(if (percent == null) "Downloading" else "$percent%")
            .setProgress(100, percent ?: 0, percent == null)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setContentIntent(open)
            .build()
    }
}
