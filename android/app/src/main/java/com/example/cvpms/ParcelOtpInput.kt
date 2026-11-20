package com.example.cvpms

/** Client-side formatting only; server-side credential verification remains authoritative. */
internal fun normalizeOtpInput(value: String): String =
    value.filter { it in '0'..'9' }.take(6)

internal fun isCompleteOtp(value: String): Boolean =
    value.length == 6 && value.all { it in '0'..'9' }
