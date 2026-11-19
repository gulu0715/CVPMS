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
- No business data is fabricated or seeded. Dashboard metrics and list records continue to come from authenticated Supabase responses.
- No service-role key is included in Android or Git.
- The six functional module names and three unique feature workflows remain unchanged.

## Native UI slice wired in this PR
1. Premium sign-in / resident registration screen; reuses existing Auth endpoints and secure session storage.
2. Role-aware native application shell with branded header, bottom navigation and More sheet.
3. Admin, Guard and Resident dashboards with API-backed metric cards and role-specific quick access.
4. Shared premium record cards, status badges, feedback and empty states for the six modules and related routes.
5. Visitor QR validation screen with ZXing camera scan and manual token fallback; acceptance still depends on the existing backend validation response.
6. Household and Profile screens now use the shared status/feedback components while retaining their existing invitation/member/profile actions.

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

## 2026-11-18 responsive navigation slice
- The shared Compose shell now measures available window width and switches to a Material 3 NavigationRail at 600dp and above; compact phone widths retain the bottom NavigationBar.
- Both navigation modes preserve the existing role-specific pinned routes and More sheet. All destinations still enter the same FeatureScreen and existing CvpmsApiClient-backed workflows.
- Added a pure navigation-width policy and JUnit tests for compact phone widths, the 600dp breakpoint, and expanded tablet/window widths.
- This is a UI navigation change only. It does not change role authorization, Supabase endpoints, RLS, RPC contracts, or hosted records.
- CI for the new head must run the Android compile and execute the new unit tests before this slice is considered verified.

## 2026-11-19 QR permission and OTP input regression slice
- Guard QR scanning now checks the Android CAMERA runtime permission before launching the existing ZXing scanner. A denied permission produces bilingual guidance and preserves manual one-time-token entry; scan cancellation is also bilingual.
- Parcel OTP input normalization remains client-side formatting only: ASCII digits are retained and capped at six characters. Server-side verification, expiry, failed-attempt counting and lockout remain authoritative through the existing `guard_verify_parcel_otp` RPC adapter.
- Extracted OTP input normalization/completeness into a pure Kotlin helper and added JUnit coverage for separators, non-digits, six-digit length, ASCII-only input and empty input.
- No endpoint, RPC argument, database schema, RLS, role rule, hosted record, or Auth setting was changed.
- The new camera-permission and OTP unit-test slice requires a fresh Android CI run on this exact head; earlier CI results do not verify it.
