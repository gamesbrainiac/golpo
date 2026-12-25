package me.nafiulis.golpo

/**
 * Whether the Cast framework may be used on this device, decided ONCE per process
 * (add-open-distribution task 2.11). [probe] is the one question to Google Play services
 * ("is a usable version installed?"); it only reads state, so it never shows Google's "update
 * Google Play services" dialog or notification. It may block (it is a binder call), so callers run
 * [isAvailable] off the main thread.
 *
 * Any failure of the probe, an exception or a linkage error, counts as unavailable. The answer is
 * kept: later calls do not ask again, so a device without Play services costs one check, not one
 * per picker opening. [markUnavailable] records a failure after the probe said yes (the Cast
 * framework itself failed to start), so nothing retries it either.
 *
 * Pure Kotlin on purpose: it names no Play services class, so a unit test needs no device.
 */
class CastAvailability(private val probe: () -> Boolean) {
    @Volatile
    private var known: Boolean? = null

    /** How many times [probe] ran; at most one. */
    @Volatile
    var probeCount: Int = 0
        private set

    /** The remembered answer, or null before the first [isAvailable]. */
    val answer: Boolean? get() = known

    @Synchronized
    fun isAvailable(): Boolean {
        known?.let { return it }
        probeCount++
        val result = try {
            probe()
        } catch (e: Throwable) {
            false
        }
        known = result
        return result
    }

    fun markUnavailable() {
        known = false
    }
}
