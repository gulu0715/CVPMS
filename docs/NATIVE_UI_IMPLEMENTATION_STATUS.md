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

## Current CI gate (supersedes historical PR references)
- Canonical implementation is GitHub `main` only, as required by the current root `AGENTS.md`.
- PR #1 is merged. PR #9 is an older open Draft and is not the canonical development source; no new PR or parallel branch is used.
- `.github/workflows/android-ci.yml` is manual-only (`workflow_dispatch`). No combined status checks are attached to the latest native source HEAD `71262c48f0583bf7d15577251a01e1976cca4698`, and no PR-triggered workflow run is associated with it.
- Run **GitHub Actions → Android CI → Run workflow** on `main` to execute the configured Deno, disposable local Supabase, Android Gradle/JUnit, Emulator instrumentation and APK/checksum/artifact steps. The repository Actions secret `SUPABASE_PUBLISHABLE_KEY` is required. Local demo fixtures in this workflow are created only on the disposable local Supabase stack.
- The latest source commits have not yet been Android Gradle compiled or JUnit/instrumentation tested. A previous historical APK is not the final APK for current HEAD.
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


## 2026-11-29 visitor, parcel and profile retry-state slice on main

- Source HEAD: `17e40a2d729b0475da12ce8f62cee1830503b788`.
- `FeatureDialogs.kt` commit `8412077b965d0590d0d2dda9ab7671812958c8cd`: request-in-flight dialogs cannot be dismissed; cancel/revoke/confirm controls are disabled while busy. Assign Parcel Owner and Manage Parcel Shares show server errors; parcel-share revoke and Done controls are disabled during requests.
- `FeatureRecordComponents.kt` commit `6c1fcfa596dc511a98e9fb5a613fa64230624fac`: Change Unit, Edit Profile and Share Parcel display request errors and block dismissal while busy. Change Unit also blocks dismissal during server-side Unit-key resolution.
- `FeatureScreen.kt` commit `17e40a2d729b0475da12ce8f62cee1830503b788`: Visitor Checkout/Cancel, QR Regenerate, Parcel Owner Assignment, OTP Generation, Unit Key Rotate/Revoke, Parcel Share/Revoke, Change Password, Change Unit and Edit Profile retain their action state after failed requests. The QR/OTP/Unit-key flows verify that the expected secret payload was returned before clearing the action.
- Every operation continues to use the existing API adapter and server responses. No client-side success simulation or backend contract changes were introduced.
- Source inspection confirms the six module routes and three approved Unique Feature workflows remain present, but this is not end-to-end verification. Android compile, JUnit, Emulator, final APK and physical-device acceptance remain pending.

- Follow-up commits `906fa95bcab672087df7568d4660c0177eaa4a7c` and `71262c48f0583bf7d15577251a01e1976cca4698` make QR regeneration an explicit retryable confirmation action, so request failures do not relaunch on recomposition, and clear stale success feedback before parcel-share refresh.
