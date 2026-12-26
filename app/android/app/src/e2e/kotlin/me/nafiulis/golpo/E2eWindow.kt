package me.nafiulis.golpo

import android.app.Activity
import android.app.Application
import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager

/**
 * DEVICE-TEST COPY ONLY (src/e2e, `make e2e-android`). Keeps the test copy's own window lit and in front
 * of the lock screen while a journey runs, so the test command never changes a device setting
 * (screen timeout, stay awake, lock) that it would have to restore. The flags belong to this app's
 * window and end with it.
 *
 * A provider only because Android creates providers before the first activity; it holds no data.
 */
class E2eWindow : ContentProvider() {
    override fun onCreate(): Boolean {
        val app = context?.applicationContext as? Application ?: return false
        app.registerActivityLifecycleCallbacks(
            object : Application.ActivityLifecycleCallbacks {
                @Suppress("DEPRECATION") // the flags are the only way before API 27
                override fun onActivityCreated(activity: Activity, state: Bundle?) {
                    activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                        activity.setShowWhenLocked(true)
                        activity.setTurnScreenOn(true)
                    } else {
                        activity.window.addFlags(
                            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
                        )
                    }
                }

                // By now the activity has its engine; not yet when it is created.
                override fun onActivityStarted(activity: Activity) = E2eAudioProbe.register()

                override fun onActivityResumed(activity: Activity) {}

                override fun onActivityPaused(activity: Activity) {}

                override fun onActivityStopped(activity: Activity) {}

                override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) {}

                override fun onActivityDestroyed(activity: Activity) {}
            },
        )
        return true
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor? = null

    override fun getType(uri: Uri): String? = null

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0

    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int = 0
}
