# Supabase Migration History

The migration ledger is immutable. Never rewrite or delete a version already applied to the hosted database. Active requirements are in docs/CONFIRMED_CHANGE_SPEC_2026-11-16.md; old migration names/bodies are not current product rules.

## Hosted migration ledger audited 2026-11-22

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
| 20261116090000 | household_parcel_privacy_foundation |
| 20261116150000 | unified_registration_and_unit_keys |
| 20261116160000 | admin_remove_resident_from_unit |
| 20261116170000 | restore_unit_access_key_status_rpc |
| 20261116180000 | household_member_list_excludes_self |
| 20261119043905 | lock_down_unit_access_key_rate_limits_rls |
| 20261119063020 | unit_access_key_admin_reveal |
| 20261119063028 | admin_seed_demo_fixtures_rpc |
| 20261119094505 | unit_access_key_admin_reveal |
| 20261119094523 | admin_seed_demo_fixtures_rpc |
| 20261119100000 | cvpms_3nf_parcel_schema_and_privacy_rls |
| 20261119131002 | remove_admin_demo_seed_and_assign_existing_households |
| 20261121021643 | resident_visitor_preapproval_legacy_rpc_compat |
| 20261121171350 | expand_realistic_community_scenarios |
| 20261121171626 | complete_community_sample_fixtures |
| 20261121171836 | seed_private_grace_parcel |
| 20261122081717 | standardize_visitor_preapproval_optional_arguments |
| 20261122083406 | visitor_pass_recovery_and_notifications |
| 20261122090404 | restrict_notification_updates |
| 20261122091215 | fix_visitor_pass_reissue_ambiguous_column |
| 20261122065416 | retire_household_invitation_primary_member_model |
| 20261122145832 | guard_parcel_four_argument_rpc_compat |

## Final retirement migration

20261122150000 is the final current-schema cleanup:
- aborts if any historical membership is not equal or if any invitation rows remain for review;
- removes old invitation/accept/revoke, Primary hierarchy, Resident approval and obsolete global-key API;
- removes old unit-wide parcel OTP RPCs and expired unit-wide credential hashes;
- removes old invitation table/enums and membership rank column/type;
- replaces Guard resident-picker result with user_id and full_name;
- keeps current personal Owner/Delegate credentials and all real business records.

## Visitor pre-approval RPC standardization

20261122081717 keeps one Resident pre-approval RPC signature. Unit, visitor name, expected time and expiry are required; phone, vehicle plate and notes have trailing `DEFAULT NULL` values so clients may omit optional fields without creating a second overload. The previous parameter ordering is removed, the API schema cache is reloaded, and execution remains restricted to authenticated/service-role callers.

## Visitor QR recovery and notifications

20261122083406 adds encrypted-on-device QR recovery support through the `resident_regenerate_visitor_pass(uuid)` RPC, invalidates the prior token on reissue, and creates Resident in-app notifications for visitor-pass creation/reissue. The `user_notifications` table is owner-readable and owner-updatable under RLS.

## Notification update permissions

20261122090404 limits authenticated Resident updates to the `read_at` column. Notification title, message, recipient and related entity cannot be rewritten by the client.

## Visitor QR reissue query qualification

20261122091215 qualifies the `visitor_passes.preapproval_id` lookup column to avoid collision with the RPC's output parameter of the same name.

## Four-argument Guard parcel RPC compatibility

20261122145832 adds the exact four-argument named RPC signature still used by previously installed Guard APKs. It delegates to the current six-argument implementation with null tracking reference and description, preserving the shared Guard/admin authorization check, active Unit check, recipient membership validation, parcel label persistence, Resident notification and audit logging. The wrapper uses invoker security; only authenticated and service-role callers can execute it. The five- and six-argument contracts remain available.

## Rules

- Never rewrite an applied migration.
- Use new forward migrations for schema changes.
- Verify clean supabase db reset, fixture assertions, pgTAP and database lint before hosted deployment.
- The historical six-argument visitor compatibility migration is retained in the registry for traceability; clean source does not create that overload and the final retirement migration removes it from upgraded databases.
