package me.nafiulis.golpo

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger

/**
 * The store flavour has no installer lookup (add-open-distribution task 1.8): this does
 * nothing, so no channel and no `getInstallSourceInfo` call exist in a store build.
 */
object InstallSourceChannel {
    @Suppress("UNUSED_PARAMETER")
    fun register(messenger: BinaryMessenger, context: Context) = Unit
}
