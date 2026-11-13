# Native Android UI implementation status

## Baseline and safety rules

- Repository: `gulu0715/CVPMS`
- Package: `com.example.cvpms`
- Source baseline: uploaded `CVPMS-main (1).zip`, archive commit `210817d7514cd6bcfe829d704790a6506a7094af`; repository `main` was inspected against the same Android source before work began.
- Preserve `CvpmsApiClient`, `SupabaseApi`, `SecureSessionStore`, Supabase Auth, PostgREST, RLS and all existing role-checked RPC contracts.
- No mock records are inserted into the hosted database. No service-role key is placed in Android or Git.
- Existing six module names and three unique features remain unchanged.

## Implementation sequence

1. Design tokens and role dashboards.
2. Shared application shell, navigation and responsive layout.
3. User Account Management and Resident & Unit Management.
4. Visitor Record Management and Visitor Pre-Approval Management, including real camera QR scanning and one-time validation.
5. Parcel Receiving Management and Parcel Collection Management, including one-time OTP handling.
6. Household invitation and shared-unit workflows.
7. Loading, empty, error, offline and permission-denied states; accessibility and small-screen review.
8. Android CI, debug APK artifact, install and real-device acceptance.

## First native UI slice

- Added the premium property-management palette as shared native design tokens.
- Replaced the generic dashboard metric list with role-aware Admin, Guard and Resident metric cards.
- Metric values continue to come from `CvpmsApiClient.dashboard()` and its authenticated Supabase reads; the screen contains no demo business records.
- The dashboard is extracted to `ui/screens/DashboardScreen.kt`; the existing app shell and backend compatibility layer remain in place.

## Backend status observed during UI work

- Supabase project `cvpms-backend` is `ACTIVE_HEALTHY` (PostgreSQL 17.11, ap-southeast-1).
- Eleven migrations are applied, including the Android read models and atomic approval workflows.
- All 12 public business tables have RLS enabled. No anonymous table grants; protected writes use authenticated RPCs.
- At inspection time, `profiles` contained one row; all 11 other business tables were empty. This is a clean backend, not proof of real multi-role acceptance.
- No test users or seeded business records were created by this work.
- Security Advisor still reports authenticated-callable `SECURITY DEFINER` RPC entry points and leaked-password protection disabled. The RPCs are documented as intentional role-checked endpoints, but require real-user authorization testing and Auth hardening before production.

## Build / device acceptance

- The local build environment could not download Gradle 9.6.0 (`services.gradle.org` DNS unavailable); Android SDK is not installed in this environment.
- GitHub Actions must compile and package the APK. A successful CI build is still not a substitute for installation and testing on a physical Android device.
- Required real-device tests: sign up/sign in, session refresh/logout, Admin/Guard/Resident role isolation, CRUD/RPC success and denial, QR valid/expired/reused/revoked/network failure, OTP wrong/expired/locked/success, household invitation accept/revoke, and process recreation.
