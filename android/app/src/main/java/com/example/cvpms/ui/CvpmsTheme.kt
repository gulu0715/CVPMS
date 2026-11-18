package com.example.cvpms.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import com.example.cvpms.ui.theme.CvpmsTokens

private val CvpmsColors = lightColorScheme(
    primary = CvpmsTokens.Navy,
    onPrimary = Color.White,
    primaryContainer = CvpmsTokens.SoftBlue,
    onPrimaryContainer = CvpmsTokens.Navy,
    secondary = CvpmsTokens.Teal,
    onSecondary = Color.White,
    secondaryContainer = CvpmsTokens.SoftTeal,
    onSecondaryContainer = CvpmsTokens.Teal,
    tertiary = CvpmsTokens.Blue,
    onTertiary = Color.White,
    tertiaryContainer = CvpmsTokens.SoftAmber,
    onTertiaryContainer = CvpmsTokens.Warning,
    background = CvpmsTokens.Background,
    onBackground = CvpmsTokens.PrimaryText,
    surface = CvpmsTokens.Surface,
    onSurface = CvpmsTokens.PrimaryText,
    surfaceVariant = CvpmsTokens.SoftBlue,
    onSurfaceVariant = CvpmsTokens.SecondaryText,
    outline = CvpmsTokens.Border,
    error = CvpmsTokens.Error,
    onError = Color.White,
    errorContainer = CvpmsTokens.SoftRed,
)

@Composable
fun CvpmsTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = CvpmsColors, content = content)
}
