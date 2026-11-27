# CVPMS RPC Reference — 22-Entity target schema

This document describes the current source contract after the 22-entity relationship cutover. It is aligned with the forward migrations on `feature/database-23-entity-normalization`; it does not imply that those migrations have been applied to hosted Supabase.

## 1. Identity and identifier rules

Never interchange these identifiers:

| Identifier | Meaning | Used for |
|---|---|---|
| `auth_user_id` | Supabase Auth UUID (`auth.users.id`, retained as `profiles.id`) | Sign-in identity and Auth-account administration |
| `profiles_id` | CVPMS Profile primary key (`profiles.profiles_id`) | Every relationship to a Resident, Guard or Admin |
| `residential_units_id` | ResidentialUnits primary key | Unit relationships |
| `parcels_id` | Parcels primary key | Parcel relationships |
| `visitor_pre_approvals_id` | VisitorPreApprovals primary key | Visitor pass / pre-approval relationships |
| `visitor_records_id` | VisitorRecords primary key | Gate event relationships |
| `parcel_shares_id` | ParcelShares primary key | Individual share-grant relationships |
| `parcel_collections_id` | ParcelCollections primary key | Collection-event relationships |

The `id` column is intentionally retained only as an Auth UUID FK on `profiles` and `user_notifications`. The other former row-ID aliases and flattened legacy relationship columns are retired. Android API payloads and read models use explicit `auth_user_id`, `profiles_id`, `residential_units_id` and `parcels_id` fields.

## 2. Admin RPCs (authenticated Admin)

| RPC | Parameters | Result / purpose |
|---|---|---|
| `admin_create_unit_with_generated_key` | `p_block_name text, p_unit_number text, p_floor_label text` | Returns `residential_units_id` and the generated `unit_access_key`; Unit and key are created atomically |
| `admin_update_unit` | `p_residential_units_id uuid, p_block_name text, p_unit_number text, p_floor_label text, p_is_active boolean` | Updates Unit details/state; deactivation invalidates related active visitor passes |
| `admin_list_accounts` | none | Returns `profiles_id`, `auth_user_id`, email, name, phone, role, status and creation time |
| `admin_set_user_access` | `p_user_id uuid, p_role app_role, p_status account_status` | `p_user_id` is the target account's Auth UUID; audit actor is stored as `audit_logs.profiles_id`. When an active Resident is suspended/rejected or changed to a non-Resident role, outstanding Visitor PreApprovals and QR passes are cancelled and a private notice is sent |
| `admin_list_unit_access_key_status` | none | Returns each `residential_units_id`, whether an active key exists and its creation time; never returns plaintext |
| `admin_get_unit_access_key` | `p_residential_units_id uuid` | Admin-only reveal of the active saved key from the private `key_value` field; each reveal writes an audit event. The table also retains `key_hash` for verification; clients cannot SELECT the private table directly |
| `admin_rotate_unit_access_key` | `p_residential_units_id uuid` | Creates a new key and invalidates the previous key |
| `admin_revoke_unit_access_key` | `p_residential_units_id uuid` | Disables future registrations with the key; existing memberships remain active |
| `admin_remove_resident_from_unit` | `p_profiles_id uuid, p_residential_units_id uuid` | Ends only that membership; revokes related active shares/unused credentials, cancels that Resident's outstanding Visitor PreApprovals/QR passes, sends a private notice, returns pending parcels to the staff-only queue, rotates/revokes the Unit key and writes an audit event |

## 3. Resident RPCs (own authenticated session)

| RPC | Parameters | Result / purpose |
|---|---|---|
| `resident_get_household_overview` | none | Read-only current Unit and same-Unit active Resident list; returns both `auth_user_id` and `profiles_id` explicitly |
| `resident_create_visitor_preapproval` | `p_residential_units_id uuid, p_visitor_name text, p_expected_at timestamptz, p_expires_at timestamptz, p_visitor_phone text DEFAULT NULL, p_vehicle_no text DEFAULT NULL, p_notes text DEFAULT NULL` | Returns `visitor_pre_approvals_id`, one-time `qr_token` and `qr_expires_at`; phone, vehicle and notes are optional. Locks the Resident Profile/Membership before the Unit and creates no pass for a departed Resident or inactive Unit |
| `resident_regenerate_visitor_pass` | `p_visitor_pre_approvals_id uuid` | Reissues a QR for the caller's own eligible pre-approval and invalidates the previous token |
| `resident_cancel_visitor_preapproval` | `p_visitor_pre_approvals_id uuid` | Cancels the caller's pending pre-approval and invalidates its pass |
| `resident_generate_parcel_collection_otp` | `p_parcels_id uuid` | Returns the caller's own six-digit OTP and expiry, and refreshes the same recipient-only Parcel notification with that current code; plaintext is never returned to another Resident or Guard |
| `resident_share_parcel` | `p_parcels_id uuid, p_shared_with_profiles_id uuid` | Creates one explicit Owner-to-Delegate share, issues a separate Delegate OTP and sends it only in that Delegate's private notification; returns `share_id` |
| `resident_list_parcel_shares` | `p_parcels_id uuid` | Returns share history, `shared_with_profiles_id`, display name, derived status and creation time |
| `resident_revoke_parcel_share` | `p_parcel_shares_id uuid` | Revokes the selected share and unused Delegate credential; the prior share notification is marked as invalidated and a recipient-only revocation notice is added |

## 4. Guard / Admin operational RPCs

| RPC | Parameters | Result / purpose |
|---|---|---|
| `guard_validate_visitor_qr` | `p_qr_token text` | Validates approval and expiry, consumes the QR once, creates a gate record and normalized check-in actor row; returns `visitor_records_id` |
| `guard_register_walk_in` | `p_residential_units_id uuid, p_visitor_name text, p_visitor_phone text, p_vehicle_no text, p_notes text DEFAULT NULL` | Creates a walk-in VisitorRecord and normalized check-in actor row; returns `visitor_records_id` |
| `guard_check_out_visitor` | `p_visitor_records_id uuid` | Checks out an active visitor and writes a separate normalized check-out actor row |
| `guard_list_unit_residents` | `p_residential_units_id uuid` | Lists active Resident `profiles_id`, name and authorization type; no UUID is manually entered by Guard |
| `guard_register_parcel_for_resident` | `p_residential_units_id uuid, p_recipient_profiles_id uuid (nullable), p_courier_name text, p_tracking_reference text, p_description text, p_parcel_label text` | Creates a parcel and normalized receiver row; optional Recipient leaves parcel staff-only/unassigned. For an assigned Owner, creates a hashed personal OTP and delivers plaintext only in that Owner's private notification. Returns `parcels_id`; `collection_otp` and `otp_expires_at` remain null so Guard never receives the code |
| `guard_assign_parcel_owner` | `p_parcels_id uuid, p_recipient_profiles_id uuid` | Assigns a staff-only unassigned parcel to an active Resident of its Unit, creates that Resident's hashed OTP and delivers the code only in their private notification |
| `guard_list_parcel_collectors` | `p_parcels_id uuid` | Lists the parcel Owner and eligible active Delegates using `profiles_id` |
| `guard_verify_parcel_collection_otp` | `p_parcels_id uuid, p_collector_profiles_id uuid, p_otp text` | Verifies the selected actual collector's personal OTP; creates one collection event with separate collector/verifier relationship rows and returns `parcel_collections_id`. A wrong OTP increments the failure counter and returns NULL; the API converts that to an incorrect-OTP response |

## 5. Trusted Edge Function internal RPCs

Only the trusted `resident-registration` Edge Function may invoke these using server-side service-role credentials. They are not public Android RPCs: The database role guards recognize both the legacy `request.jwt.claim.role` setting and the modern `request.jwt.claims` JSON claim; each RPC still retains its service-role-only execution grant.

- `consume_unit_access_key_attempt(...)` — rate-limits key resolve / registration attempts by recording allowed attempts in `public.audit_logs` under `action = 'unit_access_key_attempt'` and `entity_type = 'registration_rate_limit'`. The service-role-keyed IP fingerprint is stored in `entity_id`; a transaction-level advisory lock serializes requests for the same fingerprint. Any still-active legacy window counts are backfilled during migration. Rate-limit rows older than 24 hours are pruned; ordinary business audit rows are untouched. No separate rate-limit table remains.
- `resolve_unit_access_key(p_unit_access_key text)` — returns the exact active `residential_units_id` and Block/Floor/Unit preview.
- `resident_assign_unit_after_registration(p_user_id uuid, p_residential_units_id uuid)` — `p_user_id` is the new Auth UUID; the function resolves its Profile PK and creates the active membership.
- `resident_change_unit_after_key(p_user_id uuid, p_residential_units_id uuid)` — service-role-only Unit transfer for the signed-in Auth UUID. It revokes active Owner/Delegate shares and unused OTP credentials, cancels the departing Resident's outstanding source-Unit Visitor PreApprovals/QR passes, returns the departing Owner's pending Parcels in the source Unit to the unassigned staff queue, invalidates the source Unit's old Access Key and issues a replacement when that Unit is still active with a current key, preserves completed Parcel history, then activates the destination membership. Same-Unit requests are idempotent.

The service-role key must never be placed in the Android app or public build artifacts.

## 6. Database and security guarantees

- All 22 CVPMS entities have their target-named identifier as an actual single-column PostgreSQL PRIMARY KEY. `auth.users` remains an external Auth entity.
- Target foreign keys reference the target-named parent PKs, not old `id` aliases.
- The eight normalized child entities own check-in/out actors, parcel receiver/recipient, collection collector/verifier and share Owner/Delegate facts.
- Direct relationship-table reads are protected by RLS. Profiles are readable by the owner and Admin only; profile self-edits are limited to `full_name`/`phone` and require an active account. Guard resident-name lookup uses the role-checked `guard_list_unit_residents` RPC rather than broad Profile reads. UnitMembership, Visitor PreApproval and Pass owner reads require active Resident status; same-Unit Resident metadata visibility remains governed by active Unit membership, while Admin/Guard retain staff reads. Parcel notifications are recipient-scoped to active Residents (`parcel_notifications.profiles_id`). Generic UserNotifications are scoped to the authenticated recipient Auth UUID (`user_notifications.id`) and any active account role; inactive accounts lose access. Authenticated recipients can update only `read_at`. Authenticated clients may update only `read_at`; notification content and ownership fields remain server-controlled. Sensitive writes use role/ownership-checked RPCs. OTP credential rows and the private RegistrationAccessKeys table are not directly readable by Android clients. Unit Access Key attempt records are stored in AuditLogs, which is readable by Admins only.
- Each Resident has at most one active Unit membership; inactive membership history is retained. Each active Unit Access Key is bound to one Unit.
- Parcel workflows follow an explicit row-lock sequence to serialize Unit transfers, Owner/Delegate sharing, OTP generation, share revocation and Guard collection verification. Resident/Guard membership changes lock Profile/Membership before Unit/Parcel; OTP verify/generation and share revocation lock Parcel before Share and credential rows. A database contract checks these source definitions.
- The internal `app_private.issue_parcel_collection_otp_notification(...)` helper has no direct EXECUTE grant to `anon`, `authenticated` or `service_role`; only the owned SECURITY DEFINER business RPCs invoke it. Its private-code delivery and privilege boundary have a dedicated pgTAP assertion.
- QR passes are expiring and one-time. Guard validation, Resident reissue/cancellation, Unit membership exit and Resident access loss follow the VisitorPreApproval → VisitorPass lock order. The Guard rechecks the supplied token after locking both rows, so a token replaced while validation waits is rejected. Unit deactivation cancels related PreApprovals; leaving a Unit or losing active Resident access cancels all outstanding PreApprovals for that Resident and consumes their Pass rows. Affected Residents receive a private in-app notice. Each Parcel has at most one collection event and at most one credential row per Profile.
- Collection OTP is hashed, expires after 15 minutes, and locks for 15 minutes after five incorrect attempts. Each active Owner/Delegate generates their own credential.
- Resident parcel reads are limited to Owner or current active same-Unit Delegate. Notifications are recipient-only and contain only that recipient's current personal collection code. Owner and Delegate credentials are independent; refreshing a code updates the recipient's private notice. Revoking a share or unassigning a pending Parcel invalidates the old notification code. Successful collection removes the code from all Owner/Delegate notices and marks the Parcel as collected. The Android Notifications screen displays these in-app notices; no Android push notification delivery is claimed. Guard never receives OTP plaintext.

## 7. Retired interfaces (must remain absent)

- `resident_invite_household_member`, `resident_accept_household_invitation`, `resident_revoke_household_invitation`, `resident_revoke_household_member`.
- `admin_assign_primary_resident`, `admin_change_primary_resident`, `admin_approve_resident_to_unit`, `admin_approve_existing_household_member`.
- Old `admin_create_unit` overloads and `validate_resident_registration_key`.
- Old Guard parcel intake and unit-wide OTP RPCs: `guard_register_parcel`, `guard_verify_parcel_otp`.
- Legacy visitor pre-approval overloads. Exactly one canonical `resident_create_visitor_preapproval` signature remains.

Sensitive RPCs still require explicit role, ownership and active-Unit checks; EXECUTE grants alone are not authorization.
