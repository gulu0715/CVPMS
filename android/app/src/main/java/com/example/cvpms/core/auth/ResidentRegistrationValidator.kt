package com.example.cvpms.core.auth

/**
 * Pure validation rules shared by the Resident registration screen and JVM unit tests.
 * The server remains authoritative; these checks provide immediate App feedback.
 */
object ResidentRegistrationValidator {
    fun isValidEmail(value: String): Boolean {
        val email = value.trim()
        return email.matches(Regex("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$"))
    }

    fun passwordProblems(password: String): List<String> = buildList {
        if (password.length < 8) add("Use at least 8 characters.")
        if (password.none { it.isLowerCase() }) add("Add a lowercase letter.")
        if (password.none { it.isUpperCase() }) add("Add an uppercase letter.")
        if (password.none { it.isDigit() }) add("Add a number.")
        if (password.none { !it.isLetterOrDigit() }) add("Add a symbol.")
    }

    fun isPasswordStrong(password: String): Boolean = passwordProblems(password).isEmpty()

    fun passwordsMatch(password: String, confirmation: String): Boolean =
        confirmation.isNotEmpty() && password == confirmation

    fun isValidUnitAccessKeyLength(value: String): Boolean =
        value.trim().length == 16 || value.trim().length == 32

    fun missingRequiredFields(
        fullName: String,
        email: String,
        phone: String,
        password: String,
        confirmation: String,
        unitAccessKey: String,
    ): List<String> = buildList {
        if (fullName.isBlank()) add("Full Name")
        if (!isValidEmail(email)) add("valid Email Address")
        if (phone.isBlank()) add("Phone Number")
        if (!isPasswordStrong(password)) add("strong Password")
        if (!passwordsMatch(password, confirmation)) add("matching Confirm Password")
        if (!isValidUnitAccessKeyLength(unitAccessKey)) add("16- or 32-character Unit Access Key")
    }
}
