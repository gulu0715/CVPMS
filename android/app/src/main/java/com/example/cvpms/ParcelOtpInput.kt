package com.example.cvpms

/**
 * Normalizes a Resident/Delegate OTP entered by Guard without changing the backend contract.
 * Only ASCII digits are accepted because the server issues six-digit numeric codes.
 */
internal fun normalizeOtpInput(value: String): String =
    value.filter { it in '0'..'9' }.take(6)

internal fun isCompleteOtp(value: String): Boolean =
    value.length == 6 && value.all { it in '0'..'9' }
