# CVPMS — Community Visitor & Parcel Management System

Android-first community management application backed by Supabase.

## Project layout
- `android/` — Kotlin + Jetpack Compose Android application.
- `supabase/` — database migrations, verification SQL and setup notes.
- `docs/` — integration, RPC, build and [notification / FCM setup](docs/NOTIFICATIONS_AND_DEVICE_SYNC.md) documentation.

## Build
Open the `android/` directory in Android Studio, or run:

```bash
cd android
./gradlew clean testDebugUnitTest assembleDebug
```

The debug APK is generated at `android/app/build/outputs/apk/debug/app-debug.apk`.

## Supabase configuration
Set `SUPABASE_PUBLISHABLE_KEY` as a GitHub Actions repository secret for CI, or put it in the ignored `android/local.properties` file locally:

```properties
supabase.url=https://kungburtizbyaxiifkck.supabase.co
supabase.publishableKey=sb_publishable_REPLACE_WITH_YOUR_PROJECT_KEY
```

Never place a service-role key in the Android app or repository.

## CI
GitHub Actions compiles the Android debug APK and publishes it as a workflow artifact. The repository's source bundle is expanded into normal tracked folders by the bootstrap workflow on first build.
