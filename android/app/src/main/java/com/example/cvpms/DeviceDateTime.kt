package com.example.cvpms

import java.time.Instant
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter

private val CVPMS_DATE_TIME_FORMATTER: DateTimeFormatter =
    DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm")

/** Convert a timestamptz instant to the device timezone; never add a hard-coded offset. */
internal fun formatDeviceDateTime(
    value: String?,
    zoneId: ZoneId = ZoneId.systemDefault(),
): String {
    val raw = value?.trim().orEmpty()
    if (raw.isBlank()) return "-"

    val instant = runCatching { OffsetDateTime.parse(raw).toInstant() }
        .recoverCatching { Instant.parse(raw) }
        .getOrNull()
    if (instant != null) return instant.atZone(zoneId).format(CVPMS_DATE_TIME_FORMATTER)

    return runCatching {
        LocalDateTime.parse(raw.replace(' ', 'T')).format(CVPMS_DATE_TIME_FORMATTER)
    }.getOrElse { raw.replace('T', ' ').take(16).ifBlank { "-" } }
}
