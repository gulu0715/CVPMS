# Build and verification status

## Completed directly in the connected Supabase project

- Project created and reached `ACTIVE_HEALTHY`.
- PostgreSQL 17.11 database.
- Eleven migration entries applied (the initial eight backend migrations plus three Android integration / role-workflow migrations).
- 12 public business tables created.
- RLS enabled on all 12 public tables.
- 14 RLS policies created.
- Anonymous table grants verified as 0.
- Authenticated table-level grants: 11 read-only `SELECT` grants; no table-level `INSERT`, `UPDATE` or `DELETE` grants. A separate column-level grant allows users to update only their own `full_name` and `phone`, subject to RLS.
- Core role-aware RPC functions created for admin, household, visitor and parcel workflows.
- QR one-time consumption uses row locking and a single transaction.
- OTP hash, expiry, five-failure lockout, one-time consumption and collection uniqueness implemented.
- Supabase Security Advisor re-run after permission tightening.

## Advisor findings

- No anonymous table grants remain.
- All public business tables have RLS enabled.
- Supabase Advisor still reports authenticated SECURITY DEFINER RPCs. These are intentionally callable RPC entry points; each has explicit role/ownership checks, a fixed `search_path`, and execute permission only for `authenticated`. They must still be reviewed during integration testing.
- Performance Advisor reports unused indexes on a new, empty database. They are retained for anticipated module queries and foreign-key coverage; usage will be reassessed after real traffic.

## Not yet verified

- Real Auth sign-up/sign-in, because no user account has been created.
- First Admin bootstrap and real Admin/Guard/Resident session tests.
- QR/OTP end-to-end flow on an Android device.
- OTP email/SMS/push delivery provider.
- Android Gradle Sync, compilation, APK install and device tests.
- Production readiness, penetration testing, backup/restore drill and operational monitoring.

## Android integration update — 2026-11-11

The hosted project also includes migrations `20261110234639_android_read_models_and_account_profile_support`, `20261110235708_admin_approve_resident_and_assign_unit_atomically`, and `20261110235805_admin_approve_existing_household_member`. The first adds read-model RPCs and profile-update support; the second performs pending Resident activation + first unit assignment atomically; the third activates a pending household invitee only after verifying their active member link. The Android client has been switched from the former Django REST endpoints to Supabase Auth + PostgREST + RPC. Real-user end-to-end testing remains outstanding because no Auth users have been created yet.

Latest verification: 12/12 public tables have RLS enabled; 14 policies; 11 authenticated table-level read grants; zero `anon` table grants; zero table-level direct INSERT/UPDATE/DELETE grants for `authenticated`; profile self-update is limited to `full_name` and `phone` column grants and governed by RLS. Security Advisor reports 20 warnings for authenticated-callable SECURITY DEFINER RPC entry points. Performance Advisor reports 20 unused-index INFO notices on the still-empty project; indexes are retained for expected operational queries and foreign-key coverage.
