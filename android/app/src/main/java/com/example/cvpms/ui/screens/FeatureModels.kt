package com.example.cvpms.ui.screens

/** Input metadata shared by feature route forms and their dialog components. */
internal data class FieldSpec(
    val key: String,
    val label: String,
    val initial: String = "",
    val secret: Boolean = false,
)
