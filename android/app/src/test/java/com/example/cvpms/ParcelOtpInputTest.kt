package com.example.cvpms

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ParcelOtpInputTest {
    @Test
    fun stripsSeparatorsAndNonDigits() {
        assertEquals("123456", normalizeOtpInput("12 3-4a5x6"))
    }

    @Test
    fun limitsInputToSixDigits() {
        assertEquals("123456", normalizeOtpInput("123456789"))
    }

    @Test
    fun acceptsOnlyExactlySixAsciiDigits() {
        assertTrue(isCompleteOtp("123456"))
        assertFalse(isCompleteOtp("12345"))
        assertFalse(isCompleteOtp("1234567"))
        assertFalse(isCompleteOtp("12a456"))
    }

    @Test
    fun rejectsNonAsciiNumerals() {
        assertEquals("", normalizeOtpInput("１２３４５６"))
        assertFalse(isCompleteOtp("１２３４５６"))
    }

    @Test
    fun handlesEmptyAndMixedInputSafely() {
        assertEquals("", normalizeOtpInput(""))
        assertEquals("246", normalizeOtpInput("2a4 6"))
        assertFalse(isCompleteOtp(""))
    }
}
