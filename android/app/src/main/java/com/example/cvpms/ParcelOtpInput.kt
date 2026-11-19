package com.example.cvpms

/**
 * Normalizes the Guard's manually entered parcel OTP without changing the server contract.
 * Only ASCII digits are accepted because the backend OTP is a six-digit numeric code.
 */
internal fun normalizeOtpInput(value: String): String =
    value.filter { it in '0'..'9' }.take(6)

internal fun isCompleteOtp(value: String): Boolean =
    value.length == 6 && value.all { it in '0'..'9' }
