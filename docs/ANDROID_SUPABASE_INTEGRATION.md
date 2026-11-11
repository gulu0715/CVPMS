# Android ↔ Supabase integration notes

## Transport

`core/network/SupabaseApi.kt` declares Auth and PostgREST HTTP routes. `CvpmsApiClient.kt` is the compatibility layer used by the existing Compose screens. It converts old screen-level route names into Supabase Auth requests, table selects, and `rpc/<function>` calls.

Every request includes `apikey: <publishable key>`. Authenticated requests also include `Authorization: Bearer <access token>`. Access-token expiry triggers a refresh-token request guarded by a coroutine Mutex; Supabase's rotated refresh token is saved with the new access token in `SecureSessionStore`.

## Client-to-backend mapping

| UI action | Supabase route / RPC |
|---|---|
| Register | `POST /auth/v1/signup` |
| Sign in | `POST /auth/v1/token?grant_type=password` |
| Refresh | `POST /auth/v1/token?grant_type=refresh_token` |
| Sign out | `POST /auth/v1/logout` |
| Profile | Auth `/user` + `profiles` select |
| Admin account list | `rpc/admin_list_accounts` |
| Create unit | `rpc/admin_create_unit` |
| Update unit | `rpc/admin_update_unit` |
| Approve Resident and assign its first unit | `rpc/admin_approve_resident_to_unit` (atomic) |
| Approve an already-invited household member | `rpc/admin_approve_existing_household_member` |
| Approve Guard / reject / suspend / reactivate user | `rpc/admin_set_user_access` |
| Assign primary resident | `rpc/admin_assign_primary_resident` |
| Household summary | `rpc/resident_get_household_overview` |
| Invite household member | `rpc/resident_invite_household_member` |
| Accept invitation | `rpc/resident_accept_household_invitation` |
| Revoke invitation | `rpc/resident_revoke_household_invitation` |
| Remove household member | `rpc/resident_revoke_household_member` |
| Create visitor pass | `rpc/resident_create_visitor_preapproval` |
| Cancel visitor pass | `rpc/resident_cancel_visitor_preapproval` |
| Validate QR | `rpc/guard_validate_visitor_qr` |
| Walk-in visitor | `rpc/guard_register_walk_in` |
| Check-out visitor | `rpc/guard_check_out_visitor` |
| Register parcel | `rpc/guard_register_parcel` |
| Verify collection OTP | `rpc/guard_verify_parcel_otp` |
| Own parcel notifications | `parcel_notifications` select under RLS |

## Important data mappings

- Postgres primary keys are UUID. Android must treat all record IDs as strings.
- `profiles` stores `full_name`, `phone`, `app_role`, and `account_status`. Email is read from Supabase Auth, not the profiles table.
- `resident_get_household_overview` returns only same-unit members and invitation metadata intended for the current resident. It deliberately does not expose household member emails.
- Parcel collection records identify the signed-in Guard as the verifier/collector. The schema does not store a separate arbitrary collector name, so the old UI field was removed.
- `guard_register_parcel` returns plaintext OTP once. The app displays it in a one-time dialog; do not log it or store it locally.
- The Admin user list exposes email only through `admin_list_accounts`, which first checks `app_private.is_admin()`.

## Do not add secret keys

Only `sb_publishable_...` belongs in the Android app. Do not add secret/service-role keys, database passwords, JWT secrets, or SMTP credentials to BuildConfig, resources, assets, or source control.
