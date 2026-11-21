package com.example.cvpms.core.network

import org.junit.Assert.assertEquals
import org.junit.Test

class ParcelNotificationStatusTest {
    @Test
    fun unassignedParcelDoesNotAppearAsNotified() {
        assertEquals("NOT_SENT", parcelNotificationStatus(hasRecipient = false, notifiedAt = null))
        assertEquals("NOT_SENT", parcelNotificationStatus(hasRecipient = false, notifiedAt = "2026-11-22T00:00:00Z"))
    }

    @Test
    fun assignedParcelWithoutNotificationTimestampIsNotSent() {
        assertEquals("NOT_SENT", parcelNotificationStatus(hasRecipient = true, notifiedAt = null))
        assertEquals("NOT_SENT", parcelNotificationStatus(hasRecipient = true, notifiedAt = ""))
    }

    @Test
    fun assignedParcelWithNotificationTimestampIsInApp() {
        assertEquals("IN_APP", parcelNotificationStatus(hasRecipient = true, notifiedAt = "2026-11-22T00:00:00Z"))
    }
}
