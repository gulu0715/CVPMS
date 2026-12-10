# CVPMS Implementation Status

**Updated:** 2026-12-02  
**Canonical source:** GitHub `main` only  
**Product baseline:** `docs/CONFIRMED_CHANGE_SPEC_2026-11-16.md`

## Source and workflow

- PR #10 (22-entity normalization and application/API alignment) was merged into `main` as `008329744f6275d97853185e2e24cc721b321591`.
- Subsequent commits aligned the 34 migration filenames with the actual production migration versions and documented the single-`main` workflow.
- Future implementation is directly on `main`; do not create new feature branches or PRs unless the user explicitly asks.
- Both GitHub Actions workflows are manual-only (`workflow_dispatch`). Android APK builds are performed locally, not automatically by Actions.

## Hosted Supabase deployment

Project: `cvpms-backend` (`kungburtizbyaxiifkck`), ACTIVE_HEALTHY, PostgreSQL 17.11.

- The 34 PR migrations were applied to hosted Supabase in order on 2026-11-27.
- The migration versions recorded by Supabase are mirrored exactly by the 34 filenames in `supabase/migrations/`; the local/remote version comparison found zero mismatches.
- The final model has 22 application entities with their target-named primary keys. Legacy relationship columns and the retired `app_private.unit_access_key_rate_limits` table are absent.
- Hosted `resident-registration` Edge Function is deployed at version 7 and ACTIVE, with `verify_jwt=false` as required by its existing request-level authentication flow.

## Preserved production data snapshot after migration

- Profiles: 17
- Residential Units: 24
- Unit Memberships: 14
- Visitor PreApprovals: 16
- Visitor Passes: 10
- Visitor Records: 11
- Parcel Records: 21
- Parcel Receivers: 21
- Parcel Recipients: 20 (one unassigned Parcel has no recipient)
- Parcel Collections: 6
- Parcel Collection Credentials: 5
- Parcel Notifications: 19
- Parcel Shares: 4
- User Notifications: 6
- Audit Logs: 44
- Registration Access Keys: 26 total, 23 active

Post-migration integrity checks found no missing target primary keys, no broken Profile/Unit/Parcel/Key foreign-key references, no duplicate active Unit keys, no Resident with multiple active Unit memberships, and no remaining legacy relationship columns. Normalized child counts match their source records, including 11 visitor check-ins, 6 visitor check-outs, 21 parcel receivers and 6 collector/verifier pairs. Existing production data was not reseeded or reset.

## Verification boundaries

1. **Source:** merged and committed to `main`.
2. **Hosted schema:** 34 migrations applied; structural, FK, PK, legacy-column and row-preservation checks passed.
3. **Edge Function:** version 7 deployed and ACTIVE.
4. **Database automated tests:** pgTAP / full role-workflow tests have not been executed against production and must be run on an isolated local Supabase stack.
5. **Android:** latest Debug APK build, Kotlin unit tests, emulator smoke tests and physical-device acceptance have not yet been verified.

## Remaining review items

- Supabase security advisor reports 25 authenticated-callable SECURITY DEFINER RPCs. These are intended API functions with internal role/ownership checks, but their runtime authorization tests remain part of acceptance.
- Supabase reports the private key table as RLS-enabled with no policies; it remains in the non-exposed `app_private` schema.
- Auth leaked-password protection is disabled and should be reviewed in project Auth settings.
- Performance advisor reports three unindexed foreign keys: `audit_logs.profiles_id`, `parcel_notifications.parcels_id`, and `visitor_records.visitor_pre_approvals_id`. These are informational performance findings, not failed integrity checks.

Never claim Android build, pgTAP, emulator, or physical-device acceptance from source inspection or hosted schema checks alone.
## 2026-11-28 native Android continuation

- Canonical source is `main`; the native code change is commit `b8e319fcbacde9945e2028365df10a83fb2c97f7`.
- Admin account approval, activation/deactivation, Resident block/unblock, Resident removal from Unit, and Unit activation/deactivation confirmation actions now retain their dialog after an unsuccessful API/RPC response. The dialog displays the returned error, disables duplicate confirmation and dismissal while the request is in flight, and closes only after success.
- Account actions use the explicit `auth_user_id` read-model field; Unit and Profile identifiers remain distinct. The PATCH helper now returns an explicit success result and always clears its busy state in `finally`.
- This is a source change only. No Android Gradle build, JUnit run, Emulator test or APK was executed for this commit.
- The current Android CI workflow is intentionally `workflow_dispatch`-only under `AGENTS.md`. No workflow run or status check exists for this commit yet. To obtain the required Android gate, run **Actions → Android CI → Run workflow** against `main`; the workflow also requires the repository's `SUPABASE_PUBLISHABLE_KEY` Actions secret.
- PR #1 is already merged. The older open Draft PR #9 is substantially behind current `main` and is not the canonical implementation; the repository's current single-`main` policy is being followed. No PR was merged or rewritten in this run.
- No Hosted Supabase schema, data, RLS, RPC, grants, Auth settings, test accounts, OTPs or notifications were changed.


## 2026-11-29 native Android visitor, parcel and profile action recovery

- Canonical source remains `main`. Latest source HEAD for this slice is `71262c48f0583bf7d15577251a01e1976cca4698`.
- `FeatureDialogs.kt` (`8412077`) now prevents walk-in visitor, visitor pass, parcel receive, generic form, OTP collection, parcel owner, parcel-share and password dialogs from being dismissed while their request is in flight. Parcel owner and parcel-share dialogs also show server errors and disable repeat actions while busy.
- `FeatureRecordComponents.kt` (`6c1fcfa`) now surfaces API errors in Change Unit, Edit Profile and Share Parcel dialogs; their dismiss controls are disabled while a request or Unit-key resolution is in progress.
- `FeatureScreen.kt` (`17e40a2`) now closes visitor checkout/cancel, parcel owner assignment, parcel share/revoke, Unit key revoke, OTP generation, password change, Unit change and profile edit only after the existing API helper reports success. QR regeneration and OTP/Unit-key generation also require the expected one-time payload to be returned before the action dialog is cleared. Parcel-share revoke refreshes the server share list only after successful revocation.
- Follow-up commits `906fa95` and `71262c4` move QR regeneration into an explicit busy/error-aware confirmation dialog, preventing a failed request from being relaunched on every recomposition; successful share revocation clears the prior success message before refreshing the share list.
- Confirm dialogs now receive the shared busy/error state for the affected Visitor and Parcel operations. Failure responses remain visible and the original action can be retried.
- All operations continue through the existing `CvpmsApiClient` endpoints. No Supabase RPC signatures, PostgREST read contracts, role checks, RLS policies, migrations, grants, Auth settings or backend services were changed.
- This is source-only verification. No Android Gradle compile, JUnit, Emulator instrumentation run or APK build was executed for HEAD `71262c4`.
- The current `.github/workflows/android-ci.yml` remains `workflow_dispatch`-only. The combined commit status for `17e40a2` has no checks, and no PR-triggered workflow run is associated with that commit. The workflow is not automatically dispatched. Run **GitHub Actions → Android CI → Run workflow** on `main` to execute the gate; the repository Actions secret `SUPABASE_PUBLISHABLE_KEY` must be configured. The workflow's demo fixtures are created only in its disposable local Supabase stack, not in the hosted project.
- PR #1 is merged. PR #9 remains an older open Draft and is not the canonical development source; current work follows the repository's single-`main` policy. No PR was merged, closed or rewritten in this run.
- Final APK, APK SHA-256, Emulator acceptance and physical-device acceptance remain outstanding. No hosted Supabase business records or test accounts were created or changed.


## 2026-11-29 Admin details and optional input handling

- Admin account detail expansion now keys off `auth_user_id`, because the account read model intentionally does not expose a generic `id`. Missing identities remain collapsed and cannot leave a details row permanently expanded.
- Generic form fields now declare required/optional state explicitly rather than inferring it from the English label. Empty optional fields are included in the submitted JSON as explicit `null` values.
- Visitor phone, vehicle plate, purpose, parcel tracking number and description use a consistent blank-to-NULL path. Profile phone can also be cleared to SQL NULL.
- Residential Unit Floor label is optional at the UI, API and database RPC layers. The hosted `admin_create_unit_with_generated_key` function was updated to accept NULL/blank floor labels while keeping Block and Unit number required.
- A Kotlin regression test covers Admin detail identity, missing IDs, required-field validation, and explicit NULL serialization for optional fields.
- Android Gradle build and device acceptance remain pending; no automated test result is claimed until executed locally.


## 2026-11-29 Guard optional input end-to-end repair

- Guard walk-in visitor optional fields (phone, vehicle plate and purpose) remain optional; their Android submit gate checks only the resolved Unit and visitor name.
- Guard parcel receiving now treats courier company, parcel label, tracking number and description as optional. The submit gate requires a resolved Unit and an explicit recipient choice (Resident or the staff-only unassigned queue), not optional parcel metadata.
- Guard Android payload builders include blank optional text fields as explicit JSON `null`. The API maps courier company and parcel label through the same blank-to-SQL-NULL conversion already used for tracking number and description.
- Hosted Supabase inspection found the root database defect: `app_private.populate_parcel_label()` used the retired `NEW.id` field after the 3NF cutover. The current primary key is `NEW.parcels_id`; when all parcel metadata was blank, the trigger failed before the insert could complete. Migration `20261129074545_guard_optional_parcel_metadata_label_fix` changes the fallback to `NEW.parcels_id` and generates a stable `Parcel <first 8 UUID characters>` label.
- Hosted database verification used the active Guard role and an active Unit. Walk-in registration with null phone/vehicle/notes passed. Parcel registration with courier, tracking, description and parcel label all null passed and generated a fallback label. Both test inserts were rolled back inside savepoint-style PL/pgSQL exception blocks; no production records were retained.
- Four Android regression tests were added for Guard walk-in optional values, Guard parcel submit gating, all-null parcel metadata serialization, and trimming nonblank parcel metadata. Together with the prior five tests, nine source-level unit tests are now present.
- Source and hosted migration are updated directly on `main`. Android Gradle compilation, JUnit execution, APK generation and device acceptance still require the local Windows build and are not claimed as passed.


## 2026-11-29 cross-role optional-input production audit

- Audited every current Android free-text form for Admin, Guard and Resident against its submit gate, API mapping, deployed RPC/Edge Function contract and hosted column nullability.
- Admin: Floor Label is optional on Unit creation and update. Both hosted RPC paths accepted NULL in rollback-only probes.
- All three roles: Profile Phone is optional in Edit Profile. Authenticated self-update through the `profiles_update_self` RLS policy successfully wrote SQL NULL for one active Admin, Guard and Resident respectively; each transaction was rolled back.
- Resident: Visitor Pass phone, vehicle number and notes are optional in Android, API and the deployed `resident_create_visitor_preapproval` RPC. Hosted RPC probe with all three NULL succeeded and was rolled back.
- Guard: Walk-in Visitor phone, vehicle number and notes accepted NULL/empty/whitespace values. Parcel courier, tracking reference, description and parcel label accepted NULL/empty/whitespace values; the repaired trigger generated a fallback label from `parcels_id`. All probe inserts were rolled back.
- Required-field negative probes also behaved as expected: blank Admin Block was rejected (`unit_details_required`); blank Resident and Guard visitor names were rejected (`visitor_name_required`); missing Guard parcel Unit was rejected (`unit_not_found_or_inactive`).
- Resident registration is intentionally different from Profile editing: Full Name, Email, Phone, Password, Confirm Password and Unit Access Key are required by both the Android registration form and the deployed `resident-registration` Edge Function (ACTIVE version 7). No live registration request was sent, avoiding creation of disposable Auth users. Password change, Unit change, OTP verification and household sharing identifiers remain required/protected workflow inputs, not optional text metadata.
- Post-test checks found zero probe rows in visitor records, visitor pre-approvals, parcels or residential units. All test writes, including profile NULL updates, were rolled back. No hosted production business data was retained or changed.


## 2026-11-29 post-login input audit and required-name hardening

- Reviewed the remaining signed-in App input surfaces: Profile editing, Change Password, Change Unit, Resident Visitor Pass date/time controls, parcel sharing, Guard parcel-owner assignment, Guard OTP verification, manual QR token entry, Unit/parcel selectors, and record-list search/filter.
- No additional persisted optional free-text fields were found beyond the optional values already audited: Profile Phone; Unit Floor Label; Visitor Phone, Vehicle Number and Notes; Parcel Courier, Tracking Reference, Description and Parcel Label.
- Profile Display Name is a required free-text field for all three roles. Android already prevented blank submission, but hosted `profiles.full_name` was only `NOT NULL` and accepted whitespace. Migration `20261129075833_enforce_nonblank_profile_and_unit_names` adds `profiles_full_name_not_blank_check`; the Edit Profile label now marks it required and the API mapping rejects blank/whitespace values before PATCH.
- The same migration adds `unit_details_required` validation to `admin_update_unit` for Block and Unit Number. Floor Label remains nullable. API PATCH already enforces Block and Unit Number as required.
- Hosted rollback probes confirmed: whitespace-only Display Name is rejected by the database CHECK; blank Block on `admin_update_unit` is rejected; valid Unit update with NULL Floor Label is accepted. The test Unit update was rolled back.
- Other post-login inputs remain required security/workflow values: current/new Password (new password must meet the strength policy), Unit Access Key (server resolved and rate-limited), six-digit collection OTP plus a selected authorised collector, manual Visitor QR token, selected Parcel recipient/Owner, and selected active household member for sharing. These actions were not probed with dummy credentials because a bad OTP increments lockout counters, a valid QR is one-time-use, password change mutates Auth credentials, and successful sharing/assignment creates private notifications and OTP records.
- Search text and Unit/Parcel lookup queries are transient filters only and do not write to database columns. Date/time and duration controls for Visitor Pass are required values with UI defaults and server-side expiry validation.
- A source-level regression test now covers Profile Display Name required validation. Ten Kotlin tests are present in the optional/details test file; Gradle/JUnit execution remains pending local build.


## 2026-12-02 native Android brand-header cleanup

- Removed the long-form "Community Visitor and Parcel Management System" subtitle from both the unauthenticated sign-in header and the authenticated application top bar. The compact CVPMS brand mark remains; the authenticated shell retains its role workspace label and language toggle.
- Extended `AuthEntryUiTest` to verify the compact CVPMS wordmark remains visible and that the long-form subtitle is absent in both English and Chinese sign-in states.
- This is an Android source/UI test change only. Static replacement and source consistency checks were performed before commit; Android Gradle compilation, JUnit execution and Emulator instrumentation have **not** been run for this commit.
- The Android workflow remains manual-only under `AGENTS.md`. A current build requires the user to run Actions → Android CI → Run workflow on `main`, or build locally with the configured Supabase publishable key.
- No API client, Supabase Auth, PostgREST, RPC, RLS, migration, grant, hosted data, test account, OTP, email or SMS behavior was changed.

## 2026-12-10 notification delivery and device-local timestamps

- Canonical source is GitHub `main`; notification implementation was committed in 9958e2db474592b4d9d6853ebacde6ec2eccb572, with the newest-notification deduplication follow-up in 1ac6f0b9f9a61b30477f023ba9445d024ead95b0.
- Android now uses one shared device-time formatter for notification timestamps and visitor expected/expiry timestamps. Supabase timestamptz values, server-side sorting and expiry comparisons remain unchanged.
- Android foreground notification delivery reads the existing notifications API while the Activity is STARTED. New notification rows are displayed with Android NotificationManager; a device-local, per-account ID ledger suppresses historical replay and duplicate delivery.
- Visitor QR alerts now use the same notification-record delivery path rather than a separate QR-only local-notification call.
- FCM background delivery is implemented in CvpmsFirebaseMessagingService. Device tokens are registered through the authenticated cvpms-device-token Edge Function and held in Supabase Auth app_metadata; no CVPMS PostgreSQL table, column, migration or entity was added.
- Supabase Edge Functions cvpms-device-token and cvpms-push-notification were deployed as ACTIVE version 1. The push function requires FCM_SERVICE_ACCOUNT_JSON and CVPMS_PUSH_WEBHOOK_SECRET. Two INSERT Database Webhooks must be configured in the Supabase Dashboard for public.user_notifications and public.parcel_notifications before background FCM delivery can begin.
- Firebase project configuration is not yet installed in Android: android/app/google-services.json is intentionally gitignored. Register both com.example.cvpms and com.example.cvpms.debug Firebase Android app IDs, then follow docs/NOTIFICATIONS_AND_FCM_SETUP.md.
- Hosted schema inspection after this work still returned 21 public entity tables plus the one app_private entity (22 total). No new migration was applied; the existing migration list was unchanged.
- DeviceDateTimeTest.kt adds deterministic timezone tests. Android Gradle compilation, JUnit execution, APK generation, Emulator testing and physical-device acceptance have not been run for this commit. Do not treat the source change or Edge Function deployment as proof that the Android APK or end-to-end push delivery has passed.
- Android force-stop via Settings remains subject to Android OS restrictions; FCM does not guarantee delivery until the user manually launches the app again.
