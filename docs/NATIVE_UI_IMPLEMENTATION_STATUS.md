# Native Android UI implementation status

## Accepted UI source of truth
- Accepted visual and interaction reference: user-supplied `magicpath-project.zip`.
- MagicPath project: `CVPMS — Premium Android UI/UX Concepts (Copy)` (`471943605536301056`).
- Component: `CVPMS Role-Based Mobile Dashboard Prototype` (`471943605536301058`), generated name `steady-stream-5971`, revision `471943605536301057`.
- The ZIP passed archive integrity testing; its generated TSX was checked against the active component source. This is the accepted project snapshot for the migration.
- The React/TypeScript source is a design reference only. The shipped Android UI remains Kotlin + Jetpack Compose.

## Preserve the existing backend
- Repository: `gulu0715/CVPMS`; package: `com.example.cvpms`.
- Keep `CvpmsApiClient`, `SupabaseApi`, `SecureSessionStore`, Supabase Auth, authenticated PostgREST reads, RLS and existing role-checked RPC contracts.
- No fake business records are written to the hosted Supabase project. Dashboard metrics and list records come from authenticated Supabase responses. CI uses a guarded disposable local Supabase stack for integration fixtures only.
- No service-role key is included in Android or Git.
- The six functional module names and three unique feature workflows remain unchanged.

## Native UI slice wired in this PR
1. Premium sign-in / resident registration screen; reuses existing Auth endpoints and secure session storage.
2. Role-aware native application shell with branded header, bottom navigation and More sheet.
3. Admin, Guard and Resident dashboards with API-backed metric cards and role-specific quick access.
4. Shared premium record cards, status badges, feedback and empty states for the six modules and related routes.
5. Visitor QR validation screen with ZXing camera scan and manual token fallback; acceptance still depends on the existing backend validation response.
6. Household and Profile screens support equal Unit membership and privacy-first parcel sharing. Residents join with the server-issued Unit Access Key; legacy invitation and member-to-member management RPC paths are disabled under the approved full-system specification.

## Route and API mapping
- Admin: dashboard, accounts/approvals, residents, units, visitors, pre-approvals, parcels, collections, notifications and profile.
- Guard: dashboard, read-only units, visitors, QR validation, parcels, collections and profile.
- Resident: dashboard, My Unit, household, pre-approvals, visitors, parcels, collections and profile.
- Admin approvals remain inside the existing Accounts workflow because the backend exposes the current approval operations through the existing account API adapter.
- Notifications remain Admin-only, matching the current API scope.

## Validation boundary
- Previous foundations/dashboard PR CI run `43410253510` passed. This UI migration needs its own PR CI run before it is called build-verified.
- CI does not replace physical Android device acceptance. Multi-role sign-in, RLS, real RPC success/denial, camera permission and OTP/invitation workflows still require authorised test accounts and device testing.
- Do not claim physical-device testing unless it has occurred.

## Latest implementation slice
- Premium sign-in and resident registration remain wired to the existing `auth/login/`, `auth/register/`, `auth/me/` and `auth/logout/` adapters; sessions continue to be persisted by `SecureSessionStore`.
- Role-based application navigation uses a branded mobile header, role-specific bottom navigation and a More sheet.
- Dashboard metrics use the current role-specific API response; Quick Access cards navigate only to routes exposed for that user's role.
- Six module list routes share native record cards and status badges while retaining the original route-specific create/update/approval/collection handlers.
- Visitor QR validation uses the existing ZXing camera dependency plus manual token entry, and calls the existing server-side one-time validation API. The UI does not approve entry locally.
- Household and Profile pages now use the accepted navy/teal card system and continue to use the existing household and Auth operations.
- Parcel collection OTP confirmation remains a server-verified action; the client does not mark parcels collected before a successful RPC response.

## Current CI gate
- Latest implementation is on `feature/native-compose-premium-ui` and PR #1 remains a draft.
- A first CI pass exposed a missing Dashboard callback parameter; this was corrected and the build/test workflow has been rerun on the updated head.
- No APK is considered deliverable until the latest head completes CI, produces the checksum and uploads the artifact.
- Real-device validation remains outstanding.


## 2026-11-19 responsive navigation and permission regression
- This continuation is aligned with the approved unified full-system baseline merged to `main` through PR #3 on 2026-11-18. The three approved unique features are Independent Household Accounts & Privacy-First Parcel Sharing, QR-Based Visitor Pass with Expiry & One-Time Validation, and OTP-Based Parcel Collection Verification with Delegated Pickup.
- The shared Compose shell switches from bottom navigation to Material 3 NavigationRail at 600dp and above. Role-specific destinations and More remain unchanged.
- Guard QR scanning requests Android CAMERA runtime permission before launching the existing ZXing scanner. Denial and cancellation are bilingual; manual one-time-token entry remains available. Server-side QR validation remains authoritative.
- Parcel OTP input normalization is extracted into a pure Kotlin helper and covered by JUnit tests for separators, non-digits, six-digit limit, ASCII-only input and completeness. The existing owner/delegate/collector/Guard RPC contract is unchanged.
- Retained `supabase/test_seed.sql` as a disposable local CI fixture dependency. `supabase/seed_demo_data.sh` now independently rejects non-local Supabase API URLs and non-local PostgreSQL connection strings before creating demo Auth users or business records; no hosted business records are seeded.
- No hosted migrations, RPC definitions, RLS policies, Auth settings, user accounts, Unit Access Keys, OTPs or business records were changed by this Android continuation.
- CI must compile and run both navigation and OTP tests on this exact head before the slice is considered verified.

- CI run #278 exposed the fixture dependency after the legacy SQL file was removed. The SQL fixture is restored only for the guarded local Supabase test stack; the seed script now validates both API and database hosts before any fixture creation.


## 2026-11-19 bilingual QR/OTP server feedback and CI #280
- QR validation now translates the existing server result codes for expired/reused passes, cancelled approvals, role denial and network failure; it does not decide pass validity locally.
- Parcel collection now translates the existing `guard_verify_parcel_collection_otp` outcomes for wrong, expired, locked, revoked, reused and unauthorized Owner/Delegate credentials. The dialog remains open on failure; the server remains authoritative for failed-attempt counting and collection.
- Added five JUnit test methods for QR/OTP error localization and English/unknown-message fallback.
- Cleaned four non-blocking Kotlin warnings: auto-mirrored navigation icons, the duplicated Dashboard quick-title branch and the current Material 3 progress-indicator overload.
- CI #280 passed on 2026-11-19: 84 pgTAP assertions, six Deno tests, Android Gradle `testDebugUnitTest assembleDebug`, APK checksum and source/APK artifact upload. This verifies the responsive navigation, camera-permission and OTP-input test slice on head `8590a8e`; the next localization slice requires a new CI run.
- No RPC, migration, RLS, role logic, Auth setting or hosted business record was changed.
