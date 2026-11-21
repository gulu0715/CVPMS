# Supabase Migration History and Unified Cutover Status

**Project:** cvpms-backend  
**Region:** ap-southeast-1  
**Last read-only metadata inspection:** 2026-11-16

## Previously applied hosted migrations

The active Supabase project reported these applied migrations at inspection:

| Version | Migration |
|---|---|
| 20261110140722 | cvpms_core_schema_and_rls |
| 20261110140758 | cvpms_secure_business_workflows |
| 20261110140813 | fix_invited_pending_acceptance_and_otp_attempts |
| 20261110140842 | tighten_permissions_and_complete_admin_unit_workflow |
| 20261110140914 | complete_unit_and_household_admin_operations |
| 20261110140925 | add_integrity_indexes_and_updated_at_triggers |
| 20261110140955 | lock_down_anon_and_authenticated_grants |
| 20261110141101 | use_cryptographic_randomness_for_parcel_otp |
| 20261110234639 | android_read_models_and_account_profile_support |
| 20261110235708 | admin_approve_resident_and_assign_unit_atomically |
| 20261110235805 | admin_approve_existing_household_member |
| 20261114014030 | cvpms_resident_registration_access_key |

The hosted project metadata was inspected read-only; no write operation was performed during the unified implementation work.

## Recovered local migration source (2026-11-16)

The original SQL files for hosted migration versions `20261110140722` through `20261110141101`, plus `20261114014030`, were not present in the repository or any current Git branch. They had been executed in the hosted project but their source text was not committed. To restore deterministic local CI without copying production rows:

- `20261110140722_cvpms_core_schema_and_rls.sql` is a schema-only reconstruction of the cumulative core database structure, based on read-only `information_schema`, `pg_catalog`, `pg_get_functiondef()`, index, trigger and RLS metadata.
- Versions `20261110140758` through `20261110141101` are explicit historical marker migrations. Their cumulative schema effects are included in the reconstructed baseline; their original SQL is not claimed to have been recovered.
- `20261114014030_cvpms_resident_registration_access_key.sql` reconstructs the legacy key table and validation function from the hosted catalog. The following unified migrations convert this to Unit-bound key storage.
- No live user, Unit, parcel, credential or Auth data is included in these migrations.

**Deployment warning:** these recovered files are intended for fresh local/test database replay. The hosted project already records those versions as applied. Never run a reset or attempt to reapply the reconstructed baseline to hosted production. Before any future production migration, compare the pending source against hosted schema and obtain separate explicit deployment authorization.

## Unified source migrations (not deployed)

| Version | Migration | State |
|---|---|---|
| 20261116090000 | household_parcel_privacy_foundation | Source-only; requires schema/RLS review and staging test |
| 20261116150000 | unified_registration_and_unit_keys | Source-only; depends on the privacy foundation migration |

The first source migration adds Unit-bound keys, parcel Owner/Share/Delegate structures, and parcel privacy/OTP support. It deactivates legacy global keys and fails closed by revoking the old OTP-returning Receiving/Sharing entry points and invitation/approval paths until the second migration creates their safe replacements.
The second source migration generates Unit Access Keys automatically, removes the Primary/Member registration model, disables old approval/invitation pathways, adds rate-limited service-only key resolution, introduces App-only direct activation, gives Owner/Delegate private OTP generation (15-minute expiry), supports Unassigned parcels and later Owner assignment, preserves Owner parcel history across Unit moves, and restricts notification read/update permissions to the notification recipient.

## Read-only schema observations (2026-11-16)

- PostgreSQL 17.11; pgcrypto 1.3 is installed in schema extensions.
- profiles.account_status defaults to pending; the registration Edge Function must explicitly activate the newly created profile before assigning the active Unit Membership.
- unit_memberships.membership_role values are primary and member; the new migration normalizes memberships to member and removes the unique-active-primary index.
- Existing app_private.registration_access_keys did not yet contain unit_id; the privacy foundation migration adds it.
- Existing parcels did not yet contain recipient_user_id; the privacy foundation migration adds it.
- The project reported 24 Units and 0 Unit Membership rows at inspection time.
- One active legacy global registration key existed at inspection. The first new source migration deactivates active keys that have no Unit binding; it does not delete their history.
- No user records, test keys, parcel records, Auth accounts or existing data were modified.

These observations are compatibility inputs, not a replacement for staging migration validation.

## Mandatory cutover order

1. Review the complete schema, function signatures and RLS dependencies.
2. Apply the two source migrations to an isolated staging database with a schema matching the active project.
3. Run SQL/function tests and Supabase Security/Performance Advisors in staging.
4. Deploy the matching resident-registration Edge Function to staging.
5. Exercise Admin Unit/key lifecycle, Resident direct registration, Unit change, parcel Owner/Share/Delegate, QR and Guard workflows.
6. Deploy to the hosted project only after separate explicit authorization.
7. Create authorized real test accounts and complete physical-device acceptance.

## Non-negotiable restrictions

- Do not apply either source migration to hosted production as part of this GitHub code change.
- Do not deploy the Edge Function to hosted production without separate authorization.
- Do not run test_seed.sql or dev_unit_access_keys.sql against production.
- Do not delete invitation history, legacy credentials, test fixtures or other records without a separate reviewed cleanup plan.


## Hosted compatibility hotfix — 2026-11-21

Migration `20261121021643_resident_visitor_preapproval_legacy_rpc_compat` was applied to the hosted `cvpms-backend` project to support both Android RPC payload versions:

- Six named arguments (older Android builds without `p_vehicle_no`) are accepted by a narrow `SECURITY INVOKER` adapter.
- Seven named arguments (current Android build, including `p_vehicle_no`) continue to call the original implementation.
- The adapter has a pinned empty search path and is executable only by `authenticated` and `service_role`; the original function still checks active Resident status and Unit membership.
- Both six- and seven-argument paths were exercised as an active Resident inside transactions and rolled back. No visitor, QR pass, or audit data from the verification test was retained.
- This hotfix changed database function schema only. It did not seed, update, or delete hosted users or business records, and it did not deploy an Edge Function.

The matching migration source and CI contract checks are committed in `fix/visitor-preapproval-rpc-compat-guard-fixtures`. This is a narrowly scoped compatibility exception, not blanket authorization to deploy other pending migrations.


## Hosted community sample data refresh — 2026-11-22

Migrations `20261122010000_expand_realistic_community_scenarios` and `20261122020000_complete_community_sample_fixtures` were applied to `cvpms-backend`.

- Existing rows carrying the old internal sample markers were normalized into ordinary visitor, parcel, notification, Unit Key label and audit-history descriptions.
- The known sample Resident records were linked to their correct Units and visitor/parcel records; old notification recipient links were corrected to the parcel Owner while Delegate notifications remain with the authorized Delegate.
- Additional visitor lifecycle, gate-entry and parcel lifecycle records were added using the existing dedicated `@cvpms.test` accounts.
- One vacant Unit (Block C / F4-U2) is inactive and all its Unit Access Keys are inactive. All remaining 23 revealable Unit Keys have normal Unit labels.
- The database now has 10 visitor pre-approvals across five statuses; 7 gate records (3 checked in, 4 checked out, QR and walk-in); 17 parcels across all four parcel statuses; 13 private notifications (read, unread and shared); 2 active parcel shares, 1 revoked share and 5 completed collections.
- Follow-up verification found no visible `TEST` / `DEMO` / internal seed marker in visitor records, parcels, parcel notifications, audit entries or Unit Key labels.
- This refresh modified only the known Maple Residences sample rows and dedicated `@cvpms.test` identities. It did not create or change other Auth users or profiles, and it did not deploy Edge Functions.


Migration `20261122020000_complete_community_sample_fixtures` normalized all 24 sample Unit Key labels, deactivated the Unit Key for the vacant inactive Unit, added a fourth completed walk-in visit, and converted legacy audit rows into ordinary community activity. Migration `20261122030000_seed_private_grace_parcel` added a separate Owner-only parcel and notification for Grace Chan. Both migrations were applied to the hosted project after transaction-preview validation.
