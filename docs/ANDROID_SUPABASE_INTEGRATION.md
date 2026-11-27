# Android ↔ Supabase Integration

## Current Android architecture

- `MainActivity.kt`: Android launcher, session bootstrap and app root only. It does not own feature screens or feature dialogs.
- `ui/navigation/`: role-aware navigation shell and the shared route-access policy.
- `ui/screens/`: Compose feature, dashboard, authentication and QR validation screens. `FeatureScreen.kt` currently owns the feature route state and calls the API gateway directly; a dedicated ViewModel/repository-per-feature layer is a future architectural improvement, not something this source currently contains.
- `ui/components/` and `ui/theme/`: reusable Compose components and visual tokens.
- `core/auth/`: encrypted session storage and registration validation.
- `core/network/SupabaseApi.kt`: Retrofit transport declarations for Auth, PostgREST and RPC requests.
- `core/network/CvpmsApiClient.kt`: authenticated Supabase gateway, token refresh, role-scoped reads, RPC writes and JSON read-model mapping. Keep service-role operations out of this client.
- Android uses a Supabase publishable key only. The service-role key remains in the trusted Edge Function.

The active entry path is `MainActivity → CvpmsRoot → PremiumAuthScreen / CvpmsNativeShell → FeatureScreen`. Keep role authorization enforced by database grants/RLS/RPC checks; navigation visibility is only a user-interface policy.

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
