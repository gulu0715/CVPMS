# Database and Module Mapping

## Fixed CVPMS modules

1. User Account Management
2. Resident & Unit Management
3. Visitor Record Management
4. Visitor Pre-Approval Management
5. Parcel Receiving Management
6. Parcel Collection Management

## Unique Features

1. Household Member Invitation & Shared Unit Access
2. QR-Based Visitor Pass with Expiry & One-Time Validation
3. OTP-Based Parcel Collection Verification

## Tables

| Table | Purpose |
|---|---|
| `profiles` | Auth user profile, role and account status |
| `residential_units` | Block/unit register |
| `unit_memberships` | Primary resident and household member relationships |
| `household_invitations` | Hashed invitation token, expiry and acceptance state |
| `visitor_pre_approvals` | Resident-created visitor approvals |
| `visitor_passes` | Hashed QR token, expiry and one-time use timestamp |
| `visitor_records` | Guard check-in/check-out history |
| `parcels` | Parcel receiving and collection status |
| `parcel_credentials` | OTP hash, expiry, failed attempts, lock and used timestamp; no direct client grants |
| `parcel_notifications` | Per-resident in-app parcel notifications |
| `parcel_collections` | One record per successful collection |
| `audit_logs` | Important actor/action/entity events |

## Role model

- `admin`: manage user access and residential units; read administrative records.
- `guard`: process visitor check-in/out and parcel receiving/collection; read operational records.
- `resident`: access only their unit-related data; create/cancel visitor pre-approvals; manage household invitations as the active Primary Resident.
- New sign-ups default to `resident` + `pending`. Users cannot update their own role or account status.

## Security model

- RLS is enabled on every public table.
- No table privileges are granted to `anon`.
- Authenticated table grants are restricted; protected writes are performed through RPC functions.
- QR token and OTP are never stored in plaintext in their credential tables.
- QR validation locks the pass row and marks it used in the same transaction that creates the visitor record.
- OTP verification locks the credential row; five incorrect attempts trigger a 15-minute lock. A successful collection invalidates the OTP and creates a unique collection record.
- Sensitive RPC functions use a fixed empty `search_path`, explicitly check caller role/ownership, and are executable only by `authenticated`.

## Known remaining integration work

- OTP delivery channel (email/SMS/push) must be selected and configured. Current parcel notification is in-app and OTP is returned once to the Guard app for controlled handover.
- Email verification/SMTP settings have not been configured.
- First Admin bootstrap and actual multi-role integration testing remain pending until a user account exists.
- Storage buckets are not created because no file/photo upload requirement has yet been confirmed.
