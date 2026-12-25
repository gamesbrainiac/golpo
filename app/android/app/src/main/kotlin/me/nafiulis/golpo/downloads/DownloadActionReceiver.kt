package me.nafiulis.golpo.downloads

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.util.concurrent.Executors

/**
 * The Pause and Resume buttons of the queue-summary notification (task
 * 3.27). Not exported: only this app's own immutable PendingIntents reach
 * it. Each tap goes through [QueueActionRouter]: to the app's Dart side
 * when it listens (it pauses or resumes the entries through the same path
 * as the Downloads tab), else Pause stops every running transfer here and
 * keeps their ids for the app. Works with no activity and no UI.
 */
class DownloadActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val command = QueueCommand.fromIntentAction(intent.action) ?: return
        if (command == QueueCommand.CONFIRM_CANCEL) return // opens the app, never here
        val entryId = intent.getStringExtra(QueueNotifications.EXTRA_ENTRY)?.takeIf { TransferIds.isEntryId(it) }
        val app = context.applicationContext
        // Pausing without the app waits for the workers to stop: off the main thread.
        val pending = goAsync()
        executor.execute {
            try {
                val routed = QueueNotifications.router(app).handle(command, entryId)
                TransferLog.i("queue button ${command.wire}: $routed")
            } catch (e: Exception) {
                TransferLog.i("queue button ${command.wire}: failed, ${TransferLog.describe(e)}")
            } finally {
                pending.finish()
            }
        }
    }

    private companion object {
        val executor = Executors.newSingleThreadExecutor { r ->
            Thread(r, "golpo-download-actions").apply { isDaemon = true }
        }
    }
}
