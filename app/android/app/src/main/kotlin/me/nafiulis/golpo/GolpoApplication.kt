package me.nafiulis.golpo

import android.app.Activity
import android.app.Application
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.os.Build
import android.os.Bundle
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import me.nafiulis.golpo.engine_hook.EngineHookPlugin

/**
 * Registers Golpo's own platform channels on every Flutter engine, through
 * the golpo_engine_hook plugin (PLY-604): the activity's engine and the one
 * audio_service starts without an activity when the media service wakes a
 * killed app (play on the media notification or the system's resume card,
 * a headset button, the system UI asking for media to resume). That engine
 * restores the last book in `main`, and a linked book is opened through the
 * documents channel; registered only in `MainActivity` it was missing there,
 * the restore failed and the press that woke the app was lost.
 *
 * Only channels that need no activity belong here; the notification
 * permission request stays in [MainActivity].
 *
 * Channel `me.nafiulis.golpo/notices`:
 * - `startedWithoutActivity()`: true while no activity was created in this
 *   process (the media service started it);
 * - `nothingToResume({title, text})`: posts a plain notification that opens
 *   Golpo, for a play press from the system's resume card when the book it
 *   shows is gone (deleted, finished or missing). Android gives an app no
 *   way to remove that card; the notice makes the failed press visible.
 * - `shareArtwork({path})`: a content URI of a cover or the default
 *   artwork that the system UI may read ([ArtworkProvider]), for the resume
 *   card's artwork; null for any other path.
 */
class GolpoApplication : Application(), EngineHookPlugin.Registrar {
    @Volatile
    private var activityCreated = false

    override fun onCreate() {
        super.onCreate()
        registerActivityLifecycleCallbacks(
            object : ActivityLifecycleCallbacks {
                override fun onActivityCreated(activity: Activity, state: Bundle?) {
                    activityCreated = true
                }

                override fun onActivityStarted(activity: Activity) {}

                override fun onActivityResumed(activity: Activity) {}

                override fun onActivityPaused(activity: Activity) {}

                override fun onActivityStopped(activity: Activity) {}

                override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) {}

                override fun onActivityDestroyed(activity: Activity) {}
            },
        )
    }

    override fun registerEngineChannels(messenger: BinaryMessenger) {
        DocumentsChannel.register(messenger, this)
        SignInStore.register(messenger, this)
        MethodChannel(messenger, NOTICES_CHANNEL).setMethodCallHandler(::onNotice)
    }

    private fun onNotice(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startedWithoutActivity" -> result.success(!activityCreated)
            "nothingToResume" -> {
                val title = call.argument<String>("title") ?: ""
                val text = call.argument<String>("text") ?: ""
                result.success(postNothingToResume(title, text))
            }
            "shareArtwork" -> {
                val path = call.argument<String>("path")
                result.success(path?.let { ArtworkProvider.share(this, it)?.toString() })
            }
            else -> result.notImplemented()
        }
    }

    private fun postNothingToResume(title: String, text: String): Boolean {
        val manager = getSystemService(NotificationManager::class.java) ?: return false
        if (!manager.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    NOTICES_CHANNEL_ID,
                    "Notices",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ).apply {
                    description = "Tells you when a media control could not do what you asked"
                    setSound(null, null)
                },
            )
        }
        val launch = packageManager.getLaunchIntentForPackage(packageName)
        val open = launch?.let {
            PendingIntent.getActivity(
                this,
                0,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val builder =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, NOTICES_CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this)
            }
        val notification = builder
            .setSmallIcon(R.drawable.ic_stat_golpo)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setAutoCancel(true)
            .setTimeoutAfter(NOTICE_TIMEOUT_MS)
            .setContentIntent(open)
            .build()
        manager.notify(NOTHING_TO_RESUME_ID, notification)
        return true
    }

    private companion object {
        const val NOTICES_CHANNEL = "me.nafiulis.golpo/notices"
        const val NOTICES_CHANNEL_ID = "me.nafiulis.golpo.notices"
        const val NOTHING_TO_RESUME_ID = 2604

        /** The notice goes by itself: it is about one press. */
        const val NOTICE_TIMEOUT_MS = 2L * 60 * 1000
    }
}
