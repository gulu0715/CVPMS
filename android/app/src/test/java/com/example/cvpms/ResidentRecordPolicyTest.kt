package com.example.cvpms

import com.example.cvpms.core.network.preApprovalProfileFilter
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
    fun accountFiltersMatchPendingActiveSuspendedAndRejected() {
        assertTrue(matchesRecordStatusFilter("accounts", "ADMIN", "Pending Approval", "PENDING_APPROVAL"))
        assertTrue(matchesRecordStatusFilter("residents", "ADMIN", "Pending Approval", "PENDING"))
        assertTrue(matchesRecordStatusFilter("accounts", "ADMIN", "Active", "ACTIVE"))
        assertTrue(matchesRecordStatusFilter("accounts", "ADMIN", "Inactive", "SUSPENDED"))
        assertTrue(matchesRecordStatusFilter("accounts", "ADMIN", "Rejected", "REJECTED"))
        assertFalse(matchesRecordStatusFilter("accounts", "ADMIN", "Active", "SUSPENDED"))
    }

    @Test
    fun suspendedAccountsDisplayAsInactiveWithoutChangingStoredStatus() {
        assertEquals("Inactive", accountStatusDisplayLabel("SUSPENDED"))
        assertEquals("ACTIVE", accountStatusDisplayLabel("ACTIVE"))
        assertTrue(matchesRecordStatusFilter("residents", "ADMIN", "Inactive", "SUSPENDED"))
        assertFalse(matchesRecordStatusFilter("residents", "ADMIN", "Inactive", "ACTIVE"))
    }

    @Test
    fun unitFiltersMatchActiveAndInactive() {
        assertTrue(matchesRecordStatusFilter("units", "ADMIN", "Active", "ACTIVE"))
        assertTrue(matchesRecordStatusFilter("units", "ADMIN", "Inactive", "INACTIVE"))
        assertFalse(matchesRecordStatusFilter("units", "ADMIN", "Active", "INACTIVE"))
    }

    @Test
    fun visitorFiltersUseCheckedInAndCheckedOutStates() {
        assertTrue(matchesRecordStatusFilter("visitors", "ADMIN", "Checked In", "CHECKED_IN"))
        assertTrue(matchesRecordStatusFilter("visitors", "ADMIN", "Checked Out", "CHECKED_OUT"))
        assertFalse(matchesRecordStatusFilter("visitors", "ADMIN", "Checked In", "CHECKED_OUT"))
    }

    @Test
    fun visitorPassFiltersCoverThePassLifecycle() {
        assertTrue(matchesRecordStatusFilter("preapprovals", "ADMIN", "Pending", "PENDING"))
        assertTrue(matchesRecordStatusFilter("preapprovals", "ADMIN", "Active", "ACTIVE"))
        assertTrue(matchesRecordStatusFilter("preapprovals", "ADMIN", "Used", "USED"))
        assertTrue(matchesRecordStatusFilter("preapprovals", "ADMIN", "Expired", "EXPIRED"))
        assertTrue(matchesRecordStatusFilter("preapprovals", "ADMIN", "Cancelled", "CANCELLED"))
        assertTrue(matchesRecordStatusFilter("preapprovals", "ADMIN", "Rejected", "REJECTED"))
        assertFalse(matchesRecordStatusFilter("preapprovals", "ADMIN", "Active", "EXPIRED"))
    }

    @Test
    fun parcelAndCollectionFiltersUseTheirActualLifecycle() {
        assertTrue(matchesRecordStatusFilter("parcels", "ADMIN", "Awaiting Collection", "AWAITING_COLLECTION"))
        assertTrue(matchesRecordStatusFilter("parcels", "ADMIN", "Collected", "COLLECTED"))
        assertTrue(matchesRecordStatusFilter("parcels", "ADMIN", "Returned", "RETURNED"))
        assertFalse(matchesRecordStatusFilter("parcels", "ADMIN", "Collected", "AWAITING_COLLECTION"))
        assertTrue(matchesRecordStatusFilter("collections", "ADMIN", "Collected", "COLLECTED"))
        assertTrue(matchesRecordStatusFilter("collections", "GUARD", "Awaiting Collection", "AWAITING_COLLECTION"))
        assertFalse(matchesRecordStatusFilter("collections", "GUARD", "Awaiting Collection", "COLLECTED"))
    }

    @Test
    fun adminPreApprovalListIsNotRestrictedToTheAdminProfile() {
        assertTrue(preApprovalProfileFilter("ADMIN", "admin-profile").isEmpty())
        assertTrue(preApprovalProfileFilter("admin", "admin-profile").isEmpty())
    }

    @Test
    fun residentAndOtherRolesRemainScopedToTheirOwnPreApprovals() {
        assertEquals(
            mapOf("profiles_id" to "eq.resident-profile"),
            preApprovalProfileFilter("RESIDENT", "resident-profile"),
        )
        assertEquals(
            mapOf("profiles_id" to "eq.guard-profile"),
            preApprovalProfileFilter("GUARD", "guard-profile"),
        )
    }

    @Test
    fun notificationsOpenTheRelevantFeatureRoute() {
        assertEquals("parcels", notificationDestination("PARCEL", "parcel_received"))
        assertEquals("preapprovals", notificationDestination("USER", "visitor_pass_created"))
        assertEquals("visitors", notificationDestination("USER", "visitor_checked_in"))
        assertEquals(null, notificationDestination("USER", "account_updated"))
    }
}
