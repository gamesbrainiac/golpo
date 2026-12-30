package me.nafiulis.golpo

import org.junit.Assert.assertEquals
import org.junit.Test

class LocalNetworkStatusTest {
    @Test
    fun `before Android 17 nothing is asked, whatever the app targets`() {
        for (target in listOf(36, 37, 38)) {
            assertEquals("notRequired", localNetworkStatus(device = 36, target = target, granted = false))
        }
    }

    @Test
    fun `an app that targets less than 37 never asks`() {
        assertEquals("granted", localNetworkStatus(device = 37, target = 36, granted = true))
        assertEquals("unknown", localNetworkStatus(device = 37, target = 36, granted = false))
    }

    @Test
    fun `an app that targets 37 has to ask on Android 17 and later`() {
        for (device in listOf(37, 38)) {
            assertEquals("denied", localNetworkStatus(device, target = 37, granted = false))
            assertEquals("granted", localNetworkStatus(device, target = 37, granted = true))
        }
    }
}
