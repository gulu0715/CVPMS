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
- No fake business records are written to hosted Supabase. Dashboard metrics and list records come from authenticated Supabase responses. CI fixtures run only on a guarded disposable local Supabase stack.
- No service-role key is included in Android or Git.
- The six functional module names and three unique feature workflows remain unchanged.

## Native UI slice wired in this PR
1. Premium sign-in / resident registration screen; reuses existing Auth endpoints and secure session storage.
2. Role-aware native application shell with branded header, bottom navigation and More sheet.
3. Admin, Guard and Resident dashboards with API-backed metric cards and role-specific quick access.
4. Shared premium record cards, status badges, feedback and empty states for the six modules and related routes.
5. Visitor QR validation screen with ZXing camera scan and manual token fallback; acceptance still depends on the existing backend validation response.
6. Household and Profile screens follow the approved independent-account model: Residents join Units with server-issued Unit Access Keys; household membership is equal and parcel access is shared explicitly per Resident. Legacy invitation/member-to-member RPCs are retired.

## Route and API mapping
- Admin: dashboard, accounts/approvals, residents, units, visitors, pre-approvals, parcels, collections, notifications and profile.
- Guard: dashboard, read-only units, visitors, QR validation, parcels, collections and profile.
- Resident: dashboard, My Unit, household, pre-approvals, visitors, parcels, collections and profile.
- Admin approvals remain inside the existing Accounts workflow because the backend exposes the current approval operations through the existing account API adapter.
- Notifications remain Admin-only, matching the current API scope.

## Validation boundary
- Previous foundations/dashboard PR CI run `43410253510` passed. This UI migration needs its own PR CI run before it is called build-verified.
- CI does not replace physical Android device acceptance. Multi-role sign-in, RLS, real RPC success/denial, camera permission, Unit Access Key registration, parcel share/revoke and Owner/Delegate OTP workflows still require authorised test accounts and device testing.
- Do not claim physical-device testing unless it has occurred.

## Latest implementation slice
- Premium sign-in and resident registration remain wired to the existing `auth/login/`, `auth/register/`, `auth/me/` and `auth/logout/` adapters; sessions continue to be persisted by `SecureSessionStore`.
- Role-based application navigation uses a branded mobile header, role-specific bottom navigation and a More sheet.
- Dashboard metrics use the current role-specific API response; Quick Access cards navigate only to routes exposed for that user's role.
- Six module list routes share native record cards and status badges while retaining the original route-specific create/update/approval/collection handlers.
- Visitor QR validation uses the existing ZXing camera dependency plus manual token entry, and calls the existing server-side one-time validation API. The UI does not approve entry locally.
- Household and Profile pages use the accepted navy/teal card system with independent Resident accounts, same-Unit membership and privacy-first parcel sharing. Unit Access Key registration replaces the retired invitation workflow.
- Parcel collection OTP confirmation remains a server-verified action; the client does not mark parcels collected before a successful RPC response.

## Current CI gate
- Latest implementation is on `feature/native-compose-premium-ui` and PR #1 remains a draft.
- A first CI pass exposed a missing Dashboard callback parameter; this was corrected and the build/test workflow has been rerun on the updated head.
- No APK is considered deliverable until the latest head completes CI, produces the checksum and uploads the artifact.
- Real-device validation remains outstanding.


## 2026-11-19 current native continuation on PR #4 baseline
- The branch is synchronized to the current `main` baseline, including the merged 3NF parcel/privacy migration from PR #4. This app continuation does not alter that migration or any RPC/RLS/Auth setting.
- The approved household feature is Independent Household Accounts & Privacy-First Parcel Sharing: equal Unit membership via server-issued Unit Access Key and explicit parcel share/revoke. The older invitation acceptance/revocation RPCs are retired by the current backend baseline and are not reintroduced.
- Compose navigation uses Bottom Navigation on compact widths and Material 3 NavigationRail at 600dp and above.
- QR validation requests Android CAMERA runtime permission before launching ZXing. Denial/cancellation is bilingual; manual token entry remains available. The server validates expiry, approval status and one-time use.
- Parcel OTP and parcel-share feedback maps current 3NF RPC outcomes, including `collector_not_owner_or_active_delegate`, `collector_account_not_active`, `parcel_has_no_owner`, expiry, lockout, revocation and already-used states. Unknown server messages remain visible.
- Parcel OTP input normalization is covered by JUnit tests. Server-side credential, Owner/Delegate relationship and Guard verifier checks remain authoritative.
- The local fixture script validates both the Supabase API URL and PostgreSQL URL are localhost before creating demo Auth accounts or sample records. Hosted Supabase is never seeded.
- CI #280 passed on 2026-11-19: 84 pgTAP assertions, six Deno tests, Android Gradle unit tests and Debug APK assembly, checksum and artifact upload. That run tested the PR #4 3NF migration through the PR merge ref; the new post-#280 localization and latest-main sync still require a fresh CI run.
- No physical-device acceptance has been claimed.
