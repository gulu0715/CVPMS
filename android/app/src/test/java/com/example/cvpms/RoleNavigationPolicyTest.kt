package com.example.cvpms

import com.example.cvpms.ui.navigation.NAVIGATION_RAIL_MIN_WIDTH_DP
import com.example.cvpms.ui.navigation.canNavigateToNativeRoute
import com.example.cvpms.ui.navigation.nativeNavigationRouteIds
import com.example.cvpms.ui.navigation.shouldUseNavigationRail

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RoleNavigationPolicyTest {
    @Test
    fun adminNativeMenuExposesTheExactManagementRouteSet() {
        assertEquals(
            listOf(
                "dashboard", "accounts", "units", "residents", "visitors",
                "preapprovals", "parcels", "collections", "notifications", "profile",
            ),
            nativeNavigationRouteIds("ADMIN"),
        )
        assertTrue(canNavigateToNativeRoute("ADMIN", "units"))
        assertTrue(canNavigateToNativeRoute("ADMIN", "residents"))
    }

    @Test
    fun guardNativeMenuExposesOnlyGateAndParcelRoutes() {
        assertEquals(
            listOf(
                "dashboard", "units", "visitors", "qrvalidate",
                "parcels", "collections", "profile",
            ),
            nativeNavigationRouteIds("GUARD"),
        )
        assertTrue(canNavigateToNativeRoute("GUARD", "qrvalidate"))
        assertFalse(canNavigateToNativeRoute("GUARD", "accounts"))
        assertFalse(canNavigateToNativeRoute("GUARD", "residents"))
        assertFalse(canNavigateToNativeRoute("GUARD", "household"))
    }

    @Test
    fun residentNativeMenuExposesOnlyPersonalAndHouseholdRoutes() {
        assertEquals(
            listOf(
                "dashboard", "units", "household", "preapprovals", "visitors",
                "parcels", "collections", "notifications", "profile",
            ),
            nativeNavigationRouteIds("RESIDENT"),
        )
        assertTrue(canNavigateToNativeRoute("RESIDENT", "units"))
        assertTrue(canNavigateToNativeRoute("RESIDENT", "household"))
        assertFalse(canNavigateToNativeRoute("RESIDENT", "accounts"))
        assertFalse(canNavigateToNativeRoute("RESIDENT", "residents"))
        assertFalse(canNavigateToNativeRoute("RESIDENT", "qrvalidate"))
    }

    @Test
    fun unknownRoleFallsBackToResidentRoutesWithoutStaffAccess() {
        assertEquals(
            nativeNavigationRouteIds("RESIDENT"),
            nativeNavigationRouteIds("UNKNOWN"),
        )
        assertFalse(canNavigateToNativeRoute("UNKNOWN", "residents"))
        assertFalse(canNavigateToNativeRoute("UNKNOWN", "qrvalidate"))
    }
}
