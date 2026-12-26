package me.nafiulis.golpo.downloads

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import androidx.work.ForegroundInfo
import me.nafiulis.golpo.R
import java.security.SecureRandom
import java.util.Base64

/**
 * The ongoing queue-summary notification (task 3.27, design D13 and D16):
 * one notification for the whole queue, never one per file, in the
 * "Download progress" channel the Dart side defines (`download_progress`,
 * low importance; `download_notifier.dart`), so there is one channel scheme.
 *
 * Content comes from the Dart side's `summary` (it owns the queue: title,
 * percent, bytes, time left, queued count, the "Download progress"
 * switch), or, when no Dart side has sent one in this process, from the
 * engine's own running transfers ([QueueSummary.fallback]). The same
 * content is the transfer workers' foreground notification (id
 * [QueueNotificationContent.ACTIVE_ID], type `dataSync`).
 *
 * Notification permission refused (Android 13+): every post is silently
 * dropped by the system and the foreground service still runs, so the
 * transfers go on (design D13: "never blocking").
 */
object QueueNotifications {
    /** The Dart side's channel id (`downloadProgressChannel`). */
    const val CHANNEL_ID = "download_progress"
    private const val CHANNEL_NAME = "Download progress"
    private const val CHANNEL_DESCRIPTION = "The progress of the downloads in the queue"

    /** SRD-316's own channel, replaced by the Dart side's one. */
    private const val LEGACY_CHANNEL_ID = "me.nafiulis.golpo.download_progress"

    private const val PREFS = "golpo_download_notification"
    private const val KEY_PROGRESS_ON = "progress_on"
    private const val KEY_LAUNCH_TOKEN = "launch_token"
    private const val KEY_KEPT_ACTIONS = "kept_actions"

    /**
     * A notification posted with no foreground service behind it goes by
     * itself this long after its last update: nothing else removes it when
     * the process dies, and it would stand there with an old percent.
     */
    private const val UNOWNED_TIMEOUT_MS = 90_000L

    /** How often such a notification is posted again while bytes move and the app's text is unchanged. */
    private const val UNOWNED_REPOST_MS = 30_000L

    /** Launch extras of the buttons that open the app (Resume without the app, Cancel). */
    const val EXTRA_COMMAND = "me.nafiulis.golpo.downloads.QUEUE_COMMAND"
    const val EXTRA_ENTRY = "me.nafiulis.golpo.downloads.QUEUE_ENTRY"
    const val EXTRA_TOKEN = "me.nafiulis.golpo.downloads.QUEUE_TOKEN"

    /** The latest summary from the Dart side in this process, or null. */
    @Volatile
    private var latest: QueueSummary? = null

    @Volatile
    private var shownAt = 0L

    /** The app's Dart side is there and says that titles are downloading. */
    val appHasActiveQueue: Boolean
        get() = TransferHub.queueAttached && latest?.paused == false

    private fun prefs(context: Context): SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun timeLimit(context: Context): ForegroundTimeLimit =
        ForegroundTimeLimit(PrefsFlagStore(prefs(context)), System::currentTimeMillis)

    fun stopHandler(context: Context): WorkStopHandler {
        val app = context.applicationContext
        return WorkStopHandler(
            timeLimit(app),
            object : StopEffects {
                override fun tellDart(transferId: String) {
                    TransferLog.i("$transferId: stopped by the foreground time limit; resumes as plain work")
                    TransferHub.emitQueue(mapOf("type" to "timeLimit", "id" to transferId))
                }

                override fun refreshSummary() = repost(app)
            },
        )
    }

    /** The app came to the foreground: Android gives the foreground time back. */
    fun foregrounded(context: Context) {
        timeLimit(context).onForegrounded()
        repost(context.applicationContext)
    }

    /** The workers' foreground notification. */
    fun foregroundInfo(context: Context, title: String): ForegroundInfo {
        val summary = currentSummary(context)
            ?: QueueSummary(title, null, null, "", 0, paused = false, progressOn = progressOn(context))
        val content = QueueNotificationContent.build(summary.copy(paused = false), TransferHub.queueAttached)
        val notification = build(context, content)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ForegroundInfo(QueueNotificationContent.ACTIVE_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            ForegroundInfo(QueueNotificationContent.ACTIVE_ID, notification)
        }
    }

    /** The Dart side's `summary`. */
    fun post(context: Context, summary: QueueSummary) {
        latest = summary
        prefs(context).edit().putBoolean(KEY_PROGRESS_ON, summary.progressOn).apply()
        show(context.applicationContext, withLimit(context, summary))
    }

    /** The Dart side's `clearSummary`: the queue is empty (or nothing transfers any more). */
    fun clear(context: Context) {
        latest = null
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.cancel(QueueNotificationContent.PAUSED_ID)
        if (TransferHub.runningEntries().isEmpty()) manager.cancel(QueueNotificationContent.ACTIVE_ID)
    }

    /**
     * The last Flutter engine of this process is gone (the app was closed
     * and the process lives on): what its Dart side said last gets old, so
     * the engine's own summary takes over.
     */
    fun appGone(context: Context) {
        if (latest?.paused == true) return
        latest = null
        workerProgress(context)
    }

    /**
     * A worker ended. With nothing left running its notification goes,
     * unless the app is there and keeps it (it removes it itself). With a
     * foreground service the system removes it; posted without one it would
     * stay for good.
     */
    fun workerEnded(context: Context) {
        if (TransferHub.runningEntries().isNotEmpty() || appHasActiveQueue) return
        context.getSystemService(NotificationManager::class.java)?.cancel(QueueNotificationContent.ACTIVE_ID)
    }

    /** Bytes moved: the engine's own summary, when the Dart side sends none. */
    fun workerProgress(context: Context) {
        val sent = latest
        if (sent != null) {
            // The app's own text stands; without a foreground service it only must not time out.
            if (!sent.paused && !TransferHub.foregroundHeld && System.currentTimeMillis() - shownAt > UNOWNED_REPOST_MS) {
                show(context.applicationContext, withLimit(context, sent))
            }
            return
        }
        val summary = QueueSummary.fallback(TransferHub.runningTransfers(), progressOn(context)) ?: return
        show(context.applicationContext, withLimit(context, summary))
    }

    /** Everything was paused here (no app): the summary says so and offers Resume. */
    fun showPausedWithoutApp(context: Context, paused: List<RunningTransfer>) {
        val base = latest ?: QueueSummary.fallback(paused, progressOn(context)) ?: return
        latest = null
        show(context.applicationContext, base.copy(paused = true, text = "Paused"))
    }

    private fun repost(context: Context) {
        val summary = currentSummary(context) ?: return
        show(context, summary)
    }

    private fun currentSummary(context: Context): QueueSummary? {
        val summary = latest?.takeUnless { it.paused }
            ?: QueueSummary.fallback(TransferHub.runningTransfers(), progressOn(context))
        return summary?.let { withLimit(context, it) }
    }

    private fun withLimit(context: Context, summary: QueueSummary): QueueSummary =
        if (timeLimit(context).exhausted) summary.copy(limited = true) else summary

    private fun progressOn(context: Context): Boolean = prefs(context).getBoolean(KEY_PROGRESS_ON, true)

    private fun show(context: Context, summary: QueueSummary) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val content = QueueNotificationContent.build(summary, TransferHub.queueAttached)
        try {
            if (content.id == QueueNotificationContent.PAUSED_ID) {
                if (TransferHub.runningEntries().isEmpty()) manager.cancel(QueueNotificationContent.ACTIVE_ID)
                if (summary.progressOn) manager.notify(content.id, build(context, content))
                return
            }
            manager.cancel(QueueNotificationContent.PAUSED_ID)
            // With the switch off only the foreground service shows the
            // minimal notification; nothing is posted while none runs.
            if (!summary.progressOn && TransferHub.runningEntries().isEmpty()) return
            shownAt = System.currentTimeMillis()
            manager.notify(content.id, build(context, content, owned = TransferHub.foregroundHeld))
        } catch (e: SecurityException) {
            // Permission refused: nothing is shown, the transfers go on.
            TransferLog.i("queue notification not shown: ${e.javaClass.simpleName}")
        }
    }

    private fun ensureChannel(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.deleteNotificationChannel(LEGACY_CHANNEL_ID)
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        // The same settings as the Dart side's channel (FlutterLocalNotifier.ensureChannel).
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, CHANNEL_NAME, NotificationManager.IMPORTANCE_LOW).apply {
                description = CHANNEL_DESCRIPTION
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
                // Titles, counts and fixed words only: fine on a locked screen.
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            },
        )
    }

    private fun build(context: Context, content: NotificationContent, owned: Boolean = true): Notification {
        ensureChannel(context)
        val builder = Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_golpo)
            .setContentTitle(content.title)
            .setOngoing(content.ongoing)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(openApp(context, null, null, 0))
        if (!owned) builder.setTimeoutAfter(UNOWNED_TIMEOUT_MS)
        if (content.text.isNotEmpty()) builder.setContentText(content.text)
        // Read once by a screen reader when the notification first appears (updates do not alert again).
        if (content.spoken.isNotEmpty()) builder.setTicker(content.spoken)
        if (content.showProgress) builder.setProgress(100, content.progress, content.indeterminate)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        val entryId = latest?.entryId ?: QueueSummary.fallback(TransferHub.runningTransfers(), true)?.entryId
        for ((index, action) in content.actions.withIndex()) {
            val intent = if (action.opensApp) {
                openApp(context, action.command, entryId, index + 1)
            } else {
                PendingIntent.getBroadcast(
                    context,
                    index + 1,
                    Intent(context, DownloadActionReceiver::class.java)
                        .setAction(action.command.intentAction)
                        .putExtra(EXTRA_ENTRY, entryId),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
            }
            builder.addAction(
                Notification.Action.Builder(Icon.createWithResource(context, R.drawable.ic_stat_golpo), action.label, intent)
                    .build(),
            )
        }
        return builder.build()
    }

    /**
     * Opens the app (an activity intent: Android 12 and later do not let a
     * receiver started by a notification open an activity). A button's
     * command travels as extras with this install's private token, so
     * another app starting the exported launcher activity with the same
     * extras is ignored ([acceptLaunch]).
     */
    private fun openApp(context: Context, command: QueueCommand?, entryId: String?, requestCode: Int): PendingIntent? {
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return null
        if (command != null) {
            launch.putExtra(EXTRA_COMMAND, command.wire)
                .putExtra(EXTRA_TOKEN, launchToken(context))
            if (entryId != null) launch.putExtra(EXTRA_ENTRY, entryId)
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun launchToken(context: Context): String {
        val prefs = prefs(context)
        prefs.getString(KEY_LAUNCH_TOKEN, null)?.let { return it }
        val bytes = ByteArray(24).also { SecureRandom().nextBytes(it) }
        val token = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
        prefs.edit().putString(KEY_LAUNCH_TOKEN, token).apply()
        return token
    }

    /**
     * The activity's intent (MainActivity, at start and on every new
     * intent): a Resume or Cancel button of this notification goes to the
     * queue router, once (the extras are removed, so a recreated activity
     * does not repeat it). Anything else, or a wrong token, is ignored.
     */
    fun acceptLaunch(context: Context, intent: Intent?) {
        if (intent == null) return
        val wire = intent.getStringExtra(EXTRA_COMMAND) ?: return
        val token = intent.getStringExtra(EXTRA_TOKEN)
        val entryId = intent.getStringExtra(EXTRA_ENTRY)?.takeIf { TransferIds.isEntryId(it) }
        intent.removeExtra(EXTRA_COMMAND)
        intent.removeExtra(EXTRA_TOKEN)
        intent.removeExtra(EXTRA_ENTRY)
        val command = QueueCommand.values().firstOrNull { it.wire == wire }
        if (command == null || command == QueueCommand.PAUSE) return
        if (token == null || token != prefs(context).getString(KEY_LAUNCH_TOKEN, null)) {
            TransferLog.i("queue button: refused (not this install's notification)")
            return
        }
        val routed = router(context).handle(command, entryId)
        TransferLog.i("queue button ${command.wire}: $routed")
    }

    @Synchronized
    private fun keepAction(context: Context, command: QueueCommand, entryId: String?, transferIds: List<String>) {
        val prefs = prefs(context)
        val kept = KeptActions.add(prefs.getString(KEY_KEPT_ACTIONS, null), command, entryId, transferIds)
        // Written at once: the process may end right after this.
        prefs.edit().putString(KEY_KEPT_ACTIONS, kept).commit()
    }

    /** The kept button taps, oldest first; forgotten once taken. */
    @Synchronized
    fun takeActions(context: Context): List<Map<String, Any?>> {
        val prefs = prefs(context)
        val kept = KeptActions.read(prefs.getString(KEY_KEPT_ACTIONS, null))
        prefs.edit().remove(KEY_KEPT_ACTIONS).commit()
        return kept
    }

    /** The router of the buttons: the Dart side when attached, the engine otherwise. */
    fun router(context: Context): QueueActionRouter {
        val app = context.applicationContext
        return QueueActionRouter(
            object : DartQueueLink {
                override val attached: Boolean get() = TransferHub.queueAttached

                override fun send(command: QueueCommand, entryId: String?) {
                    TransferHub.emitQueue(mapOf("type" to "queueAction", "action" to command.wire, "entryId" to entryId))
                }

                override fun keep(command: QueueCommand, entryId: String?, transferIds: List<String>) {
                    keepAction(app, command, entryId, transferIds)
                }
            },
            object : QueueEngine {
                override fun pauseAllRunning(): List<String> {
                    val running = TransferHub.runningTransfers()
                    // Also an entry that waits for its network: it would go on by itself later.
                    val store = TransferSpecStore(app)
                    val ids = (store.entries() + TransferHub.runningEntries()).sorted()
                        .map { "$it/${store.ordinals(it).firstOrNull() ?: 0}" }
                    for (id in ids) stopTransfer(app, id, deletePart = false)
                    showPausedWithoutApp(app, running)
                    return ids
                }
            },
        )
    }
}

/** [FlagStore] over SharedPreferences. */
private class PrefsFlagStore(private val prefs: SharedPreferences) : FlagStore {
    override fun getLong(key: String): Long? = if (prefs.contains(key)) prefs.getLong(key, 0) else null

    override fun putLong(key: String, value: Long?) {
        val edit = prefs.edit()
        if (value == null) edit.remove(key) else edit.putLong(key, value)
        // Written at once: the next attempt may run in a new process.
        edit.commit()
    }
}
