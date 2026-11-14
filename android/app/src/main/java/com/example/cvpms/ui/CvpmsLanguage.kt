package com.example.cvpms

import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf

/** App-wide language preference. English is the default; Chinese can be selected at runtime. */
val LocalCvpmsLanguage = compositionLocalOf { "en" }

@Composable
internal fun tx(english: String, chinese: String): String =
    if (LocalCvpmsLanguage.current == "zh") chinese else english
