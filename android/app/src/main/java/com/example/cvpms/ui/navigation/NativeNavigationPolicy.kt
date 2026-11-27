package com.example.cvpms.ui.navigation

/** Width threshold at which the app switches from bottom navigation to a navigation rail. */
internal const val NAVIGATION_RAIL_MIN_WIDTH_DP = 600

/** Pure layout policy so the responsive breakpoint can be regression-tested without Compose UI. */
internal fun shouldUseNavigationRail(availableWidthDp: Int): Boolean =
    availableWidthDp >= NAVIGATION_RAIL_MIN_WIDTH_DP

/**
 * Route inventory used by the active CvpmsNativeShell.
 * Keep role-specific access here so unit tests exercise the same menu that users see.
 */
internal fun nativeNavigationRouteIds(role: String): List<String> = when (role) {
    "ADMIN" -> listOf(
        "dashboard", "accounts", "units", "residents", "visitors",
        "preapprovals", "parcels", "collections", "notifications", "profile",
    )
    "GUARD" -> listOf(
        "dashboard", "units", "visitors", "qrvalidate",
        "parcels", "collections", "profile",
    )
    else -> listOf(
        "dashboard", "units", "household", "preapprovals", "visitors",
        "parcels", "collections", "notifications", "profile",
    )
}

/** Dashboard shortcuts and notification deep links obey the menu's role policy too. */
internal fun canNavigateToNativeRoute(role: String, route: String): Boolean =
    route in nativeNavigationRouteIds(role)
