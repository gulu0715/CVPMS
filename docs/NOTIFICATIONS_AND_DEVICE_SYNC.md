# CVPMS Notification Sync and Device Time

## Behavior

CVPMS checks existing notification records after a successful login, when a saved session is restored during app startup, and whenever the app returns to the foreground.

- The Android app fetches the existing notifications read model once at those times.
- New unread notifications are posted through Android NotificationManager.
- Existing read notifications are not replayed as system alerts.
- A device-local ID ledger is scoped by Supabase Auth user ID to avoid duplicate alerts and cross-account leakage.
- If a notification is created while CVPMS is closed, it appears the next time that account opens the app.
- No periodic polling, background worker, Firebase project, FCM token, push Edge Function or Database Webhook is required.
- The in-app Notifications page remains available at any time.

This mode does not provide immediate notifications while the app is closed, in the background, or while the phone is locked. Android system notifications are triggered when the user logs in or brings CVPMS back to the foreground.

## Existing database

The app continues to read the existing:
- public.user_notifications
- public.parcel_notifications

No new table, column, migration or CVPMS entity is introduced. The existing 22-entity database design is unchanged.

## Android permission

Android 13 and later requires the user to grant notification permission. If permission is denied, the in-app Notifications page still works, but Android will not show system notification banners.

## Device-local time

Supabase timestamptz values remain unchanged. Android converts each returned instant to ZoneId.systemDefault() before display. Notification time, visitor expected/expiry time and existing visitor/parcel record timestamps use the device timezone formatter. Server values remain unchanged for sorting and expiry comparisons; no hard-coded UTC+8 adjustment is applied.

## Verification

From the android directory on Windows:

```powershell
gradlew.bat testDebugUnitTest assembleDebug
```

Install the APK, sign in, and test:
1. Create a new Visitor QR or trigger a new parcel/user notification.
2. Close CVPMS.
3. Open CVPMS again with the same account.
4. Confirm the new unread notification appears as an Android system notification.
5. Open CVPMS again without creating new notifications; confirm no duplicate alert appears.
6. Sign out and sign in with another account; confirm the previous account's alerts are not repeated.
