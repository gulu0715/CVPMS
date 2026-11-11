# Supabase migration history

The connected Supabase project currently reports these applied migrations:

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

The complete SQL for the three Android-support migrations is included under `supabase/migrations/`. The first adds read models and limited profile updates, the second makes pending Resident approval + primary-unit assignment atomic, and the third approves an invited household member only when an active member relationship already exists in an active unit. The initial eight migrations were applied to the existing hosted project before this Android upload; their schema/workflow contract is documented in `docs/DATABASE_AND_MODULES.md` and `docs/RPC_REFERENCE.md`. This archive is an Android client handoff, not a full database-from-zero migration bundle.
