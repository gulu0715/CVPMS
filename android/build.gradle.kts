plugins {
    id("com.android.application") version "9.4.0" apply false
    // AGP 9.4 provides built-in Kotlin support; keep the Compose compiler on the same Kotlin 2.4.10 line.
    id("org.jetbrains.kotlin.plugin.compose") version "2.4.10" apply false
    id("com.google.gms.google-services") version "4.6.0" apply false
}
