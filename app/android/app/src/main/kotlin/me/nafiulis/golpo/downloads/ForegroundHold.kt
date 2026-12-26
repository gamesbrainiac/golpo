package me.nafiulis.golpo.downloads

import android.app.ActivityManager
import android.content.Context
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay

/**
 * Whether a worker really has its foreground service (design D13, task
 * 3.46). `setForeground` returning proves nothing: WorkManager starts its
 * service, and when Android then refuses `Service.startForeground` it only
 * writes a log line. So the state is read back from the system ([isUp])
 * after asking, and again while the worker runs.
 */
internal class ForegroundHold(
    private val isUp: () -> Boolean,
    private val now: () -> Long,
    private val sleep: suspend (Long) -> Unit = { delay(it) },
) {
    enum class Change { NONE, GAINED, LOST }

    private var askedAt: Long? = null

    /** The service was there when last looked at. */
    var held = false
        private set

    /**
     * This worker's own request reached WorkManager's service. Only then can
     * "the foreground time is used up" be about this worker: at the start of
     * a process Android also hands back the service of the process before.
     */
    var asked = false
        private set

    /** Not at every file once refused; with the app there Android may allow it any moment. */
    fun mayAsk(appThere: Boolean): Boolean {
        val last = askedAt ?: return true
        return appThere || now() - last >= ASK_AGAIN_MS
    }

    /** Asks with [start] and waits (at most [CONFIRM_MS]) until the service is seen; what [start] throws is thrown on. */
    suspend fun ask(start: suspend () -> Unit): Boolean {
        askedAt = now()
        val before = asked
        // Before the call: a stop because of it may arrive inside it.
        asked = true
        try {
            start()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            asked = before
            throw e
        }
        var waited = 0L
        while (true) {
            held = isUp()
            if (held || waited >= CONFIRM_MS) return held
            sleep(CONFIRM_POLL_MS)
            waited += CONFIRM_POLL_MS
        }
    }

    /** Looks again: the service may have gone, or have come up late. */
    fun look(): Change {
        if (!asked) return Change.NONE
        val up = isUp()
        if (up == held) return Change.NONE
        held = up
        return if (up) Change.GAINED else Change.LOST
    }

    companion object {
        const val ASK_AGAIN_MS = 60_000L
        const val CONFIRM_MS = 2_000L
        const val CONFIRM_POLL_MS = 50L
        private const val WORK_SERVICE = "androidx.work.impl.foreground.SystemForegroundService"

        /**
         * WorkManager's service is in the foreground now, by the system's own
         * list (deprecated for other apps' services; it still answers an
         * app's own). Unknown counts as no: the notification then times out
         * by itself instead of standing there for good.
         */
        @Suppress("DEPRECATION")
        fun serviceIsUp(context: Context): Boolean = try {
            context.getSystemService(ActivityManager::class.java)
                ?.getRunningServices(Int.MAX_VALUE)
                ?.any { it.foreground && it.service.className == WORK_SERVICE && it.service.packageName == context.packageName }
                ?: false
        } catch (e: RuntimeException) {
            false
        }
    }
}
