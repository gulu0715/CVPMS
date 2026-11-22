# Android ↔ Supabase Integration

## Architecture
- Native client: Kotlin + Jetpack Compose under android/.
- SupabaseApi.kt: Auth/PostgREST transport and session refresh.
- CvpmsApiClient.kt: current data/RPC contract used by ViewModels and screens.
- Android uses Supabase publishable key only. Service-role key remains in the trusted Edge Function.

## Workflow mapping

| Android workflow | Backend |
|---|---|
| Resident registration | resident-registration Edge Function action register |
| Validate/preview Unit key | resident-registration action resolve_unit |
| Change Unit | resident-registration action change_unit |
| Change password | resident-registration action change_password |
| Sign in / refresh / logout | Supabase Auth password / refresh / logout |
| Profile/dashboard | Auth user + profiles + role-checked queries |
| Admin accounts | admin_list_accounts |
| Create Unit and key | admin_create_unit_with_generated_key |
| Update Unit | admin_update_unit |
| Account role/status | admin_set_user_access |
| Unit key status/reveal/rotate/revoke | admin_list_unit_access_key_status, admin_get_unit_access_key, admin_rotate_unit_access_key, admin_revoke_unit_access_key |
| Remove Resident from Unit | admin_remove_resident_from_unit |
| Household Members | resident_get_household_overview — read-only |
| Create/cancel visitor pass | 7-argument resident_create_visitor_preapproval / resident_cancel_visitor_preapproval |
| QR check-in / walk-in / checkout | guard_validate_visitor_qr / guard_register_walk_in / guard_check_out_visitor |
| Guard parcel receive/assign | guard_register_parcel_for_resident / guard_assign_parcel_owner |
| Eligible collectors / OTP verify | guard_list_parcel_collectors / guard_verify_parcel_collection_otp |
| Owner/Delegate own OTP | resident_generate_parcel_collection_otp |
| Share/revoke/list parcel shares | resident_share_parcel / resident_revoke_parcel_share / resident_list_parcel_shares |

## Security requirements
- Show Unit and Resident names; do not ask a user to type UUIDs.
- RLS controls row visibility. Sensitive business/credential writes go through role/ownership-checked RPCs.
- Residents see their own parcels plus explicitly shared parcels only.
- Unassigned parcels are staff-only.
- Owner/Delegate OTP plaintext is displayed only to the requester; never log it, notify Guard with it, or store it outside the secure credential workflow.
- Never call retired Household Invitation, Primary-member, old unit-wide OTP or six-argument visitor APIs.
