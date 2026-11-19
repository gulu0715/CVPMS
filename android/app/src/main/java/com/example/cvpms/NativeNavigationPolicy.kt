package com.example.cvpms

/** Width threshold at which the app switches from bottom navigation to a navigation rail. */
internal const val NAVIGATION_RAIL_MIN_WIDTH_DP = 600

/** Pure layout policy so the responsive breakpoint can be regression-tested without Compose UI. */
internal fun shouldUseNavigationRail(availableWidthDp: Int): Boolean =
    availableWidthDp >= NAVIGATION_RAIL_MIN_WIDTH_DP
