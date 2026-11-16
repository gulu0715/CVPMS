package com.example.cvpms.core.auth

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ResidentRegistrationValidatorTest {
    @Test
    fun acceptsValidEmailAndRejectsMalformedEmail() {
        assertTrue(ResidentRegistrationValidator.isValidEmail("resident@example.com"))
        assertTrue(ResidentRegistrationValidator.isValidEmail("  resident.one@example.com  "))
        assertFalse(ResidentRegistrationValidator.isValidEmail("resident@"))
        assertFalse(ResidentRegistrationValidator.isValidEmail("resident.example.com"))
    }

    @Test
    fun enforcesPasswordStrengthRules() {
        assertTrue(ResidentRegistrationValidator.isPasswordStrong("Resident#2026"))
        // "weak" contains a lowercase letter, so only four rules fail:
        // minimum length, uppercase, digit and symbol.
        assertEquals(4, ResidentRegistrationValidator.passwordProblems("weak").size)
        assertFalse(ResidentRegistrationValidator.isPasswordStrong("lowercase123!"))
        assertFalse(ResidentRegistrationValidator.isPasswordStrong("UPPERCASE123!"))
    }

    @Test
    fun confirmationMustMatchPassword() {
        assertTrue(ResidentRegistrationValidator.passwordsMatch("Resident#2026", "Resident#2026"))
        assertFalse(ResidentRegistrationValidator.passwordsMatch("Resident#2026", "Resident#2027"))
        assertFalse(ResidentRegistrationValidator.passwordsMatch("Resident#2026", ""))
    }

    @Test
    fun acceptsOnlySixteenOrThirtyTwoCharacterUnitKeys() {
        assertTrue(ResidentRegistrationValidator.isValidUnitAccessKeyLength("a".repeat(16)))
        assertTrue(ResidentRegistrationValidator.isValidUnitAccessKeyLength("a".repeat(32)))
        assertFalse(ResidentRegistrationValidator.isValidUnitAccessKeyLength("a".repeat(15)))
        assertFalse(ResidentRegistrationValidator.isValidUnitAccessKeyLength("a".repeat(17)))
    }

    @Test
    fun phoneIsRequiredForResidentRegistration() {
        val missing = ResidentRegistrationValidator.missingRequiredFields(
            fullName = "Resident",
            email = "resident@example.com",
            phone = "",
            password = "Resident#2026",
            confirmation = "Resident#2026",
            unitAccessKey = "a".repeat(32),
        )
        assertTrue(missing.contains("Phone Number"))
        assertEquals(1, missing.size)
    }

    @Test
    fun rejectsRegistrationWhenConfirmationOrUnitKeyIsInvalid() {
        val missing = ResidentRegistrationValidator.missingRequiredFields(
            fullName = "Resident",
            email = "resident@example.com",
            phone = "0123456789",
            password = "Resident#2026",
            confirmation = "Different#2026",
            unitAccessKey = "short",
        )
        assertTrue(missing.contains("matching Confirm Password"))
        assertTrue(missing.contains("16- or 32-character Unit Access Key"))
    }
}
