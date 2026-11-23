# Production Supabase Migration History Backup

Snapshot date: 2026-11-23  
Project ref: `kungburtizbyaxiifkck` (`cvpms-backend`)  
Source: read-only query of `supabase_migrations.schema_migrations` before history reconciliation.  
Rows captured: **38**.

This is a migration-ledger backup, not a database-data backup. The SHA-256 field is calculated over `array_to_string(statements, E'\\n-- statement-boundary\\n')`; it is used to compare recorded migration SQL and duplicates.

| Production version | Migration name | SQL statements | Statement SHA-256 |
|---|---|---:|---|
| 20261110140722 | cvpms_core_schema_and_rls | 1 | 3de0b1b50ab7f4de92f2dd974d5189ba71817b4a4fcb137f2429ceda49f0a714 |
| 20261110140758 | cvpms_secure_business_workflows | 1 | db6ab51178cf4315f0021a17830c99c77c9ab1a4e28605f28310e0eaa4cf11a5 |
| 20261110140813 | fix_invited_pending_acceptance_and_otp_attempts | 1 | c8ca7ee75c0e8b20d6eb58bca4fa762f5397fd3cafdb17e2edb1385e462408a1 |
| 20261110140842 | tighten_permissions_and_complete_admin_unit_workflow | 1 | 79bee2f1f1a2bc3df0417fb50fa2d55df4d467209f8cd70588493bfc38a6f264 |
| 20261110140914 | complete_unit_and_household_admin_operations | 1 | dbc0f4ae7288e58bd058ac6262b54ee2bd570b8dbfa2192c4e9ebefa23da8d64 |
| 20261110140925 | add_integrity_indexes_and_updated_at_triggers | 1 | c6833b3996b7441377e281ccf52d8d335805331c6e96318c125e10644d199334 |
| 20261110140955 | lock_down_anon_and_authenticated_grants | 1 | 2ab7724f88c1b7de6d06a3f87f419bec6f8d90a8e82bd6c7b1b55cb48830c5e5 |
| 20261110141101 | use_cryptographic_randomness_for_parcel_otp | 1 | 87c09013da78ddebc99c10b20dea4422f23a0f64eca32e6f6c3a149bb0bd41c3 |
| 20261110234639 | android_read_models_and_account_profile_support | 1 | 6a2116f18249a9ae055c2eedc770e7c3ed749f0d03cdcee89f584172dcd28f7e |
| 20261110235708 | admin_approve_resident_and_assign_unit_atomically | 1 | a84d7a18afc95f1321322337546b9859f3076c1278961a37cdaa88daffb50a93 |
| 20261110235805 | admin_approve_existing_household_member | 1 | eb950c04879aaaf0f760ae108cfa9d215de71888bf9dd8efc315d7440d35a26d |
| 20261114014030 | cvpms_resident_registration_access_key | 1 | 0767731409c06a02aabf155811e5f2271e1d73a191eb9f52dcf1deb922aed70e |
| 20261116090000 | household_parcel_privacy_foundation | 1 | 5461230d4fd4ff0621a2817e738381bdd55e1359179d73eff7aa5de165c6c864 |
| 20261116150000 | unified_registration_and_unit_keys | 1 | 7018eaae52a5c9377e7604f58b150e65a1fac5313066142f29073b027c08c071 |
| 20261116160000 | admin_remove_resident_from_unit | 1 | 78ff839ad8bcfc5f04f04fa19d2b41a112cad67319e0c8687478af050554b737 |
| 20261116170000 | restore_unit_access_key_status_rpc | 1 | c34fbbe9103d1b51bad421922067415ff1c1b3af64bae1627f5e79fb27994d0d |
| 20261116180000 | household_member_list_excludes_self | 1 | 71867f27765d7b97d6ae432eeffc694da2e41494c7b021e244ca204df8a2651c |
| 20261119043905 | lock_down_unit_access_key_rate_limits_rls | 1 | 1acb8423c4df3894dbd111355cfbd8c4ec153f939c44a4f4eaf3fff6de72543c |
| 20261119063020 | unit_access_key_admin_reveal | 1 | f4b1a8b7d2190fbe35e6a48236c142e6aa8f88a17da54dda74c4a62e3635bb8a |
| 20261119063028 | admin_seed_demo_fixtures_rpc | 1 | e63a546f3a35a3bda4c83700cfc43677b918d0d08dd1703bbaae83a1b9bef648 |
| 20261119094505 | unit_access_key_admin_reveal | 1 | f4b1a8b7d2190fbe35e6a48236c142e6aa8f88a17da54dda74c4a62e3635bb8a |
| 20261119094523 | admin_seed_demo_fixtures_rpc | 1 | e63a546f3a35a3bda4c83700cfc43677b918d0d08dd1703bbaae83a1b9bef648 |
| 20261119100000 | cvpms_3nf_parcel_schema_and_privacy_rls | 1 | cf0851c2c7e53e08f1c3ad77266dc8d8ccf157a5a89ec0308ea6c4378eccc11f |
| 20261119131002 | remove_admin_demo_seed_and_assign_existing_households | 1 | 14a661d5742ba4e866013def9548255b05f23eec7d6327067d9f7ab01d82aafe |
| 20261121021643 | resident_visitor_preapproval_legacy_rpc_compat | 1 | 765f3c2bcafb6196722f4345041737c3d8ad06ade978ea39ce3bd8273b70db93 |
| 20261121171350 | expand_realistic_community_scenarios | 1 | f5214982c3567800bce84cc0d501ec57349bc2caf3663a56feb464a9bee62254 |
| 20261121171626 | complete_community_sample_fixtures | 1 | 2e228f78c8acaf7a214e24df478ad7d1df2dd6803d8acdbfaa1b6f60a5dd8e61 |
| 20261121171836 | seed_private_grace_parcel | 1 | 2716bff4f2e2abb4a0f7ae94f7dbf9bf2ff2cdd08e9b2316795e1d8cb83213aa |
| 20261122065416 | retire_household_invitation_primary_member_model | 1 | 4529eabb5d21f3322d21086bc04db70de3e3c688eac39d06a72cdcd8e3c6a5d4 |
| 20261122081717 | standardize_visitor_preapproval_optional_arguments | 1 | 31e1ac0016450b4657df1f11f3013236c7fbfccb71545351e050f1ce3a16210a |
| 20261122083406 | visitor_pass_recovery_and_notifications | 1 | 59876a3f78024a7545e47a2143baa8871c6f27cb521d7cedbc3c59ec083177bd |
| 20261122090404 | restrict_notification_updates | 1 | afe13c84518b79a03779b3eaad49b5a8ba3324dcad5c443b988b923a3d7edd52 |
| 20261122091215 | fix_visitor_pass_reissue_ambiguous_column | 1 | 4aa38beb313b265654880170df90ce5846c0ff5673cbc3ed83c47d2f3f7d4824 |
| 20261122105115 | support_modern_supabase_secret_keys_for_registration | 1 | 2a0a141745d6dd8ccc0fd6a5c9a7ef57477e388ec1fe6237a3da43d02e00c46f |
| 20261122115720 | guard_parcel_identity_and_workflow_fixes | 1 | 09736e796cd8a35ee84cc88e66e334b7155d120bc34a0df5cd43073df6b4ca06 |
| 20261122120211 | restore_legacy_parcel_intake_rpc | 1 | 1c162d40ab0de50299af899c9a817ba703b26a704cef6e9d3c6445826df8d502 |
| 20261122120608 | ensure_parcel_labels_for_all_intake_paths | 1 | 2ac2f0d56717feeb404c72781f7cf1ccf1c7f18c72a07b8ee40af4559a17db12 |
| 20261122145832 | guard_parcel_four_argument_rpc_compat | 1 | 05dec2cc1d47c0495cbacce5245a3d264d166ec451252835d40c47139b114eb3 |

## Reconciliation findings

- The source tree contained 36 migration files before the new forward migration for resident blocking / inactive-unit QR invalidation. All 36 migration **names** existed in the hosted ledger.
- The hosted ledger contained 38 rows. The extra two rows were duplicate executions of two idempotent migration scripts:
  - `unit_access_key_admin_reveal`: versions `20261119063020` and `20261119094505`; both have the same SQL SHA-256.
  - `admin_seed_demo_fixtures_rpc`: versions `20261119063028` and `20261119094523`; both have the same SQL SHA-256.
- Eight source migrations had different timestamps from the single/duplicate production records. Seven SQL statement bodies matched their source files byte-for-byte after trimming leading/trailing whitespace. The remaining RLS migration had the same two SQL statements and effects; only introductory comments/blank-line formatting differ.
- The source baseline `20261110140722_cvpms_core_schema_and_rls.sql` is deliberately a recovered cumulative schema snapshot for clean local CI. It is not the original hosted migration SQL and must not be replayed against Production. Historical versions 2–8 were not committed when first run and are represented by no-op source markers; the cumulative schema is included in the baseline.
- The former `docs/SUPABASE_MIGRATION_HISTORY.md` referred to `20261122150000` as a final migration, but that version is absent from the live ledger and current source tree. The active cleanup version in the live/source record is `20261122065416`.

## Exact metadata-only repair plan

Mark these ten hosted versions reverted:

`20261119043905 20261119063020 20261119063028 20261119094505 20261119094523 20261119131002 20261122105115 20261122115720 20261122120211 20261122120608`

Then mark these eight source-controlled canonical versions applied:

`20261119130000 20261119150000 20261119160000 20261119190000 20261122110000 20261122123000 20261122125500 20261122132000`

The operation changes only `supabase_migrations.schema_migrations` tracking metadata. It does not re-run, reverse, or modify schema/data SQL. Keep this backup and the command output as the reconciliation record.
