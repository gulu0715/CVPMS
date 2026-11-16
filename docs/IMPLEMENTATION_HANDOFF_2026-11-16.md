# CVPMS Unified Implementation Handoff — 2026-11-16

**Product specification:** `docs/CONFIRMED_CHANGE_SPEC_2026-11-16.md`  
**Implementation branch:** `feature/unified-full-system`  
**Draft integration PR:** https://github.com/gulu0715/CVPMS/pull/3  
**Delivery model:** one integrated full-system release candidate; no user-facing staged releases.

This handoff reports observed source and verification state. It does not claim deployment or acceptance that has not happened.

## 1. Repository and branch

- Repository: `gulu0715/CVPMS`
- New branch created from the previous privacy/dashboard work so the complete change set is consolidated into one PR against `main`.
- PR #3 is open and Draft. It is not merged.
- Existing PR #1 and PR #2 remain Draft and were not merged.
- Main branch was not modified.
- CI workflow on this integration branch uses `contents: read` only and no automatic source-bundle push to `main`.
- CI now uses a concurrency group to cancel superseded PR builds.

## 2. Source changes made on this branch

### Registration and Unit Access Key
- New registration validator shared by App code and JVM tests.
- Required Resident fields: Full Name, Email, Phone, Password, Confirm Password and Unit Access Key.
- Client checks email format, strong password, confirm-password equality, phone presence, and 16/32-character key length.
- Updated `resident-registration` Edge Function supports:
  - `resolve_unit`: server-side key validation and Unit preview.
  - `register`: creates a separate Auth account, marks its profile active, assigns active equal Unit membership, then establishes the App session.
  - `change_unit`: resolves the target key and performs a server-side membership transition.
- Registration uses the trusted server Auth Admin API with email confirmation explicitly marked complete; no user-facing confirmation email is required. The service-role key remains server-side.
- Password change is handled by the authenticated Edge Function: it verifies the current access token, requires the existing password again, applies the same strong-password rules as registration, and performs the Auth Admin update server-side. The function does not send password reset email or SMS.
- Failure after Auth user creation attempts compensating deletion so a partial registration is not reported as successful.
- New migration creates server-generated 32-character hexadecimal Unit Access Keys from cryptographic randomness, stores salted hashes only, returns plaintext once at creation/rotation, and supports Admin rotate/revoke.
- A per-IP fingerprint rate-limit table/function protects public Edge Function key attempts.
- Unit key resolver RPC is service-role-only; anonymous/authenticated direct resolver access is revoked.
- Old global registration-key validation and household invitation paths are retired from the supported flow.
- Primary/Member membership hierarchy is removed from the active model; active membership is equal `member`.
- Resident household overview is now a read-only list of equal active Residents. No invitation or member-management privilege is returned.

### Parcel privacy and collection
- New migration adds per-parcel owner/share/credential model from the previous privacy foundation, plus Resident-owned OTP generation.
- Guard Receiving supports assigned and Unassigned parcels. Unassigned parcels are staff-only and produce no Resident notification; after assignment the selected Resident alone is notified.
- Guard Receiving creates the parcel and Owner notification but does not receive OTP plaintext.
- Parcel Owner or an active Delegate signs into CVPMS and generates their own personal OTP.
- Sharing creates the active share and notification only; the sharer never receives a Delegate's OTP.
- Owner can list every share on their parcel and revoke each share individually; revoke invalidates unused OTP, records Audit Log and notifies only the former Delegate.
- Owner's parcel history remains visible after Unit transfer based on `recipient_user_id`.
- Delegate access still requires active same-Unit membership and active share.
- Unit transfer revokes old household shares and unused Owner/Delegate credentials.
- Guard collector list and OTP verification are updated so the Owner can still collect their own parcel after a Unit transfer, while Delegates still require an active same-Unit share.
- Uncollected parcels remain attached to their original Unit after the Owner changes Unit; Owner history and Owner collection access are preserved, while old household shares and unused credentials are revoked. A management reassignment workflow is still needed if a parcel must be physically transferred to a different Unit.
- Successful collection keeps `collected_by` as the actual Resident and `verified_by` as the Guard/Admin session, then invalidates other unused credentials.
- OTP generation is restricted to parcels whose status is `received` or `notified`; returned/completed parcels cannot generate a fresh collection code.

### Android UI / workflow
- Unit create form no longer asks Admin to invent/type a key; the server generates it and the App displays it once.
- Unit workspace exposes key status plus Rotate/Revoke/Generate actions.
- Registration screen requires Phone and Confirm Password, and applies shared validation rules.
- Resident My Parcels and Shared With Me tabs are retained.
- Resident parcel cards expose personal OTP generation; Owners can share/revoke.
- Guard parcel receiving explicitly tells the Guard that the Owner generates the OTP personally.
- Guard Dashboard has direct Walk-in Visitor form, Receive Parcel form, visitor QR scanner launch and collection-verification selection/action.
- Admin Dashboard no longer has Pending Resident Approval as a workflow.
- Admin Residents records with one active Unit membership expose **Remove from Unit**. The server-side transaction ends that membership without deleting the Auth account, returns the Resident's pending parcels to the staff-only unassigned queue, revokes active shares and all related unused OTP credentials, rotates the Unit key (or revokes it for an inactive Unit), and writes an audit record. The new key is shown once to the Admin.
- Default navigation starts at Dashboard. Bottom navigation uses up to three pinned routes plus More.
- Fixed one Compose-localization call that was invoked from a non-Composable callback.

### Tests and CI
- Added `ResidentRegistrationValidator` pure validation helper.
- Added JVM unit tests for email validation, password strength, Confirm Password, 16/32-character key length, and required Phone.
- Updated the CI workflow to use read-only repository permission and cancel superseded builds.
- CI also builds the Debug APK and creates a SHA-256 checksum artifact after tests succeed.
- CI type-checks the resident-registration Edge Function using Deno.
- Added a SQL contract test for RLS, recipient-only notifications, notification read-state permissions, safe Receiving/Sharing RPC return values and legacy endpoint revocation.
- The SQL contract suite now contains 42 pgTAP assertions, including the Admin Remove-from-Unit RPC security contract, retirement of the legacy unit-wide OTP RPCs and the awaiting-only OTP-generation boundary.

## 3. Read-only inspection of active Supabase project

The connected project was inspected using read-only metadata tools only. No migration, SQL write, Edge Function deployment, user creation, key rotation, seed or cleanup was performed.

Observed facts at inspection:
- Project is active and healthy.
- Existing applied migrations included the original CVPMS migrations through `20261114014030 cvpms_resident_registration_access_key`.
- `profiles` default `account_status` is `pending`; the registration Edge Function explicitly updates the newly created profile to `active` before calling membership assignment.
- Existing `unit_memberships.membership_role` enum values are `primary` and `member`; the new migration changes existing rows to `member` and removes the one-active-primary index.
- Existing `registration_access_keys` in `app_private` did not yet have `unit_id`; the privacy foundation migration adds it.
- Existing parcel table had no `recipient_user_id` yet; the privacy foundation migration adds it.
- Existing DB had 24 residential units and zero unit memberships at inspection time. These are counts only; no records were changed.
- PostgreSQL 17 and the `pgcrypto` extension in schema `extensions` are present.

These live facts are used for compatibility review. They do not replace a staging migration test.

## 4. Not deployed / not yet verified

- `20261116090000_household_parcel_privacy_foundation.sql` remains source-only.
- `20261116150000_unified_registration_and_unit_keys.sql` remains source-only.
- Updated `resident-registration` Edge Function remains source-only.
- No production Supabase migration was applied.
- No production Edge Function was deployed.
- No current database rows were created, changed, revoked, or cleaned up by this work.
- No development Unit Key fixture script was run.
- No real Resident accounts were created for the new registration model.
- Baseline commit `e99f3cf58eb8fad4a186d8f841ac56cce62d8495` passed CI Run #43839799462 (all 17 steps); it produced Artifact `CVPMS-debug-apk-220` (Artifact ID `14212483309`) with SHA-256 `7ef79634383dcf2079ec5c2cb9d88ab6073cf0c9d9cd1896aa8151a10694437c`.
- That baseline Artifact is an intermediate candidate: the final follow-up commit further tightened OTP issuance and Unit-removal credential revocation. Do not label the baseline APK as the final version.
- The workflow run triggered by the latest handoff/source revision is the final verification gate; its exact head, result, artifact and checksum are to be reported from the latest PR #3 Actions run.
- CI success verifies source compilation, JVM tests, migration replay, SQL contract tests, database lint and Edge Function validation; it does not replace physical-device acceptance.
- No physical Android device acceptance has been performed.
- Forgot-password UX provides bilingual in-person management-assisted recovery instructions; no email/SMS reset message or anonymous reset token is generated. The actual management identity-verification/password-reset SOP and any Admin-issued temporary-password utility are not implemented and require operational/security approval.

## 5. Required release checks

### Schema and migration
- [ ] Review all SQL against the current live schema and expected prior migration order.
- [ ] Validate the latest Admin Remove-from-Unit and awaiting-only OTP refinements on the current final PR head.
- [ ] Validate both source migrations on an isolated staging database matching the project.
- [ ] Run Supabase security/performance advisors on the staging schema.
- [ ] Verify RLS for Owner history after Unit transfer and Delegate access after share revoke.
- [ ] Verify old approval, Primary-member and invitation RPCs are no longer executable by Resident clients.
- [ ] Verify the Unit Key 60-attempt/15-minute rate limit, bcrypt validation, rotation and revocation.
- [ ] Verify the safe replacement Receiving/Sharing RPCs are re-granted after first-migration cutover locks.

### App and backend tests
- [ ] Build all Android Kotlin sources.
- [ ] Run the newly added JVM validation tests.
- [ ] Add and run broader integration tests for registration compensation, Unit change, share/revoke and OTP verification.
- [ ] Verify all role Dashboard quick actions open the required workflow.
- [ ] Verify Camera permission/cancel/manual-token fallback.
- [ ] Verify My Parcels and Shared With Me filtering and personal Notification Inbox.
- [ ] Test invalid/expired/used/revoked/locked OTPs and duplicate collection.
- [ ] Test actual Owner and Delegate identity versus Guard verifier identity.

### Final delivery
- [ ] CI succeeds on the latest PR #3 head after the final source/documentation updates.
- [ ] Debug APK and SHA-256 checksum from that exact head are uploaded as artifacts.
- [ ] Test report and known limitations are included.
- [ ] Authorized real test accounts exercise the integrated workflows.
- [ ] Physical Android device acceptance succeeds.
- [ ] User separately authorizes any production migration/deployment and any PR merge.

## 6. Safety boundaries

- Do not merge PR #3 automatically.
- Do not apply SQL migrations to the hosted production Supabase database without separate explicit authorization.
- Do not deploy Edge Functions without separate explicit authorization.
- Do not clean up test or legacy records without a reviewed inventory and explicit authorization.
- Do not expose service-role keys or OTP plaintext in the App, logs, notifications or Git history.
- Do not present the Draft PR, an intermediate APK or a passing CI job as a completed physical-device release.
