package com.example.cvpms

/**
 * Applies visible status filters to the normalized values returned by CvpmsApiClient.
 * Labels are module-specific rather than forcing unrelated records into a generic
 * Pending / Active / Completed lifecycle.
 */
internal fun matchesRecordStatusFilter(
    route: String,
    role: String,
    selectedFilter: String,
    statusValue: String,
): Boolean {
    val status = statusValue.uppercase()
    return when (route) {
        "notifications" -> when (selectedFilter) {
            "Unread" -> status == "UNREAD"
            "Read" -> status == "READ"
            else -> true
        }
        "accounts", "residents" -> when (selectedFilter) {
            "Pending Approval" -> status in setOf("PENDING", "PENDING_APPROVAL")
            "Active" -> status == "ACTIVE"
            "Inactive" -> status == "SUSPENDED"
            "Rejected" -> status == "REJECTED"
            else -> true
        }
        "units" -> when (selectedFilter) {
            "Active" -> status == "ACTIVE"
            "Inactive" -> status == "INACTIVE"
            else -> true
        }
        "visitors" -> when (selectedFilter) {
            "Checked In" -> status == "CHECKED_IN"
            "Checked Out" -> status == "CHECKED_OUT"
            else -> true
        }
        "preapprovals" -> when (selectedFilter) {
            "Pending" -> status == "PENDING"
            "Active" -> status == "ACTIVE"
            "Used" -> status == "USED"
            "Expired" -> status == "EXPIRED"
            "Cancelled" -> status == "CANCELLED"
            "Rejected" -> status == "REJECTED"
            else -> true
        }
        "parcels" -> when (selectedFilter) {
            "Awaiting Collection" -> status == "AWAITING_COLLECTION"
            "Collected" -> status == "COLLECTED"
            "Returned" -> status == "RETURNED"
            else -> true
        }
        "collections" -> when (selectedFilter) {
            "Awaiting Collection" -> status == "AWAITING_COLLECTION"
            "Collected" -> status == "COLLECTED"
            else -> true
        }
        else -> true
    }
}

/** SUSPENDED is persisted by the backend; Admin cards display it as Inactive. */
internal fun accountStatusDisplayLabel(statusValue: String): String =
    if (statusValue.equals("SUSPENDED", ignoreCase = true)) "Inactive" else statusValue

internal fun notificationDestination(source: String, notificationType: String): String? = when {
    source.equals("PARCEL", ignoreCase = true) -> "parcels"
    notificationType.startsWith("visitor_pass_", ignoreCase = true) -> "preapprovals"
    notificationType.startsWith("visitor_", ignoreCase = true) -> "visitors"
    notificationType.contains("parcel", ignoreCase = true) -> "parcels"
    else -> null
}
