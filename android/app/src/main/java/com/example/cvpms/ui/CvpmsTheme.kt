package com.example.cvpms.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

private val Navy = Color(0xFF243746)
private val Teal = Color(0xFF287C78)
private val Background = Color(0xFFF5F7F8)
private val Ink = Color(0xFF202B33)
private val Muted = Color(0xFF65727A)

private val CvpmsColors = lightColorScheme(
    primary = Navy,
    onPrimary = Color.White,
    secondary = Teal,
    onSecondary = Color.White,
    background = Background,
    onBackground = Ink,
    surface = Color.White,
    onSurface = Ink,
    surfaceVariant = Color(0xFFE9EEF0),
    onSurfaceVariant = Muted,
    error = Color(0xFFB33A3A),
    onError = Color.White,
)

@Composable
fun CvpmsTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = CvpmsColors, content = content)
}
