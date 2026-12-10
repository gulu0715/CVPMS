# CVPMS Notifications and Device Time

## Scope and database constraint

This change keeps the existing 22 CVPMS application entities and existing table columns. It does not add a notification table, FCM-token column, SQL migration, or another CVPMS entity.

The app uses the existing public.user_notifications and public.parcel_notifications records for both the in-app feed and phone alerts.

- Foreground: while the app is open, Android refreshes the existing notifications API every 10 seconds and posts a local Android notification for each new row.
- Background / locked screen / app swiped from Recents: Firebase Cloud Messaging (FCM) delivers a high-priority data message; the Android messaging service displays the same local notification.
- Foreground polling and FCM share a per-account notification-ID ledger stored on the device to prevent duplicate popups.
- FCM device tokens are stored in the authenticated Supabase Auth user's app_metadata.cvpms_fcm_tokens. No CVPMS PostgreSQL table or column is added.
- Android force-stop from Settings > Apps > CVPMS > Force stop is an operating-system restriction. Delivery is not guaranteed again until the user manually launches the app.

The Background/FCM path requires two Supabase Database Webhooks on the existing notification tables. These are event subscriptions, not new CVPMS data entities or table columns. If the requirement means no database-side configuration or objects of any kind, only the foreground path can be enabled; an app that is closed cannot observe a new database row without a server-side event delivery mechanism.

## 1. Configure Firebase

1. Open Firebase Console and create or select the CVPMS Firebase project.
2. Add Android app registrations for both application IDs:
   - com.example.cvpms (release application ID)
   - com.example.cvpms.debug (debug APK application ID; the Gradle debug build adds the .debug suffix).
3. Download the Firebase Android configuration file that includes the required Android clients.
4. Place it at android/app/google-services.json. This file is ignored by Git and must not be committed.
5. In Firebase Console > Project settings > Service accounts, generate a service-account JSON for this Firebase project.
6. Enable the Firebase Cloud Messaging API for the project.

The Google Services Gradle plugin is applied only when android/app/google-services.json exists. Without this file, the project can still compile against the Firebase library, but token registration and background delivery are not configured.

## 2. Configure Supabase Edge Function secrets

In Supabase Dashboard > Edge Functions > Secrets, configure:

- FCM_SERVICE_ACCOUNT_JSON: the complete Firebase service-account JSON.
- CVPMS_PUSH_WEBHOOK_SECRET: a newly generated random secret with at least 32 characters.

Do not put the Firebase service-account JSON, its private key, the webhook secret, the Supabase service-role key or any other server secret in Android code, GitHub or google-services.json.

The repository contains two Edge Functions:

- cvpms-device-token: requires an authenticated Supabase user JWT, checks that the CVPMS profile is active, and registers/unregisters the current Firebase device token in Auth app_metadata.
- cvpms-push-notification: validates the webhook secret, resolves the recipient of the existing notification row, and sends an FCM data message.

Supabase automatically provides SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY to Edge Functions. Never expose these values to the Android app.

## 3. Configure two Database Webhooks (existing tables only)

In Supabase Dashboard > Database > Webhooks, create the following two webhooks:

| Webhook name | Existing table | Event |
|---|---|---|
| cvpms-user-notification-push | public.user_notifications | INSERT |
| cvpms-parcel-notification-push | public.parcel_notifications | INSERT |

For both webhooks, select:
- Type: Supabase Edge Functions
- Function: cvpms-push-notification
- Method: POST
- HTTP header: x-cvpms-webhook-secret with the same value configured as CVPMS_PUSH_WEBHOOK_SECRET
- Content-Type: application/json

Do not enable UPDATE or DELETE events. Do not create a table, column, trigger migration or new CVPMS entity for this setup.

## 4. Build and verify Android

1. Confirm android/app/google-services.json exists locally.
2. Open android/ in Android Studio and sync Gradle.
3. Run gradlew.bat testDebugUnitTest assembleDebug from the android directory.
4. Install the generated debug APK on an Android device with Google Play services.
5. Allow the Android notification permission when requested.
6. Sign in. The app registers this device's current FCM token to that Supabase Auth account.
7. Keep CVPMS open and create a new Visitor QR or carry out a new parcel notification action. The local notification should appear within approximately 10 seconds.
8. Repeat with CVPMS in the background and the screen locked. The corresponding Database Webhook should send an FCM data message.
9. Tap the notification and confirm that CVPMS opens its Notifications page and the related record.
10. Sign out and sign in as another user on the same device. Confirm that notifications belonging to the previous user are not displayed.

## 5. Expected platform behavior

- App open: the foreground poller reads existing notification records and posts a local notification.
- App in background, screen locked or swiped away from Recents: FCM starts the registered messaging service and it posts a local notification.
- Notification permission denied: Android suppresses the system notification; the in-app notification feed remains available.
- App force-stopped from Android Settings: FCM delivery may be blocked until the user manually opens the app again.
- Device without Google Play services or without a valid Firebase configuration: foreground polling works; FCM background delivery does not.

## Device-local time handling

Supabase timestamptz values remain unchanged. Android converts the returned instant to ZoneId.systemDefault() before display. Notification time, visitor expected/expiry time and existing visitor/parcel record timestamps all use the device timezone formatter. Server timestamps remain unchanged for sorting and expiry comparisons; no hard-coded UTC+8 adjustment is applied.
