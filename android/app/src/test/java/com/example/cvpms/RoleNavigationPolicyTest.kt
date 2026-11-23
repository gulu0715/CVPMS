package com.example.cvpms

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RoleNavigationPolicyTest {
    @Test
    fun adminCanNavigateToAllManagementModulesWithDistinctUnitAndResidentEntries() {
        val menu = navigationFor("ADMIN")
        val byRoute = menu.associateBy { it.route }

        assertTrue(byRoute.keys.containsAll(setOf(
            "accounts", "units", "residents", "visitors", "preapprovals", "parcels", "collections",
        )))
        assertTrue(byRoute.getValue("units").title == "Unit Management")
        assertTrue(byRoute.getValue("residents").title == "Resident Records")
        assertFalse(byRoute.getValue("units").title == byRoute.getValue("residents").title)
    }

    @Test
    fun guardMenuExposesGateWorkflowsButNotAdminResidentManagement() {
        val routes = navigationFor("GUARD").map { it.route }.toSet()
        assertTrue(routes.containsAll(setOf("units", "visitors", "qrvalidate", "parcels", "collections")))
        assertFalse(routes.contains("accounts"))
        assertFalse(routes.contains("residents"))
    }

    @Test
    fun residentMenuExposesResidentWorkflowsWithoutGuardOrAdminOperations() {
        val routes = navigationFor("RESIDENT").map { it.route }.toSet()
        assertTrue(routes.containsAll(setOf("units", "household", "preapprovals", "visitors", "parcels", "collections")))
        assertFalse(routes.contains("accounts"))
        assertFalse(routes.contains("qrvalidate"))
        assertFalse(routes.contains("residents"))
    }
}
