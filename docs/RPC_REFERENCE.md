# RPC reference

All RPCs below require a signed-in user. Role and ownership checks are enforced inside the database function. Calling a function does not grant the caller permission to bypass its internal checks.

| RPC | Allowed caller | Purpose |
|---|---|---|
| `admin_create_unit` | Admin | Create a residential unit |
| `admin_update_unit` | Admin | Edit/deactivate a unit |
| `admin_set_user_access` | Admin | Assign role and account status |
| `admin_assign_primary_resident` | Admin | Assign the first Primary Resident |
| `admin_change_primary_resident` | Admin | Change Primary Resident |
| `resident_invite_household_member` | Active Primary Resident | Create time-limited invitation; returns raw token once |
| `resident_accept_household_invitation` | Resident account, pending or active | Accept matching-email invitation |
| `resident_revoke_household_member` | Active Primary Resident | Revoke household membership |
| `resident_create_visitor_preapproval` | Active unit member | Create approved visitor pre-approval and one-time QR token |
| `resident_cancel_visitor_preapproval` | Original creator | Cancel approval and invalidate QR |
| `guard_validate_visitor_qr` | Guard/Admin | Validate and consume QR once; create visitor check-in |
| `guard_register_walk_in` | Guard/Admin | Register manual walk-in visitor |
| `guard_check_out_visitor` | Guard/Admin | Check out an active visitor |
| `guard_register_parcel` | Guard/Admin | Register parcel, create hashed OTP, notify unit members; returns OTP once to Guard |
| `guard_verify_parcel_otp` | Guard/Admin | Verify OTP and mark parcel collected; returns collection UUID or null for wrong OTP |

## Visitor pre-approval RPC compatibility

The current Android client calls the seven-argument signature, including `p_vehicle_no`. A six-argument compatibility overload is retained for already-distributed Android builds that do not send that parameter. It forwards `NULL` for the vehicle number to the seven-argument implementation.

The compatibility overload is `SECURITY INVOKER`, has a pinned empty search path, and is executable only by `authenticated` and `service_role`. The original seven-argument function remains the single place where active-Resident and Unit-membership authorization is enforced.

## Auth/profile flow

1. A user signs up through Supabase Auth. The `handle_new_user` Auth trigger creates a `profiles` row with `app_role=resident` and `account_status=pending`; the user's phone metadata is copied when supplied.
2. Admin signs in after the one-time first-Admin bootstrap, then creates the residential unit with `admin_create_unit`.
3. For a new Primary Resident, Admin uses `admin_approve_resident_to_unit` to activate the pending resident and assign the first primary membership in one transaction. This is safer than separately changing status and assigning the unit.
4. For a household invitee, the Primary Resident creates an invitation. The invitee signs up with the same email address, accepts the raw invitation token with `resident_accept_household_invitation`, and is linked to the unit as a `member`. If that account is still pending, Admin approves it with `admin_approve_existing_household_member`; this operation requires the existing active member link and does not turn the invitee into a Primary Resident.
5. Guard accounts are created through Auth and activated by Admin with `admin_set_user_access` using role `guard` and status `active`; a residential unit is not required.

## Important SQL behavior

The OTP failure counter update intentionally returns `null` rather than raising an exception for an incorrect code. Raising an exception would roll back the counter increment in the same transaction.

## Android support RPCs added on 2026-11-11

- `admin_approve_resident_to_unit(p_user_id uuid, p_unit_id uuid)` — atomically activates a pending Resident and assigns the unit primary membership; the whole operation rolls back if any validation fails.
- `admin_approve_existing_household_member(p_user_id uuid)` — activates a pending Resident only when they already accepted a valid invitation and have an active member link to an active unit.
- `admin_list_accounts()` — returns account identity and role/status only after checking Admin privileges; includes Auth email for the management screen.
- `resident_get_household_overview()` — returns current resident's active unit, same-unit household members, invitations, and whether invitation actions are available.
- `resident_revoke_household_invitation(p_invitation_id uuid)` — revokes a pending invitation only when the caller is its active Primary Resident inviter.

These are implemented in migrations `20261110234639_android_read_models_and_account_profile_support`, `20261110235708_admin_approve_resident_and_assign_unit_atomically`, and `20261110235805_admin_approve_existing_household_member`. The first migration grants authenticated users column-level UPDATE for their own profile `full_name` and `phone` fields, subject to the existing RLS policy, and extends the Auth signup trigger to capture phone metadata.
