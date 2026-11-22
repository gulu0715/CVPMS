package com.example.cvpms

internal fun matchesRecordStatusFilter(
    route: String,
    role: String,
    selectedFilter: String,
    statusValue: String,
): Boolean {
    val status = statusValue.uppercase()
    return when {
        route == "notifications" -> when (selectedFilter) {
            "Unread" -> status == "UNREAD"
            "Read" -> status == "READ"
            else -> true
        }
        route == "parcels" && role == "RESIDENT" -> when (selectedFilter) {
            "Awaiting Collection" -> status == "AWAITING_COLLECTION"
            "Collected" -> status == "COLLECTED"
            else -> true
        }
        else -> when (selectedFilter) {
            "Pending" -> status.contains("PENDING") || status.contains("AWAITING")
            "Active" -> status == "ACTIVE" || status == "CHECKED_IN"
            "Completed" -> status in setOf("CHECKED_OUT", "COLLECTED", "USED")
            else -> true
        }
    }
}

internal fun notificationDestination(source: String, notificationType: String): String? = when {
    source.equals("PARCEL", ignoreCase = true) -> "parcels"
    notificationType.startsWith("visitor_pass_", ignoreCase = true) -> "preapprovals"
    notificationType.startsWith("visitor_", ignoreCase = true) -> "visitors"
    notificationType.contains("parcel", ignoreCase = true) -> "parcels"
    else -> null
}
