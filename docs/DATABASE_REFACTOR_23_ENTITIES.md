# CVPMS Database Refactor — 23-Entity Target

**Branch:** `feature/database-23-entity-normalization`  
**Baseline:** `main` at `f0cecd5dcbedc47447cc2c9f83301f58bad41ad3`  
**Target:** the 23 entities listed in the confirmed model, plus external `auth.users`.  
**Deployment boundary:** source-only. No hosted Supabase connection, SQL execution, migration repair, Edge Function deployment or production data operation has been performed.

## 1. Naming and correspondence rules

The conceptual model remains the user's 23-entity list. In the actual Supabase source, the existing convention is lowercase `snake_case` table/column names. Therefore the logical attributes map as follows:

- `Profiles_id` → `profiles_id`
- `Residential_Units_id` → `residential_units_id`
- `Visitor_Pre_Approvals_id` → `visitor_pre_approvals_id`
- `Visitor_Record_Check_Ins_id` → `visitor_record_check_ins_id`
- `Parcel_Collection_Credentials_id` → `parcel_collection_credentials_id`

This changes casing/word separators only. It does not change the entity meaning or the parent-child relationship.

## 2. Mapping of all 23 target entities

The first two source migrations in this branch add target identifiers and split the eight relationships; the third adds named target-FK columns to the original entities. Fields described as *compatibility aliases* are populated and constrained, but are not yet the table's true primary/canonical FK. The current APK/RPC still uses its legacy columns until the later API migration.

| Target entity | Physical table | Target PK / FK mapping and current status |
|---|---|---|
| Profiles | `public.profiles` | `profiles_id` added as unique target identifier; `id` remains the Auth UUID FK to `auth.users(id)`. Legacy `id` is still the physical PK for compatibility. |
| ResidentialUnits | `public.residential_units` | `residential_units_id` aliases the current `id`; generated and unique. Existing Block/Unit/Floor/IsActive/timestamps retained. |
| UnitMemberships | `public.unit_memberships` | `unit_memberships_id` aliases `id`; new constrained aliases `residential_units_id` from `unit_id` and `profiles_id` from `user_id`. |
| VisitorPreApprovals | `public.visitor_pre_approvals` | `visitor_pre_approvals_id` aliases `id`; new constrained `residential_units_id` from `unit_id` and `profiles_id` from `created_by`. |
| VisitorPasses | `public.visitor_passes` | `visitor_passes_id` aliases `id`; new `visitor_pre_approvals_id` from `preapproval_id`. Token hash, expiry, used time and creation time remain. |
| VisitorRecords | `public.visitor_records` | `visitor_records_id` aliases `id`; new optional `visitor_pre_approvals_id` and `residential_units_id` aliases map from `preapproval_id` and `unit_id`. Visitor details, EntryMethod, Status and Notes remain. |
| VisitorRecordCheckIns | `public.visitor_record_check_ins` | New split table: own target ID, `visitor_records_id`, `profiles_id`, `checked_in_at`. Backfilled from old VisitorRecords check-in actor/time. |
| VisitorRecordCheckOuts | `public.visitor_record_check_outs` | New optional split table: own target ID, `visitor_records_id`, `profiles_id`, `checked_out_at`. No row exists until a checkout is recorded. |
| Parcels | `public.parcels` | `parcels_id` aliases `id`; `residential_units_id` maps from `unit_id`. Recipient/receiver role references are split into the two child entities below. Existing recipient snapshot, courier, tracking, status, times and ParcelLabel remain. |
| ParcelReceivers | `public.parcel_receivers` | New split table: own target ID, unique `parcels_id`, `profiles_id`; backfilled from legacy `parcels.received_by`. |
| ParcelRecipients | `public.parcel_recipients` | New optional split table: own target ID, unique `parcels_id`, `profiles_id`; backfilled from `parcels.recipient_user_id`. No row means an unassigned/staff-only parcel. |
| ParcelCollectionCredentials | `public.parcel_collection_credentials` | `parcel_collection_credentials_id` aliases `id`; new constrained `parcels_id` from `parcel_id` and `profiles_id` from `authorized_user_id`. OTP hash/expiry/attempt/lock/used/revoked/create fields remain. |
| ParcelCollections | `public.parcel_collections` | `parcel_collections_id` aliases `id`; new `parcels_id` from `parcel_id`. Collector, verifier and verification time are also normalized into separate child entities below. |
| ParcelCollectionCollectors | `public.parcel_collection_collectors` | New split table: own target ID, unique `parcel_collections_id`, `profiles_id`; backfilled from `parcel_collections.collected_by`. |
| ParcelCollectionVerifiers | `public.parcel_collection_verifiers` | New split table: own target ID, unique `parcel_collections_id`, `profiles_id`, `verified_at`; backfilled from `verified_by` and `verified_at`. |
| ParcelNotifications | `public.parcel_notifications` | `parcel_notifications_id` aliases `id`; new constrained `parcels_id` from `parcel_id` and `profiles_id` from `recipient_user_id`. Notification type/title/message/read/create fields remain. |
| ParcelShares | `public.parcel_shares` | `parcel_shares_id` aliases `id`; new `parcels_id` from `parcel_id`. Owner/delegate identities are split into two child entities below. |
| ParcelShareOwners | `public.parcel_share_owners` | New split table: own target ID, unique `parcel_shares_id`, `profiles_id`; backfilled from `owner_user_id_snapshot`. |
| ParcelShareRecipients | `public.parcel_share_recipients` | New split table: own target ID, unique `parcel_shares_id`, `profiles_id`; backfilled from `shared_with_user_id`. |
| UserNotifications | `public.user_notifications` | `user_notifications_id` aliases the legacy row `id`. The target model's Auth FK `id` maps to legacy `recipient_user_id` because the old physical `id` column is already the notification row PK. A later compatibility/API migration must rename/re-map this collision safely. |
| AuditLogs | `public.audit_logs` | `audit_logs_id` aliases the identity PK `id`; new `profiles_id` maps from legacy `actor_id`. It remains nullable to preserve historical logs when a user/profile is deleted (`actor_id` currently uses `ON DELETE SET NULL`). |
| RegistrationAccessKeys | `app_private.registration_access_keys` | `registration_access_keys_id` aliases `id`; new `residential_units_id` maps from `unit_id`. It remains nullable for retained legacy/unbound keys; current Unit key creation is Unit-bound. KeyHash/KeyValue remain private. |
| UnitAccessKeyRateLimits | `app_private.unit_access_key_rate_limits` | `unit_access_key_rate_limits_id` added as a unique UUID target identifier; `ip_fingerprint` remains the current physical PK for compatibility. `window_started_at` and `attempt_count` remain. |

External identity: `auth.users(id)` remains owned by Supabase Auth and is not counted as one of the 23 CVPMS entities.

## 3. What has been implemented in this branch

### Phase 1 — split relationship entities and add target IDs

- Add the eight relationship entities: VisitorRecordCheckIns, VisitorRecordCheckOuts, ParcelReceivers, ParcelRecipients, ParcelCollectionCollectors, ParcelCollectionVerifiers, ParcelShareOwners and ParcelShareRecipients.
- Add target identifiers to the existing entity tables. Existing IDs remain available for the current Android/PostgREST API.
- Backfill historical actor/role data. The migration aborts if legacy actors cannot be resolved to Profiles or visitor checkout actor/time values are inconsistent.
- Add synchronization triggers for the eight split entities. The current flattened columns remain the compatibility write source until RPC/API migration.
- Enable RLS and revoke direct table grants on the eight new public relationship entities.

### Phase 1.1 — align the remaining target foreign-key names

- Add constrained target-FK aliases to UnitMemberships, VisitorPreApprovals, VisitorPasses, VisitorRecords, Parcels, ParcelCollectionCredentials, ParcelCollections, ParcelNotifications, ParcelShares, AuditLogs and RegistrationAccessKeys.
- Backfill and validate the aliases against the current legacy FK columns.
- Add real FK constraints to the target parent identifier columns.
- Add synchronization triggers so the current API continues writing its existing columns while the target FK values stay consistent.
- Keep `UserNotifications.id` mapping explicit because its legacy `id` is the notification row PK; the target Auth FK is currently `recipient_user_id`.

## 4. Important compatibility differences that are deliberate

1. **PK promotion is not complete yet.** The target-named identifiers are currently generated/unique aliases, not yet the actual PRIMARY KEYs. Promoting them requires migrating all existing FK constraints, functions, policies, seed scripts and API dependencies first.
2. **UserNotifications has an identifier-name collision.** The target model uses `User_Notifications_id` for its own PK and `id` for `auth.users.id`; the old API uses `id` for its own row PK and `recipient_user_id` for the Auth identity. These must be remapped through an explicit compatibility view/API transition, not by adding another `id` column.
3. **AuditLogs.Profiles_id is nullable during compatibility.** The existing system allows an actor profile to be removed while preserving the audit row. This is intentional historical-data retention, not a dropped relationship.
4. **RegistrationAccessKeys.Residential_Units_id is nullable for legacy keys.** Keep historical unbound keys intact; new active Unit keys should reference a Unit.
5. **UnitAccessKeyRateLimits still has `ip_fingerprint` as its physical PK.** Its new UUID identifier is unique but not promoted until the rate-limit RPC no longer uses `ON CONFLICT (ip_fingerprint)`.
6. **Casing follows the source convention.** The PascalCase names in the conceptual model map to lowercase snake_case SQL identifiers, not quoted mixed-case identifiers.

## 5. Remaining phases

### Phase 2 — make the normalized relationships canonical

Change every affected RPC, trigger, RLS policy, helper, fixture, and API read model to use the target relationship entities and target FK columns as the only canonical source. This includes removing direct dependence on the legacy flattened actor columns in business logic. The old columns remain only as an API compatibility layer while Android is migrated.

### Phase 3 — promote exact PKs and remap the compatibility API

Promote the target identifier columns to actual primary keys, move all internal FKs to the target PK names, and safely remap `UserNotifications`. Preserve the old snake_case PostgREST contract through explicitly secured compatibility views or RPC read models. Public views must use `security_invoker = true` where underlying RLS must apply.

### Phase 4 — remove old compatibility fields

After the Android/API contract is migrated and tests prove there are no remaining consumers, remove legacy duplicate actor/FK columns and temporary synchronization triggers. Keep this in a separate forward migration.

## 6. Required verification before merge or deployment

1. Rebuild a clean isolated local Supabase database from every committed migration.
2. Run existing DB contract tests plus `23_entity_relationship_normalization_contract.sql` and `23_entity_target_fk_alignment_contract.sql`.
3. Verify every backfill row count and every target FK match.
4. Run `supabase db lint --level error` and review RLS, trigger functions, grants and indexes.
5. Run Android unit/UI tests against the unchanged legacy API contract.
6. Compare the migrations with a read-only hosted-schema snapshot and the exact release source ZIP before preparing a deployment.

**Status:** source work only. The migrations have not been applied to the hosted `cvpms-backend` project. The open PR is draft and must not be merged or deployed until all local validation passes and the next phases are complete.
