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
