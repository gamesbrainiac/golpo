package me.nafiulis.golpo.downloads

import android.content.Context

/**
 * PROFILE SOURCE SET: the native download engine has no development hosts
 * (add-reference-plugins design D9; task 4.19). The debug source set's
 * twin of this object is the only code that can make an [AddressExemption];
 * this one never does, whatever a `start` map carries, so the exemption,
 * its names and its marker are not compiled into profile builds.
 */
object DevHostExemptions {
    @Suppress("UNUSED_PARAMETER")
    fun allowedIn(context: Context): Boolean = false

    @Suppress("UNUSED_PARAMETER")
    fun parse(args: Map<*, *>, allowed: Boolean): AddressExemption? = null
}
