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
| parcels | Received parcel, actual Owner via recipient_user_id, collection state |
| parcel_shares | Per-parcel explicit Owner-to-Delegate access |
| parcel_collection_credentials | Independent hashed OTP per (parcel, authorized Resident) |
| parcel_notifications | Per-recipient in-app parcel notifications |
| parcel_collections | Successful collection; actual Resident and verifying staff are separate |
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
- Owner remains able to read their own parcel/collection history after changing Unit.
- A historical Owner may still obtain their own collection OTP for an uncollected parcel after a Unit move.
- A Delegate requires active same-Unit membership and an active share.

### Unassigned parcel
- NULL recipient_user_id means unassigned.
- Only Admin/Guard/staff workflows may see unassigned parcel details.
- Do not broadcast to all Unit members.

### Parcel sharing
- Owner shares one parcel with one or more active Residents in the same Unit.
- Delegate can view and collect but cannot re-share.
- Revoke removes access immediately, invalidates unused Delegate OTP, records audit and notifies the Delegate.
- Preserve completed collection history.

## OTP collection
- Owner and each Delegate generate their own OTP inside CVPMS after sign-in.
- Only requester sees plaintext in their own App session.
- Store only OTP hash; current source implementation uses a 15-minute OTP expiry.
- Five incorrect attempts lock for 15 minutes.
- Unit Access Key attempts are rate-limited to 60 attempts per IP fingerprint in a 15-minute window; the counter table prunes stale rows.
- Expired, used, revoked or locked OTP must fail.
- Successful collection is exactly once and invalidates all other unused credentials.
- collected_by = actual Resident collecting.
- verified_by = authenticated Guard/Admin verifying.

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
