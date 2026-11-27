# CVPMS Database Refactor — 22-Entity Target

**Branch:** `feature/database-23-entity-normalization`  
**Baseline:** `main` at `f0cecd5dcbedc47447cc2c9f83301f58bad41ad3`  
**Target:** the confirmed 22 CVPMS entities plus external `auth.users`.  
**Deployment boundary:** source-only. No hosted Supabase schema, data, migration history, Auth users, Edge Functions, project settings or production operations have been changed.

## 1. Naming convention

The conceptual model is authoritative. Physical SQL follows the repository's lowercase `snake_case` convention. For example, `Profiles_id` maps to `profiles_id`, and `Visitor_Record_Check_Ins_id` maps to `visitor_record_check_ins_id`. This is a naming conversion only.

## 2. Primary-key status — promoted

The historical migration `20261125044000_cvpms_promote_all_23_entity_primary_keys.sql` promoted the target identifiers at that stage of the refactor. The later forward migration `20261127020000_cvpms_consolidate_registration_rate_limits_into_audit_logs.sql` removes the standalone rate-limit table, leaving the final 22-entity schema documented below. Every remaining entity has an actual single-column PostgreSQL PRIMARY KEY.

| Target entity | Physical table | Actual primary key |
|---|---|---|
| Profiles | `public.profiles` | `profiles_id` |
| ResidentialUnits | `public.residential_units` | `residential_units_id` |
| UnitMemberships | `public.unit_memberships` | `unit_memberships_id` |
| VisitorPreApprovals | `public.visitor_pre_approvals` | `visitor_pre_approvals_id` |
| VisitorPasses | `public.visitor_passes` | `visitor_passes_id` |
| VisitorRecords | `public.visitor_records` | `visitor_records_id` |
| VisitorRecordCheckIns | `public.visitor_record_check_ins` | `visitor_record_check_ins_id` |
| VisitorRecordCheckOuts | `public.visitor_record_check_outs` | `visitor_record_check_outs_id` |
| Parcels | `public.parcels` | `parcels_id` |
| ParcelReceivers | `public.parcel_receivers` | `parcel_receivers_id` |
| ParcelRecipients | `public.parcel_recipients` | `parcel_recipients_id` |
| ParcelCollectionCredentials | `public.parcel_collection_credentials` | `parcel_collection_credentials_id` |
| ParcelCollections | `public.parcel_collections` | `parcel_collections_id` |
| ParcelCollectionCollectors | `public.parcel_collection_collectors` | `parcel_collection_collectors_id` |
| ParcelCollectionVerifiers | `public.parcel_collection_verifiers` | `parcel_collection_verifiers_id` |
| ParcelNotifications | `public.parcel_notifications` | `parcel_notifications_id` |
| ParcelShares | `public.parcel_shares` | `parcel_shares_id` |
| ParcelShareOwners | `public.parcel_share_owners` | `parcel_share_owners_id` |
| ParcelShareRecipients | `public.parcel_share_recipients` | `parcel_share_recipients_id` |
| UserNotifications | `public.user_notifications` | `user_notifications_id` |
| AuditLogs | `public.audit_logs` | `audit_logs_id` |
| RegistrationAccessKeys | `app_private.registration_access_keys` | `registration_access_keys_id` |

The contract test `supabase/tests/22_entity_primary_key_contract.sql` checks the catalog's actual primary-key constraints for all 22 entities. It does not accept a merely unique index as equivalent.

## 3. Special key mappings and compatibility

### Profiles

- `profiles.profiles_id` is now the real CVPMS primary key.
- `profiles.id` remains the UUID foreign key to `auth.users(id)`.
- `profiles.id` has a separate unique index so existing app/RPC foreign keys using Auth UUIDs remain valid during transition.

### UserNotifications

This entity had the largest naming collision in the old schema. Previously, `id` was the notification row key and `recipient_user_id` was the Auth user key. The final mapping is now:

- `user_notifications_id`: notification row primary key.
- `id`: the sole foreign key to `auth.users(id)`.
- The old `recipient_user_id` column and its synchronization trigger have been removed.
- The two notification-producing SQL routines now insert directly into `id`; Android notification row-ID, mark-as-read and read-all paths use the same target mapping.

### Unit Access Key attempt tracking

The standalone `app_private.unit_access_key_rate_limits` table is retired by the forward migration `20261127020000_cvpms_consolidate_registration_rate_limits_into_audit_logs.sql`. The trusted `consume_unit_access_key_attempt(...)` RPC now records each allowed attempt in `public.audit_logs` using the HMAC-based IP fingerprint in `entity_id` and the fixed-window metadata in `metadata`.

A transaction-level advisory lock serializes attempts for the same fingerprint before the recent audit events are counted. This preserves the per-IP fixed-window limit under concurrent requests without adding another CVPMS entity. The forward migration first copies any still-active legacy window counts into AuditLogs before dropping the former state table. The raw IP address and the plaintext Unit Access Key are not written to AuditLogs. Rate-limit records older than 24 hours are pruned, matching the previous operational-state retention; ordinary business audit records are never removed by this cleanup.

### Former row IDs

For the other 13 legacy entities whose old `id` values are still read by the current Android/RPC contract, those values remain as UNIQUE compatibility keys. They are no longer the table primary keys. The target-named identifiers are the real primary keys.

## 4. Target foreign keys

The preceding migration `20261125042000_cvpms_align_all_target_foreign_keys.sql` adds named target relationships and actual FK constraints for:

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

- `visitor_record_check_ins` and `visitor_record_check_outs`
- `parcel_receivers` and `parcel_recipients`
- `parcel_collection_collectors` and `parcel_collection_verifiers`
- `parcel_share_owners` and `parcel_share_recipients`

Each has its own actual primary key and target parent/profile foreign keys. The one-to-one relationships use unique parent FKs. RLS is enabled and direct table grants are revoked from client and service roles.

The initial backfill fails instead of silently dropping unresolved historical actors or inconsistent visitor checkout data.

## 6. Final relationship-column cutover — source migration added

Migration `20261126150000_cvpms_phase3b_retire_legacy_relationship_fields.sql` moves the schema from compatibility mode to target-only relationship storage:

- It preflights every parent/child relationship and rejects inconsistent historical receiver, Owner, Collector, Verifier, check-in, check-out, Share Owner, or Delegate facts.
- It removes the four flattened-actor synchronization triggers and eleven legacy-FK synchronization triggers, together with their functions.
- It turns generated alias IDs into independent target IDs while preserving all existing target UUIDs and FK values.
- It removes former row-ID aliases and flattened fields from the former parent tables. `Profiles.id` and `UserNotifications.id` remain only as Auth UUID foreign keys.
- It makes required target FKs NOT NULL, while retaining the confirmed optional VisitorRecord, AuditLogs, and RegistrationAccessKeys relationships.

The eight normalized relationship tables own their facts: check-in/out actors and times; Parcel receivers and owners; collection collectors and verifiers; Share owners and delegates. Their 16 FKs point directly to actual target PK columns.

Migration `20261126160000_cvpms_explicit_auth_profile_and_unit_api_ids.sql` establishes explicit `auth_user_id`, `profiles_id`, and `residential_units_id` fields in the Admin/Household read models. Migration `20261126161000_cvpms_admin_account_audit_target_profile_fk.sql` keeps the Admin account mutation's input as Auth UUID but writes its actor to `audit_logs.profiles_id`.

Android DTOs and Compose routes use `auth_user_id` for Auth-account operations, `profiles_id` for Profile relationships, and target Unit/Parcel identifiers for business relationships. The realistic local seed writes only target fields and normalized child entities.

## 7. Additional database-level integrity invariants

The forward migration `20261127010000_cvpms_enforce_unit_and_key_integrity.sql` adds two rules that follow directly from the confirmed registration and Unit-change workflow:

- A Resident may have only one active Unit membership at a time. Multiple independent Residents may still belong to the same Unit. Inactive membership rows remain as history.
- A Unit Access Key may remain unbound only as inactive legacy history. Every active key must reference exactly one ResidentialUnit. Each Unit can have at most one active key.

The existing schema also enforces these cardinalities with unique indexes:

- One current VisitorPass row per VisitorPreApproval.
- One ParcelCollection event per Parcel.
- One ParcelCollectionCredentials row per Parcel/Profile pair.
- One active Unit Access Key per ResidentialUnit.

Optional relationship fields are intentional:
- `visitor_records.visitor_pre_approvals_id`: walk-in visitors do not have a pre-approval.
- `visitor_records.residential_units_id`: historical gate records can remain after a Unit is physically removed; normal QR and walk-in workflows always supply a Unit.
- `audit_logs.profiles_id`: system-originated audit events may have no user actor.
- `registration_access_keys.residential_units_id`: retained inactive legacy keys may be unbound; the new CHECK constraint prohibits active unbound keys.

All 21 exposed public entity tables have RLS enabled. `app_private.registration_access_keys` is the only private application table and has RLS enabled with no direct client SELECT privilege. A dedicated pgTAP contract verifies these conditions together with membership, key, visitor-pass, collection and credential uniqueness.
The private RegistrationAccessKeys store keeps both `key_hash` for cryptographic validation and `key_value` for the audited Admin-only reveal workflow. The latter is not directly readable by `anon` or `authenticated`; it is returned only by the role-checked `admin_get_unit_access_key` RPC. Treat the retained `key_value` as sensitive server-side secret material, not as a hash-only storage design.

The follow-up migration `20261127060000_cvpms_secure_resident_unit_change.sql` hardens the self-service Unit-change workflow. The function locks source/destination Units in a deterministic order, invalidates the departing Resident's old source-Unit Access Key and issues a replacement only when the source Unit remains active with a current key. It revokes active parcel shares and unused credentials, returns the departing Owner's pending parcels to the unassigned staff queue, preserves completed Parcel history and records the transfer in AuditLogs. The isolated contract `supabase/tests/resident_unit_change_security_workflow.sql` covers these effects and the modern `request.jwt.claims` service-role path. It is source-reviewed but has not yet been executed on the current PR head.

The subsequent migration `20261127070000_cvpms_deliver_private_parcel_otp_notifications.sql` completes the Parcel notification handover. Receiving or assigning a Parcel issues an Owner-specific hashed OTP and places the plaintext only in that Owner's recipient-scoped ParcelNotifications row; creating a share issues a different Delegate OTP and notice. Regeneration refreshes the matching recipient's notice. Share revocation and pending Owner unassignment replace previously delivered codes with explicit invalidation notices. After successful collection, a ParcelCollections trigger removes the old code from every Owner/Delegate notification and changes the message to the collected state. The Guard intake RPC continues returning NULL for OTP fields, so staff never see the recipient's code. These are in-app notifications shown in the authenticated Notifications screen; they are not Android push notifications. The isolated contract `supabase/tests/parcel_notification_otp_delivery_workflow.sql` covers initial delivery, Guard assignment, recipient isolation, regeneration, revocation, post-collection invalidation and verifies that the internal OTP issuer cannot be executed directly by anon/authenticated/service_role. The extended `role_workflow_integration.sql` also checks post-collection invalidation; these tests have not yet been executed.

Concurrency follow-up migrations `20261127080000_cvpms_serialize_parcel_otp_and_unit_change_locks.sql` and `20261127090000_cvpms_lock_resident_membership_before_parcel_operations.sql` standardize related lock ordering. Unit changes and Admin membership removals lock Profile/Unit first, then pre-lock affected Parcels by ID before Share/OTP mutations. Guard OTP verification and Resident OTP regeneration lock Parcel, matching Share rows (including revoked history when preserving error semantics), then OTP credentials. Guard receipt/assignment and Resident Share creation lock relevant Profiles/Memberships before Unit and Parcel rows; Owner Share revocation locks Parcel before Share and credential. This prevents concurrent Unit changes, Delegate reissues, Share revocation and collection attempts from using opposite row-lock orders. The nine-assertion contract `supabase/tests/parcel_workflow_lock_order_contract.sql` checks the source-level lock sequence; it has not been executed against PostgreSQL.

**Verification status:** migration replay, test fixtures and the 22-entity PK/FK/normalization/nullability contracts have passed on a previous PR head. Every later commit triggers a new CI run; the latest head must pass the complete suite before this work can be accepted. This is not final acceptance yet.

## 8. Required verification and deployment boundary

Before merging or deploying:

1. Rebuild a clean isolated local Supabase database from every committed migration.
2. Run all existing pgTAP contracts plus the 22-entity PK/FK/normalization/nullability contracts (relationship normalization, target FK alignment and true primary keys).
3. Verify all historical backfills and target FK mappings.
4. Run `supabase db lint --level error` and review policies, trigger functions, grants and indexes.
5. Run Android unit/UI tests and exercise Admin, Guard and Resident flows using local demo data.
6. Compare the resulting source schema against a read-only hosted-schema snapshot and the exact release APK/source bundle before any production migration is prepared.

**Current status:** the new migration and client compatibility changes are committed to the draft PR branch only. It has not been applied to hosted Supabase; the PR must remain draft and must not be merged or deployed until local validation is complete and explicitly approved.
