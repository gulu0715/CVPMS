# Build / verification record

Date: 2026-11-11

## Completed in this task

- Inspected uploaded Android project structure and actual Gradle configuration.
- Replaced the Django Retrofit API client with Supabase Auth + PostgREST transport.
- Added publishable-key local configuration without inserting a real key into source.
- Kept Gradle / AGP / Android SDK versions as found in source: Gradle 9.6.0, AGP 9.4.0, compileSdk 35, minSdk 26, targetSdk 35, Java 17.
- Added the Android-support database migration to the already active Supabase project; the migration list now includes versions `20261110234639`, `20261110235708`, and `20261110235805`.
- Verified new RPCs are executable by `authenticated`, not executable by `anon`.
- Ran Supabase Health Advisor: no lints.
- Security Advisor: 20 warnings for authenticated-callable SECURITY DEFINER RPC functions. These are intentional API entry points with empty `search_path` and role / ownership checks; still require real-user authorization tests.
- Verified Kotlin source has no obvious parser-level syntax diagnostics using the available local Kotlin compiler. This is not equivalent to Android/Kotlin project compilation because AndroidX, Compose, Retrofit and Android SDK dependencies were not available to that standalone compiler.

## Not completed / blocked

Attempted `./gradlew :app:compileDebugKotlin --no-daemon`. The wrapper tried to download Gradle 9.6.0 from `services.gradle.org` but the environment could not resolve that host (`UnknownHostException`). No Android SDK was installed in this build environment (`ANDROID_HOME` and `ANDROID_SDK_ROOT` unset). Therefore Gradle Sync, Kotlin Android compile, APK build, emulator test and physical-device test were not executed.

## Required local verification

1. Add the real Supabase publishable key to `android/local.properties`.
2. Open the `android/` folder in Android Studio and run Gradle Sync.
3. Run `:app:compileDebugKotlin` or Build → Make Project.
4. Run on a phone and test Admin / Guard / Resident accounts separately.
5. Record any Gradle/Kotlin errors or API error JSON for the next repair pass. Never share the publishable key, passwords, or access/refresh tokens in screenshots/logs.
