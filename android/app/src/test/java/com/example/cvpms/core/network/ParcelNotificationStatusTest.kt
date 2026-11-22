package com.example.cvpms.core.network

import org.junit.Assert.assertEquals
import org.junit.Test

class ParcelNotificationStatusTest {
    @Test
    fun unassignedParcelIsNeverReportedAsNotified() {
        assertEquals("NOT_SENT", parcelNotificationStatus(hasRecipient = false, notifiedAt = ""))
        assertEquals("NOT_SENT", parcelNotificationStatus(hasRecipient = false, notifiedAt = "2026-11-20T10:00:00Z"))
    }

    @Test
    fun assignedParcelNeedsCanonicalNotificationTimestamp() {
        assertEquals("NOT_SENT", parcelNotificationStatus(hasRecipient = true, notifiedAt = ""))
        assertEquals("IN_APP", parcelNotificationStatus(hasRecipient = true, notifiedAt = "2026-11-20T10:00:00Z"))
    }
}
