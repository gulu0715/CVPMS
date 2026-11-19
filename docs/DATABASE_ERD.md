# CVPMS Database ERD — Normalized Model

This diagram describes the target schema after migration
`20261119100000_cvpms_3nf_parcel_schema_and_privacy_rls`.

## Entity relationship diagram

```mermaid
erDiagram
    AUTH_USERS ||--|| PROFILES : "identity"
    PROFILES ||--o{ UNIT_MEMBERSHIPS : "belongs to"
    RESIDENTIAL_UNITS ||--o{ UNIT_MEMBERSHIPS : "has members"

    RESIDENTIAL_UNITS ||--o{ VISITOR_PRE_APPROVALS : "receives approvals"
    PROFILES ||--o{ VISITOR_PRE_APPROVALS : "creates"
    VISITOR_PRE_APPROVALS ||--o| VISITOR_PASSES : "issues one pass"
    VISITOR_PRE_APPROVALS o|--o{ VISITOR_RECORDS : "may produce gate events"
    RESIDENTIAL_UNITS o|--o{ VISITOR_RECORDS : "gate destination"
    PROFILES ||--o{ VISITOR_RECORDS : "checks in/out"

    RESIDENTIAL_UNITS ||--o{ PARCELS : "stores"
    PROFILES o|--o{ PARCELS : "current recipient / Owner"
    PROFILES ||--o{ PARCELS : "staff receiver"

    PARCELS ||--o{ PARCEL_SHARES : "share history"
    PROFILES ||--o{ PARCEL_SHARES : "historical Owner snapshot"
    PROFILES ||--o{ PARCEL_SHARES : "Delegate"

    PARCELS ||--o{ PARCEL_COLLECTION_CREDENTIALS : "OTP credentials"
    PROFILES ||--o{ PARCEL_COLLECTION_CREDENTIALS : "authorized Resident"

    PARCELS ||--o{ PARCEL_NOTIFICATIONS : "inbox events"
    PROFILES ||--o{ PARCEL_NOTIFICATIONS : "named recipient"

    PARCELS ||--o| PARCEL_COLLECTIONS : "one successful collection"
    PROFILES ||--o{ PARCEL_COLLECTIONS : "actual collector"
    PROFILES ||--o{ PARCEL_COLLECTIONS : "verifying staff"

    PROFILES ||--o{ AUDIT_LOGS : "actor"

    AUTH_USERS {
      uuid id PK
      text email
    }
    PROFILES {
      uuid id PK, FK
      text full_name
      text phone
      app_role app_role
      account_status account_status
    }
    RESIDENTIAL_UNITS {
      uuid id PK
      text block_name
      text floor_label
      text unit_number
      boolean is_active
    }
    UNIT_MEMBERSHIPS {
      uuid id PK
      uuid unit_id FK
      uuid user_id FK
      membership_role membership_role "deprecated compatibility; all Residents equal"
      boolean is_active
      timestamptz joined_at
    }
    VISITOR_PRE_APPROVALS {
      uuid id PK
      uuid unit_id FK
      uuid created_by FK
      text visitor_name
      text visitor_phone
      text visitor_vehicle_no
      timestamptz expected_at
      timestamptz expires_at
      preapproval_status status
    }
    VISITOR_PASSES {
      uuid id PK
      uuid preapproval_id FK "unique"
      text token_hash UK
      timestamptz expires_at
      timestamptz used_at
    }
    VISITOR_RECORDS {
      uuid id PK
      uuid preapproval_id FK "nullable"
      uuid unit_id FK "nullable"
      text visitor_name "event snapshot"
      text visitor_phone "event snapshot"
      text visitor_vehicle_no "event snapshot"
      text entry_method
      uuid checked_in_by FK
      timestamptz checked_in_at
      uuid checked_out_by FK
      timestamptz checked_out_at
    }
    PARCELS {
      uuid id PK
      uuid unit_id FK
      uuid received_by FK
      uuid recipient_user_id FK "nullable; canonical current Owner"
      text recipient_name_snapshot "historical display only"
      text courier_name
      text tracking_reference
      text description
      parcel_status status
      timestamptz received_at
      timestamptz notified_at
    }
    PARCEL_SHARES {
      uuid id PK
      uuid parcel_id FK
      uuid owner_user_id_snapshot FK
      uuid shared_with_user_id FK
      timestamptz created_at
      timestamptz revoked_at "NULL=active"
    }
    PARCEL_COLLECTION_CREDENTIALS {
      uuid id PK
      uuid parcel_id FK
      uuid authorized_user_id FK
      text otp_hash
      timestamptz expires_at
      integer failed_attempts
      timestamptz locked_until
      timestamptz used_at
      timestamptz revoked_at
    }
    PARCEL_NOTIFICATIONS {
      uuid id PK
      uuid parcel_id FK
      uuid recipient_user_id FK
      text notification_type
      text title
      text message
      timestamptz read_at
      timestamptz created_at
    }
    PARCEL_COLLECTIONS {
      uuid id PK
      uuid parcel_id FK "unique"
      uuid collected_by FK
      uuid verified_by FK
      timestamptz verified_at
    }
    AUDIT_LOGS {
      bigint id PK
      uuid actor_id FK
      text action
      text entity_type
      text entity_id
      jsonb metadata "non-relational audit context"
      timestamptz created_at
    }
```

## Relationship and key rules

| Entity / relationship | Cardinality and integrity |
|---|---|
| Auth User → Profile | 1:1. Email is owned by Supabase Auth; it is not duplicated in `profiles`. |
| Resident ↔ Unit | M:N through `unit_memberships`; unique `(unit_id,user_id)`. Membership role is compatibility-only, not a privilege hierarchy. |
| Pre-Approval → QR Pass | 1:0..1; `visitor_passes.preapproval_id` is unique and token hash is unique. |
| Pre-Approval → Gate Record | 1:0..N; visitor record identity/contact/vehicle fields are event snapshots. |
| Unit → Parcel | 1:N. `recipient_user_id` is nullable and is the only current parcel Owner relationship. |
| Parcel → Share | 1:N historical grants. Only one active row per `(parcel_id,shared_with_user_id)`; active means `revoked_at IS NULL`. A new share after revocation creates a new history row. |
| Parcel → Collection Credential | 1:N; unique `(parcel_id,authorized_user_id)`, one current credential per authorized Resident. Store only the OTP hash. |
| Parcel → Notification | 1:N, each row is private to its `recipient_user_id`. |
| Parcel → Collection | 1:0..1; `parcel_collections.parcel_id` is unique. This is the only source of collector, verifier and verification time. |

## 3NF decisions

1. **Current Owner vs display name:** `parcels.recipient_user_id` determines current ownership. `recipient_name_snapshot` is a historical display snapshot and is never used for authorization.
2. **Share history vs current access:** `owner_user_id_snapshot` identifies who granted access at that time. The current Owner must still match the parcel row, and an active Delegate must still be an active member of the parcel's Unit.
3. **Credential role is derived:** the credential table does not store a duplicated Owner/Delegate type or creator. The relationship is rechecked at OTP generation and verification.
4. **Collection facts are canonical:** no `collected_by` or `collected_at` remains in `parcels`; use the single `parcel_collections` event.
5. **Event snapshots are intentional:** visitor gate records preserve what was checked at entry even if the pre-approval or a profile later changes. Audit JSON is context, not a relational data source.
6. **Private credentials:** Unit Key hashes and collection OTP hashes live in private/locked tables and are not directly readable by Android clients.

## Notes

- `household_invitations` and `parcel_credentials` are retained as deprecated legacy structures for historical compatibility. The old invitation/Primary hierarchy and unit-wide OTP RPCs are revoked.
- `app_private.registration_access_keys.label` is a display snapshot; `unit_id` is the canonical reference to `residential_units`.
- Local demo data is for isolated test environments only. Never run `supabase/test_seed.sql` against the hosted project.
- A fresh DB replay is tested in GitHub Actions; hosted application and physical-device acceptance are separate verification steps.
