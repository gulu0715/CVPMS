# CVPMS Database Refactor — 23-Entity Target

**Branch:** \`feature/database-23-entity-normalization\`  
**Baseline:** \`main\` at \`f0cecd5dcbedc47447cc2c9f83301f58bad41ad3\`  
**Target:** the confirmed 23 CVPMS entities plus external \`auth.users\`.  
**Deployment boundary:** source-only. No hosted Supabase schema, data, migration history, Auth users, Edge Functions, project settings or production operations have been changed.

## 1. Naming convention

The conceptual model is authoritative. Physical SQL follows the repository's lowercase \`snake_case\` convention. For example, \`Profiles_id\` maps to \`profiles_id\`, and \`Visitor_Record_Check_Ins_id\` maps to \`visitor_record_check_ins_id\`. This is a naming conversion only.

## 2. Primary-key status — promoted

The new migration \`20261125044000_cvpms_promote_all_23_entity_primary_keys.sql\` promotes every target identifier to an actual single-column PostgreSQL PRIMARY KEY. This includes the 15 pre-existing CVPMS entities and the eight normalized relationship entities.

| Target entity | Physical table | Actual primary key |
|---|---|---|
| Profiles | \`public.profiles\` | \`profiles_id\` |
| ResidentialUnits | \`public.residential_units\` | \`residential_units_id\` |
| UnitMemberships | \`public.unit_memberships\` | \`unit_memberships_id\` |
| VisitorPreApprovals | \`public.visitor_pre_approvals\` | \`visitor_pre_approvals_id\` |
| VisitorPasses | \`public.visitor_passes\` | \`visitor_passes_id\` |
| VisitorRecords | \`public.visitor_records\` | \`visitor_records_id\` |
| VisitorRecordCheckIns | \`public.visitor_record_check_ins\` | \`visitor_record_check_ins_id\` |
| VisitorRecordCheckOuts | \`public.visitor_record_check_outs\` | \`visitor_record_check_outs_id\` |
| Parcels | \`public.parcels\` | \`parcels_id\` |
| ParcelReceivers | \`public.parcel_receivers\` | \`parcel_receivers_id\` |
| ParcelRecipients | \`public.parcel_recipients\` | \`parcel_recipients_id\` |
| ParcelCollectionCredentials | \`public.parcel_collection_credentials\` | \`parcel_collection_credentials_id\` |
| ParcelCollections | \`public.parcel_collections\` | \`parcel_collections_id\` |
| ParcelCollectionCollectors | \`public.parcel_collection_collectors\` | \`parcel_collection_collectors_id\` |
| ParcelCollectionVerifiers | \`public.parcel_collection_verifiers\` | \`parcel_collection_verifiers_id\` |
| ParcelNotifications | \`public.parcel_notifications\` | \`parcel_notifications_id\` |
| ParcelShares | \`public.parcel_shares\` | \`parcel_shares_id\` |
| ParcelShareOwners | \`public.parcel_share_owners\` | \`parcel_share_owners_id\` |
| ParcelShareRecipients | \`public.parcel_share_recipients\` | \`parcel_share_recipients_id\` |
| UserNotifications | \`public.user_notifications\` | \`user_notifications_id\` |
| AuditLogs | \`public.audit_logs\` | \`audit_logs_id\` |
| RegistrationAccessKeys | \`app_private.registration_access_keys\` | \`registration_access_keys_id\` |
| UnitAccessKeyRateLimits | \`app_private.unit_access_key_rate_limits\` | \`unit_access_key_rate_limits_id\` |

The contract test \`supabase/tests/23_entity_primary_key_contract.sql\` checks the catalog's actual primary-key constraints for all 23 tables. It does not accept a merely unique index as equivalent.

## 3. Special key mappings and compatibility

### Profiles

- \`profiles.profiles_id\` is now the real CVPMS primary key.
- \`profiles.id\` remains the UUID foreign key to \`auth.users(id)\`.
- \`profiles.id\` has a separate unique index so existing app/RPC foreign keys using Auth UUIDs remain valid during transition.

### UserNotifications

This entity had the largest naming collision in the old schema. Previously, \`id\` was the notification row key and \`recipient_user_id\` was the Auth user key. The target model requires:

- \`user_notifications_id\`: notification row primary key.
- \`id\`: foreign key to \`auth.users(id)\`.
- \`recipient_user_id\`: temporary legacy write/read alias, synchronized with \`id\` by a trigger.

Android notification IDs and mark-as-read filters have been updated to use \`user_notifications_id\` for the row key and \`id\` for the signed-in Auth user. Existing SQL notification inserts that still supply \`recipient_user_id\` remain compatible during the API migration.

### UnitAccessKeyRateLimits

- \`unit_access_key_rate_limits_id\` is now the primary key.
- \`ip_fingerprint\` remains UNIQUE (not the PK) because the existing service-side rate-limit function uses \`ON CONFLICT (ip_fingerprint)\`. Removing that conflict target before migrating the RPC would break registration rate limiting.

### Former row IDs

For the other 13 legacy entities whose old \`id\` values are still read by the current Android/RPC contract, those values remain as UNIQUE compatibility keys. They are no longer the table primary keys. The target-named identifiers are the real primary keys.

## 4. Target foreign keys

The preceding migration \`20261125042000_cvpms_align_all_target_foreign_keys.sql\` adds named target relationships and actual FK constraints for:

- UnitMemberships → ResidentialUnits, Profiles
- VisitorPreApprovals → ResidentialUnits, Profiles
- VisitorPasses → VisitorPreApprovals
- VisitorRecords → optional VisitorPreApprovals and ResidentialUnits
- Parcels → ResidentialUnits
- ParcelCollectionCredentials → Parcels, Profiles
- ParcelCollections → Parcels
- ParcelNotifications → Parcels, Profiles
- ParcelShares → Parcels
- AuditLogs → nullable Profiles actor reference
- RegistrationAccessKeys → optional ResidentialUnits reference

The PK-promotion migration temporarily captures inbound FK definitions, drops them before replacing the old primary keys, and restores them afterward. The 16 target FK constraints are then validated against their target parent primary keys. Legacy FK constraints are also restored to the old unique compatibility keys.

## 5. Eight normalized relationship entities

Phase 1 adds and backfills these independent entities:

- \`visitor_record_check_ins\` and \`visitor_record_check_outs\`
- \`parcel_receivers\` and \`parcel_recipients\`
- \`parcel_collection_collectors\` and \`parcel_collection_verifiers\`
- \`parcel_share_owners\` and \`parcel_share_recipients\`

Each has its own actual primary key and target parent/profile foreign keys. The one-to-one relationships use unique parent FKs. RLS is enabled and direct table grants are revoked from client and service roles.

The initial backfill fails instead of silently dropping unresolved historical actors or inconsistent visitor checkout data.

## 6. Remaining differences — still not the final clean schema

The primary-key requirement is now represented in source as actual PostgreSQL PK constraints. However, the old API/RPC contract still uses several legacy fields. These fields are intentionally retained as compatibility shadows, not treated as the target model:

1. Old FK columns such as \`unit_id\`, \`user_id\`, \`created_by\`, \`preapproval_id\`, \`parcel_id\`, \`authorized_user_id\`, \`recipient_user_id\` and \`actor_id\` still exist beside the named target FK columns.
2. Flattened actor fields on VisitorRecords, Parcels, ParcelCollections and ParcelShares still exist. Synchronization triggers mirror them into the eight normalized child entities.
3. Existing RPCs, RLS policies and some app read models still use legacy FK/actor columns. They have not all been changed to read/write exclusively through the target child entities.
4. \`UserNotifications.recipient_user_id\` remains as a synchronized transitional field while the new \`id\` is canonical.

These are the remaining compatibility differences. Removing them now without first migrating every SQL routine, RLS policy, fixture, Android query/update path and registration workflow could break current user flows. They should be retired only after the next source migration rewrites those dependants and local end-to-end tests prove the new contract works.

Nullability intentionally retains historical behavior: walk-in VisitorRecords may have no pre-approval/Unit link; an unassigned staff-only Parcel has no ParcelRecipients row; AuditLogs may keep a null actor after profile deletion; old unbound RegistrationAccessKeys may retain a null Unit reference.

## 7. Required verification and deployment boundary

Before merging or deploying:

1. Rebuild a clean isolated local Supabase database from every committed migration.
2. Run all existing pgTAP contracts plus the three 23-entity contracts (relationship normalization, target FK alignment and true primary keys).
3. Verify all historical backfills and target FK mappings.
4. Run \`supabase db lint --level error\` and review policies, trigger functions, grants and indexes.
5. Run Android unit/UI tests and exercise Admin, Guard and Resident flows using local demo data.
6. Compare the resulting source schema against a read-only hosted-schema snapshot and the exact release APK/source bundle before any production migration is prepared.

**Current status:** the new migration and client compatibility changes are committed to the draft PR branch only. It has not been applied to hosted Supabase; the PR must remain draft and must not be merged or deployed until local validation is complete and explicitly approved.
