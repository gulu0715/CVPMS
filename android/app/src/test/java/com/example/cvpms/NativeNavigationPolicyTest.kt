package com.example.cvpms

import com.example.cvpms.ui.navigation.NAVIGATION_RAIL_MIN_WIDTH_DP
import com.example.cvpms.ui.navigation.canNavigateToNativeRoute
import com.example.cvpms.ui.navigation.nativeNavigationRouteIds
import com.example.cvpms.ui.navigation.shouldUseNavigationRail

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NativeNavigationPolicyTest {
    @Test
    fun compactPhonesKeepBottomNavigation() {
        assertFalse(shouldUseNavigationRail(320))
        assertFalse(shouldUseNavigationRail(393))
        assertFalse(shouldUseNavigationRail(NAVIGATION_RAIL_MIN_WIDTH_DP - 1))
    }

    @Test
    fun expandedWindowsUseNavigationRailAtBreakpoint() {
        assertTrue(shouldUseNavigationRail(NAVIGATION_RAIL_MIN_WIDTH_DP))
        assertTrue(shouldUseNavigationRail(840))
        assertTrue(shouldUseNavigationRail(1024))
    }
}
