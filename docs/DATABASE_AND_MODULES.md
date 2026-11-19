# CVPMS Database and Module Mapping — Unified Model

## Fixed official modules

1. User Account Management
2. Resident & Unit Management
3. Visitor Record Management
4. Visitor Pre-Approval Management
5. Parcel Receiving Management
6. Parcel Collection Management

## Unique Features

1. Independent Household Accounts & Privacy-First Parcel Sharing
2. QR-Based Visitor Pass with Expiry & One-Time Validation
3. OTP-Based Parcel Collection Verification with Delegated Pickup

## Role model

- admin: manage accounts/roles, residential Units and Unit Access Keys; oversee operational data.
- guard: process visitor check-in/out, parcel intake, and OTP handover verification.
- resident: independent account; belongs to one or more active Unit memberships; owns private parcels and may receive explicit parcel shares.
- Residents have equal Unit membership. No Primary/Member privilege hierarchy is used. Legacy membership_role remains only for compatibility and is normalized to member.

## Main data objects

| Table / object | Purpose |
|---|---|
| profiles | Auth-linked name, phone, app role and account status |
| residential_units | Block / Floor / Unit master data |
| unit_memberships | Resident-to-Unit relationship and active/inactive state |
| app_private.registration_access_keys | Unit-bound access-key hash, label and active state |
| household_invitations | Legacy invitation history; no longer an active Resident workflow |
| visitor_pre_approvals | Resident visitor pre-approval |
| visitor_passes | Hashed, expiring, one-time QR pass |
| visitor_records | Walk-in and approved visitor check-in/check-out |
| parcels | Received parcel, canonical Owner via recipient_user_id, lifecycle state and recipient_name_snapshot |
| parcel_shares | Per-parcel Owner-to-Delegate grant history; owner_user_id_snapshot + revoked_at |
| parcel_collection_credentials | Hashed OTP per (parcel, authorized Resident); role is derived from current relationships |
| parcel_notifications | Per-recipient in-app parcel notifications |
| parcel_collections | Canonical successful collection event: collected_by, verified_by and verified_at |
| audit_logs | Actor, action, entity and metadata |

## Registration and Unit keys

- Resident registration fields: Full Name, Email, Phone, Password, Confirm Password and Unit Access Key.
- Confirm Password is only a client-side comparison and is never stored.
- Server validates the Unit Access Key and resolves Block/Floor/Unit.
- Valid personal details plus a valid key create an Active account and Active Unit Membership directly.
- No Resident Admin approval or Supabase Auth confirmation email is used.
- Admin creates a Unit without manually choosing its key; server generates the key in the same transaction.
- Default Unit key: 32 lowercase hexadecimal characters (16 secure random bytes). A 16-character alternative can be supported by the same design if explicitly chosen.
- Store only salted hash; show plaintext once at creation/rotation.
- Rate-limit failed attempts. Resolver must not be callable directly by anonymous/authenticated users.

## Parcel privacy

### Parcel Owner
- Each assigned parcel records recipient_user_id.
- Resident SELECT is Owner OR active Delegate share, with active account checks.
- Owner remains able to read their own parcel/collection history after changing Unit; Owner access does not depend on current Unit membership.
- A historical Owner may still obtain their own collection OTP for an uncollected parcel after a Unit move.
- A Delegate requires an active same-Unit membership and an active share whose Owner snapshot matches the parcel's current recipient_user_id.

### Unassigned parcel
- NULL recipient_user_id means unassigned.
- Only Admin/Guard/staff workflows may see unassigned parcel details.
- Do not broadcast to all Unit members.

### Parcel sharing
- Owner shares one parcel with one or more active Residents in the same Unit.
- Delegate can view and collect but cannot re-share.
- Revoke removes access immediately, invalidates unused Delegate OTP, records audit and notifies the Delegate.
- revoked_at is the only share lifecycle state: NULL = active; non-NULL = revoked.
- Re-sharing after revocation creates a new history row; the prior grant remains preserved.
- Preserve completed collection history.

## OTP collection
- Owner and each Delegate generate their own OTP inside CVPMS after sign-in.
- Only requester sees plaintext in their own App session.
- Store only OTP hash; current source implementation uses a 15-minute OTP expiry.
- Five incorrect attempts lock for 15 minutes.
- Unit Access Key attempts are rate-limited to 60 attempts per IP fingerprint in a 15-minute window; the counter table prunes stale rows.
- Expired, used, revoked or locked OTP must fail.
- Successful collection is exactly once and invalidates all other unused credentials.
- parcel_collections is the only source for collected_by (actual Resident), verified_by (authenticated Guard/Admin) and verified_at.

## 3NF and historical snapshot rules

The parcel schema uses a single canonical source for each live relationship or event fact. A value is retained in a second table only when it is explicitly a historical snapshot, not a second editable copy.

### Canonical relationships and event facts
- `profiles.id` is the Resident identity; email remains in Supabase Auth and is not duplicated into `profiles`.
- `residential_units` is the Unit master. `unit_memberships` is the Resident-to-Unit many-to-many relationship.
- `parcels.recipient_user_id` is the only current parcel Owner relationship. NULL means unassigned and staff-only.
- `parcel_collections` is the only source for `collected_by`, `verified_by` and `verified_at`. `parcels.status` remains the lifecycle flag; it is updated atomically with the collection event.
- `parcel_collection_credentials` stores one hashed credential per parcel and authorized Resident. Owner/Delegate status is derived and revalidated from current parcel ownership, active share and Unit membership; no duplicated `credential_type` or `created_by` fields remain.
- `parcel_shares.revoked_at` is the only lifecycle state. A partial unique index permits only one active grant for each parcel/delegate pair.

### Explicit historical snapshots
- `parcels.recipient_name_snapshot` records the display name at assignment time. It is never an authorization key and is not a live copy of `profiles.full_name`.
- `parcel_shares.owner_user_id_snapshot` records the Owner who created that grant. It is required history because a pending parcel can be returned to the staff queue and later assigned to another Resident. Current access still requires this snapshot to match `parcels.recipient_user_id`.
- `visitor_records.visitor_name`, `visitor_phone` and `visitor_vehicle_no` are check-in event snapshots. A pre-approval may be edited or deleted later; the gate record must preserve what staff actually checked at entry.
- `app_private.registration_access_keys.label` is a display snapshot of the Unit address at key creation/rotation. `unit_id` and `residential_units` remain canonical for current Unit identity.
- `audit_logs.metadata` is flexible event context only; it is not used as a relational key or substitute for normalized columns.

### Naming and constraints
- Tables and columns use lowercase `snake_case`; primary keys are `id`; foreign keys use `<entity>_id`; timestamps use `_at`; booleans use `is_*`.
- Unique constraints express real business keys, including one membership per (Unit, Resident), one QR pass per pre-approval, one collection event per parcel, and one active share per (parcel, Delegate).
- Foreign keys are indexed for joins and RLS filters. Do not remove low-use indexes based only on a small demonstration dataset.
- `membership_role` remains only for compatibility with older app/database code; all active Resident memberships are equal and use `member`.

### Migration safety
- The schema migration first compares legacy `parcels.collected_by/collected_at` with `parcel_collections.collected_by/verified_at`. It aborts if any collected parcel has no matching event or any values differ.
- Only after this preflight succeeds are the duplicate parcel collection columns removed. Existing recipient display names and share history are preserved as snapshots.
- Local demo fixtures seed the new schema only. They are not production data and must never be run against the hosted project.

## App-only UX
- Supabase is backend only.
- No Auth confirmation email, Magic Link, email OTP or SMS in the initial version.
- In-app Notification Inbox is the initial notification channel.
- Forgot-password recovery without email/SMS is not yet finalized.

## Security requirements
- RLS enabled for every exposed public table.
- Only recipient can read their own notifications, including Admin/Guard users; authenticated clients can update only `read_at` on their own rows.
- Credential tables are not directly queryable by Android.
- Security-definer RPCs use search_path = '', explicit caller and relationship checks, and least-privilege grants.
- Service-role secret stays in Edge Function runtime only.
- Unit Key resolver and membership assignment are server-side operations.
- Old approval/Primary/invitation and unit-wide OTP pathways are retired from authenticated user access.
- Existing historical records remain unless a separate reviewed data-cleanup authorization is given.

## Verification boundaries

- SQL files in GitHub are source until applied and verified on a staging or hosted database.
- Android CI is not physical-device acceptance.
- Do not claim migration, Edge Function deployment, production seeding or data cleanup unless separately performed and verified.
