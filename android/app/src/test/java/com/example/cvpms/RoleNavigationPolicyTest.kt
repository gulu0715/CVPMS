package com.example.cvpms

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RoleNavigationPolicyTest {
    @Test
    fun adminNativeMenuKeepsUnitAndResidentManagementAsSeparateModules() {
        val routes = nativeNavigationRouteIds("ADMIN")

        assertTrue(routes.containsAll(setOf(
            "accounts", "units", "residents", "visitors",
            "preapprovals", "parcels", "collections",
        )))
        assertEquals(routes.size, routes.toSet().size)
        assertTrue(routes.indexOf("units") != routes.indexOf("residents"))
    }

    @Test
    fun guardNativeMenuExposesGateAndParcelWorkflowsWithoutAdminModules() {
        val routes = nativeNavigationRouteIds("GUARD").toSet()

        assertTrue(routes.containsAll(setOf(
            "units", "visitors", "qrvalidate", "parcels", "collections",
        )))
        assertFalse(routes.contains("accounts"))
        assertFalse(routes.contains("residents"))
        assertFalse(routes.contains("household"))
    }

    @Test
    fun residentNativeMenuIncludesMyUnitAndHouseholdButNoStaffOperations() {
        val routes = nativeNavigationRouteIds("RESIDENT").toSet()

        assertTrue(routes.containsAll(setOf(
            "units", "household", "preapprovals", "visitors",
            "parcels", "collections", "notifications", "profile",
        )))
        assertFalse(routes.contains("accounts"))
        assertFalse(routes.contains("residents"))
        assertFalse(routes.contains("qrvalidate"))
    }
}
