# CVPMS Implementation Status

**Updated:** 2026-11-27  
**Canonical source:** GitHub `main` only  
**Current main commit:** `a3419dec1a167d09719cd47c0946a1a53ddeb782`  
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
