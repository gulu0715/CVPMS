# CVPMS Database Refactor — 23-Entity Target

**Branch:** `feature/database-23-entity-normalization`  
**Baseline:** `main` at `f0cecd5dcbedc47447cc2c9f83301f58bad41ad3`  
**Target:** the user-confirmed 23 entities plus external `auth.users`.  
**Deployment:** source-only; no hosted Supabase connection or migration execution.

## 1. What Phase 1 changes

The first forward migration introduces the eight normalized relationship entities that are missing from the current 15-table physical schema:

- `visitor_record_check_ins`
- `visitor_record_check_outs`
- `parcel_receivers`
- `parcel_recipients`
- `parcel_collection_collectors`
- `parcel_collection_verifiers`
- `parcel_share_owners`
- `parcel_share_recipients`

It also introduces the target surrogate `profiles.profiles_id` and named target identifier columns for the existing entity rows. The existing `id` columns remain available to the current Android/PostgREST contract in this compatibility phase.

The migration backfills historical check-in/check-out actors, parcel receiver/owner roles, collection collector/verifier roles, and share owner/delegate parties. It aborts rather than silently dropping rows when a legacy actor cannot be resolved to a profile, when visitor checkout actor/time fields are inconsistent, or when a share party is invalid.

Four database triggers keep the new relationship entities synchronized while existing RPCs and the APK still write/read the legacy columns. The new child entities have RLS enabled and direct grants revoked from `anon`, `authenticated`, and `service_role`; they are not new public client endpoints.

## 2. Compatibility boundary

Phase 1 is intentionally additive. It does **not** remove or rename:

- `profiles.id`
- `visitor_records.checked_in_by / checked_in_at / checked_out_by / checked_out_at`
- `parcels.received_by / recipient_user_id`
- `parcel_collections.collected_by / verified_by / verified_at`
- `parcel_shares.owner_user_id_snapshot / shared_with_user_id`

Those fields remain the current compatibility write source and the triggers mirror their values into the new normalized children. This prevents the existing 0.2.0 Android contract and existing RPCs from breaking during the first database step. The legacy values are not to be treated as a second long-term source of truth; they are temporary migration shadows.

The named entity identifiers added to current tables are unique aliases in Phase 1, not yet each table's actual PRIMARY KEY. Existing primary keys and foreign keys are retained until all dependent SQL functions, policies, API views, and Android code have been migrated. This distinction is deliberate and must remain visible in release notes.

## 3. Remaining database phases

### Phase 2 — Move canonical relationships

Update all database RPCs, triggers, RLS policies and internal helper functions to read/write the normalized child entities as their canonical actor/role records. Move remaining target foreign keys to the exact parent key names in the approved dictionary:

- `Residential_Units_id` → `ResidentialUnits.Residential_Units_id`
- `Profiles_id` → `Profiles.Profiles_id`
- `Visitor_Records_id` → `VisitorRecords.Visitor_Records_id`
- `Parcels_id` → `Parcels.Parcels_id`
- `Parcel_Collections_id` → `ParcelCollections.Parcel_Collections_id`
- `Parcel_Shares_id` → `ParcelShares.Parcel_Shares_id`

Move parcel notification and audit actor references to `Profiles_id`; retain `UserNotifications.id` as the Auth identity FK. Keep Unit Access Keys and rate limits in `app_private`.

### Phase 3 — Complete the named primary keys and compatibility API

After Phase 2 proves every existing FK and SQL function has been migrated, promote the target identifier columns to actual primary keys. Preserve the old snake_case PostgREST relations/columns as explicitly secured compatibility views or RPC read models. Do not create ordinary public views without `security_invoker = true`; views must preserve the intended underlying RLS behaviour.

### Phase 4 — Remove compatibility shadows

Only after the APK/API contract is moved and the tests prove no consumers still use flattened actor columns, remove legacy shadow fields and their synchronization triggers. This is a separate forward migration, not part of Phase 1.

## 4. Required validation

Before merging this branch:

1. Rebuild a clean isolated local Supabase database from all source migrations.
2. Run the existing database contract tests and the new `23_entity_relationship_normalization_contract.sql`.
3. Verify backfill row counts against all source parent records and all non-null actor columns.
4. Run `supabase db lint --level error`, with particular review of RLS, trigger functions and grants.
5. Run Android unit/UI tests to confirm no current PostgREST relation contract was changed.
6. Review the migration against a read-only snapshot of the hosted schema and the exact release bundle/source artifact before preparing any deployment.

The migration is designed for an isolated local rebuild first. It has not been applied to the hosted `cvpms-backend` project. No production schema, data, migration history, Auth user or Edge Function was changed by this branch work.
