# CVPMS RPC Reference — current API contract

This lists the supported application interfaces after the final legacy-retirement migration. Historical Migration bodies may mention old names, but retired interfaces must not be called or reintroduced.

## Admin (authenticated Admin)

| RPC | Purpose |
|---|---|
| admin_create_unit_with_generated_key(p_block_name,p_unit_number,p_floor_label) | Create a Unit and generate its Unit Access Key atomically |
| admin_update_unit(p_unit_id,p_block_name,p_unit_number,p_floor_label,p_is_active) | Update Unit details and active state |
| admin_list_accounts() | Read accounts for Admin workspace |
| admin_set_user_access(p_user_id,p_role,p_status) | Manage account role/status |
| admin_list_unit_access_key_status() | Read whether each Unit has an active Key without revealing the Key |
| admin_get_unit_access_key(p_unit_id) | Admin-only current Key reveal with audit |
| admin_rotate_unit_access_key(p_unit_id) | Generate new Key and invalidate old Key |
| admin_revoke_unit_access_key(p_unit_id) | Disable future registrations with this Key |
| admin_remove_resident_from_unit(p_user_id,p_unit_id) | Remove one membership and safely revoke related shares/unused credentials |

## Resident (own authenticated session)

| RPC | Purpose |
|---|---|
| resident_get_household_overview() | Read-only Unit and same-Unit Resident list |
| resident_create_visitor_preapproval(p_unit_id,p_visitor_name,p_expected_at,p_expires_at,p_visitor_phone DEFAULT NULL,p_vehicle_no DEFAULT NULL,p_notes DEFAULT NULL) | Create pre-approval and one-time QR pass; Unit, visitor name, expected time and expiry are required; phone, vehicle plate and notes are optional |
| resident_cancel_visitor_preapproval(p_preapproval_id) | Cancel own pending pre-approval |
| resident_regenerate_visitor_pass(p_preapproval_id) | Reissue a missing QR for an unused, unexpired pass created by the caller; invalidates the prior token |
| resident_generate_parcel_collection_otp(p_parcel_id) | Generate the caller's own Owner/Delegate OTP |
| resident_share_parcel(p_parcel_id,p_shared_with_user_id) | Explicitly share one parcel with an active same-Unit Resident |
| resident_list_parcel_shares(p_parcel_id) | Read shares for a parcel owned by caller |
| resident_revoke_parcel_share(p_share_id) | Revoke one share and invalidate its unused Delegate credential |

## Guard / Admin operational workflows

| RPC | Purpose |
|---|---|
| guard_validate_visitor_qr(p_qr_token) | Validate approval/expiry and consume QR only once |
| guard_register_walk_in(p_unit_id,p_visitor_name,p_visitor_phone,p_vehicle_no,p_notes) | Register a walk-in visitor |
| guard_check_out_visitor(p_record_id) | Check out a visitor |
| guard_list_unit_residents(p_unit_id) | Return active Resident user_id and full_name only |
| guard_register_parcel_for_resident(p_unit_id,p_recipient_user_id,p_courier_name,p_tracking_reference,p_description) | Register parcel for actual Owner; never returns Owner OTP plaintext |
| guard_assign_parcel_owner(p_parcel_id,p_recipient_user_id) | Assign staff-only unassigned parcel to an actual Resident |
| guard_list_parcel_collectors(p_parcel_id) | List eligible Owner and active Delegate collectors |
| guard_verify_parcel_collection_otp(p_parcel_id,p_collector_user_id,p_otp) | Verify personal OTP and record collector and verifier separately |

## Trusted Edge Function internal RPCs

Only the resident-registration Edge Function may call these with server-side service role:
- consume_unit_access_key_attempt
- resolve_unit_access_key
- resident_assign_unit_after_registration
- resident_change_unit_after_key

They are not public Android RPCs. Never put service-role credentials in the app.

## Retired interfaces (must remain absent)

- resident_invite_household_member, resident_accept_household_invitation, resident_revoke_household_invitation, resident_revoke_household_member.
- admin_assign_primary_resident, admin_change_primary_resident, admin_approve_resident_to_unit, admin_approve_existing_household_member.
- admin_create_unit, validate_resident_registration_key.
- guard_register_parcel, guard_verify_parcel_otp (old unit-wide OTP).
- Legacy six-argument and previous seven-argument-order resident_create_visitor_preapproval signatures. Exactly one canonical function remains.

Sensitive RPCs still require explicit role, ownership and active-Unit checks; grants alone are not authorization.
