package com.example.cvpms

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.ZoneId

class DeviceDateTimeTest {
    private val malaysia = ZoneId.of("Asia/Kuala_Lumpur")

    @Test
    fun utcTimestampIsDisplayedInTheDeviceZone() {
        assertEquals("2026-12-10 08:30", formatDeviceDateTime("2026-12-10T00:30:00Z", malaysia))
    }

    @Test
    fun offsetTimestampPreservesTheSameInstant() {
        assertEquals("2026-12-10 08:30", formatDeviceDateTime("2026-12-10T08:30:00+08:00", malaysia))
    }

    @Test
    fun localTimestampWithoutOffsetIsTreatedAsDeviceLocalTime() {
        assertEquals("2026-12-10 08:30", formatDeviceDateTime("2026-12-10 08:30:00", malaysia))
    }

    @Test
    fun blankTimestampUsesDashPlaceholder() {
        assertEquals("-", formatDeviceDateTime(" ", malaysia))
    }
}
