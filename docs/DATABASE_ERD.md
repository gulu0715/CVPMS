# CVPMS Database ERD — current schema

The current schema is immutable migration history plus forward migration 20261122150000. Old migration SQL is traceability, not the active schema definition.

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

## Core tables

| Table | Canonical purpose |
|---|---|
| profiles | Auth-linked profile, role and account status |
| residential_units | Block, floor, unit number and active state |
| unit_memberships | Independent Resident-to-Unit relationship with active state; no rank column |
| visitor_pre_approvals | Resident-created visitor pre-approval |
| visitor_passes | Hashed, expiring and single-use QR token |
| visitor_records | QR/walk-in gate events and check-in/out actors |
| parcels | Parcel, current Owner user ID, staff receiver and historical name snapshot |
| parcel_shares | Explicit per-parcel share history and revocation time |
| parcel_collection_credentials | Hashed personal OTP for one authorized Owner/Delegate |
| parcel_notifications | Per-user private inbox |
| parcel_collections | Single collection event, actual collector and verifier |
| audit_logs | Business audit history |

## Private schema

- app_private.registration_access_keys: salted verifier and protected Admin reveal value for Unit Access Keys.
- app_private.unit_access_key_rate_limits: server-side key-attempt throttling.

## Physically retired

household_invitations, invitation_status, membership_role, unit_memberships.membership_role, old parcel_credentials unit-wide OTP hashes, old invite/Primary/approval APIs, old global-key validator and old six-argument visitor compatibility RPC are absent after the forward migration.

Profiles, Units, active/inactive membership records, Visitor records, pre-approvals, Parcels, Shares, current personal credentials, Notifications, Collections and Audit history are preserved.
