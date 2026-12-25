package me.nafiulis.golpo

import android.content.Context
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Channel `me.nafiulis.golpo/install_source` (open flavour, task 1.8), method `installer`:
 * the package name that installed this app, or null when the platform does not say; method
 * `abis`: the device's supported ABIs, most preferred first (the update check picks the APK).
 * Only the open edition's About and update check ask. The store flavour's copy of this class registers nothing.
 */
class InstallSourceChannel private constructor(private val context: Context) :
    MethodChannel.MethodCallHandler {
    @Suppress("DEPRECATION")
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "abis") {
            // Build.SUPPORTED_ABIS, most preferred first (task 2.9: picks the update APK).
            result.success(Build.SUPPORTED_ABIS.toList())
            return
        }
        if (call.method != "installer") {
            result.notImplemented()
            return
        }
        val pm = context.packageManager
        val lookup = InstallerLookup(
            sdkInt = Build.VERSION.SDK_INT,
            installSourceInfo = { pm.getInstallSourceInfo(it).installingPackageName },
            legacyInstaller = { pm.getInstallerPackageName(it) },
        )
        result.success(lookup.installerOf(context.packageName))
    }

    companion object {
        private const val CHANNEL = "me.nafiulis.golpo/install_source"

        fun register(messenger: BinaryMessenger, context: Context) {
            MethodChannel(messenger, CHANNEL).setMethodCallHandler(InstallSourceChannel(context))
        }
    }
}
