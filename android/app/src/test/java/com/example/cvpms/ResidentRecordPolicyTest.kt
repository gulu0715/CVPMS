package com.example.cvpms

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ResidentRecordPolicyTest {
    @Test
    fun notificationFiltersOnlySeparateReadAndUnread() {
        assertTrue(matchesRecordStatusFilter("notifications", "RESIDENT", "Unread", "UNREAD"))
        assertFalse(matchesRecordStatusFilter("notifications", "RESIDENT", "Unread", "READ"))
        assertTrue(matchesRecordStatusFilter("notifications", "RESIDENT", "Read", "READ"))
        assertFalse(matchesRecordStatusFilter("notifications", "RESIDENT", "Read", "UNREAD"))
        assertTrue(matchesRecordStatusFilter("notifications", "RESIDENT", "All", "UNREAD"))
    }

    @Test
    fun residentParcelFiltersUseRealCollectionStatuses() {
        assertTrue(matchesRecordStatusFilter("parcels", "RESIDENT", "Awaiting Collection", "AWAITING_COLLECTION"))
        assertFalse(matchesRecordStatusFilter("parcels", "RESIDENT", "Awaiting Collection", "COLLECTED"))
        assertTrue(matchesRecordStatusFilter("parcels", "RESIDENT", "Collected", "COLLECTED"))
        assertFalse(matchesRecordStatusFilter("parcels", "RESIDENT", "Collected", "AWAITING_COLLECTION"))
    }

    @Test
    fun nonResidentOperationalFiltersKeepExistingSemantics() {
        assertTrue(matchesRecordStatusFilter("parcels", "ADMIN", "Pending", "PENDING_APPROVAL"))
        assertTrue(matchesRecordStatusFilter("visitors", "GUARD", "Active", "CHECKED_IN"))
        assertTrue(matchesRecordStatusFilter("visitors", "GUARD", "Completed", "CHECKED_OUT"))
    }

    @Test
    fun notificationsOpenTheRelevantFeatureRoute() {
        assertEquals("parcels", notificationDestination("PARCEL", "parcel_received"))
        assertEquals("preapprovals", notificationDestination("USER", "visitor_pass_created"))
        assertEquals("visitors", notificationDestination("USER", "visitor_checked_in"))
        assertEquals(null, notificationDestination("USER", "account_updated"))
    }
}
