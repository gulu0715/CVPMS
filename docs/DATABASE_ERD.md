# CVPMS Database ERD — 22-entity target

This document describes the final source schema after the committed forward migrations. Historical migration files remain in the repository for deterministic replay; they do not mean that retired tables are present in the final schema.

The relationship overview below shows the main business relationships. The complete physical entity inventory follows it.

~~~mermaid
erDiagram
  AUTH_USERS ||--|| PROFILES : identity
  PROFILES ||--o{ UNIT_MEMBERSHIPS : member
  RESIDENTIAL_UNITS ||--o{ UNIT_MEMBERSHIPS : contains
  RESIDENTIAL_UNITS ||--o{ VISITOR_PRE_APPROVALS : destination
  PROFILES ||--o{ VISITOR_PRE_APPROVALS : creates
  VISITOR_PRE_APPROVALS ||--o| VISITOR_PASSES : issues
  VISITOR_PRE_APPROVALS o|--o{ VISITOR_RECORDS : gate_event
  RESIDENTIAL_UNITS ||--o{ VISITOR_RECORDS : destination
  RESIDENTIAL_UNITS ||--o{ PARCELS : contains
  PROFILES o|--o{ PARCELS : owner
  PROFILES ||--o{ PARCELS : receiver
  PARCELS ||--o{ PARCEL_SHARES : share_history
  PROFILES ||--o{ PARCEL_SHARES : delegate
  PARCELS ||--o{ PARCEL_COLLECTION_CREDENTIALS : personal_otp
  PARCELS ||--o{ PARCEL_NOTIFICATIONS : inbox
  PROFILES ||--o{ PARCEL_NOTIFICATIONS : recipient
  PARCELS ||--o| PARCEL_COLLECTIONS : collected_once
  PROFILES ||--o{ PARCEL_COLLECTIONS : collector
  PROFILES ||--o{ PARCEL_COLLECTIONS : verifier
  PROFILES ||--o{ AUDIT_LOGS : actor
~~~

## Complete entity inventory

The CVPMS model contains **22 application-owned entities**. Supabase Auth's `auth.users` is an external identity table and is not counted as a CVPMS entity.

| No. | Entity | Physical table | Primary key | Purpose |
|---:|---|---|---|---|
| 1 | Profiles | `public.profiles` | `profiles_id` | User profile, role and account status; linked to Auth |
| 2 | ResidentialUnits | `public.residential_units` | `residential_units_id` | Block, floor, unit number and active state |
| 3 | UnitMemberships | `public.unit_memberships` | `unit_memberships_id` | Resident-to-Unit membership and active state |
| 4 | VisitorPreApprovals | `public.visitor_pre_approvals` | `visitor_pre_approvals_id` | Resident-created visitor pre-approval |
| 5 | VisitorPasses | `public.visitor_passes` | `visitor_passes_id` | Hashed, expiring and single-use QR token |
| 6 | VisitorRecords | `public.visitor_records` | `visitor_records_id` | Visitor gate record |
| 7 | VisitorRecordCheckIns | `public.visitor_record_check_ins` | `visitor_record_check_ins_id` | Check-in actor and timestamp |
| 8 | VisitorRecordCheckOuts | `public.visitor_record_check_outs` | `visitor_record_check_outs_id` | Check-out actor and timestamp |
| 9 | Parcels | `public.parcels` | `parcels_id` | Parcel details and historical recipient-name snapshot |
| 10 | ParcelReceivers | `public.parcel_receivers` | `parcel_receivers_id` | Staff member who received the parcel |
| 11 | ParcelRecipients | `public.parcel_recipients` | `parcel_recipients_id` | Current Resident who owns the parcel |
| 12 | ParcelCollectionCredentials | `public.parcel_collection_credentials` | `parcel_collection_credentials_id` | Hashed personal collection OTP |
| 13 | ParcelCollections | `public.parcel_collections` | `parcel_collections_id` | Successful parcel collection event |
| 14 | ParcelCollectionCollectors | `public.parcel_collection_collectors` | `parcel_collection_collectors_id` | Person who physically collected the parcel |
| 15 | ParcelCollectionVerifiers | `public.parcel_collection_verifiers` | `parcel_collection_verifiers_id` | Staff member who verified collection |
| 16 | ParcelNotifications | `public.parcel_notifications` | `parcel_notifications_id` | Parcel-specific private notification |
| 17 | ParcelShares | `public.parcel_shares` | `parcel_shares_id` | Parcel sharing grant and revocation history |
| 18 | ParcelShareOwners | `public.parcel_share_owners` | `parcel_share_owners_id` | Owner side of a parcel share |
| 19 | ParcelShareRecipients | `public.parcel_share_recipients` | `parcel_share_recipients_id` | Authorized Delegate side of a parcel share |
| 20 | UserNotifications | `public.user_notifications` | `user_notifications_id` | User notification inbox |
| 21 | AuditLogs | `public.audit_logs` | `audit_logs_id` | Business and security audit history, including Unit Access Key rate-limit attempts |
| 22 | RegistrationAccessKeys | `app_private.registration_access_keys` | `registration_access_keys_id` | Hashed Unit Access Keys and protected Admin reveal value |

## Key design notes

- The 21 public entities have RLS enabled. `RegistrationAccessKeys` is kept in the private `app_private` schema and is not directly readable by client roles.
- `AuditLogs` records trusted Unit Access Key attempt events using a keyed, non-reversible IP fingerprint. The attempt counter is derived from recent audit events inside a transaction-serialized fixed window; there is no separate rate-limit entity or table.
- The Edge Function is the only caller of the rate-limit RPC and supplies the fingerprint derived from the trusted proxy IP. During migration, any still-active legacy rate-limit window is copied into AuditLogs before the private table is removed. Each allowed attempt is recorded in AuditLogs; only these transient rate-limit entries are pruned after 24 hours. The raw IP address and plaintext Unit Access Key are never stored.
- `auth.users` remains Supabase-managed and outside the 22 application-owned entities.

## Physically retired

`app_private.unit_access_key_rate_limits`, `household_invitations`, `invitation_status`, `membership_role`, `unit_memberships.membership_role`, the old unit-wide parcel OTP store, old invite/Primary/approval APIs, the old global-key validator and old visitor compatibility RPC overloads are absent after the forward migrations.
