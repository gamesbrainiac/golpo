package me.nafiulis.golpo

import android.os.BatteryManager
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class QuietWorkChannelTest {
    private val usb = BatteryManager.BATTERY_PLUGGED_USB

    @Test
    fun `on the charger counts, also when full or held at 80 percent`() {
        assertTrue(QuietWorkChannel.isCharging(usb, BatteryManager.BATTERY_STATUS_CHARGING))
        assertTrue(QuietWorkChannel.isCharging(usb, BatteryManager.BATTERY_STATUS_FULL))
        assertTrue(QuietWorkChannel.isCharging(usb, BatteryManager.BATTERY_STATUS_NOT_CHARGING))
    }

    @Test
    fun `on battery, or draining on a weak charger, does not`() {
        assertFalse(QuietWorkChannel.isCharging(0, BatteryManager.BATTERY_STATUS_DISCHARGING))
        assertFalse(QuietWorkChannel.isCharging(0, BatteryManager.BATTERY_STATUS_FULL))
        assertFalse(QuietWorkChannel.isCharging(usb, BatteryManager.BATTERY_STATUS_DISCHARGING))
    }
}
