# CVPMS Database and Module Map — current product

## Six official modules

| No. | Module | Main role/work |
|---:|---|---|
| 1 | User Account Management | Independent Auth identity, profile, role/status, sign-in/out and password change |
| 2 | Resident & Unit Management | Units, generated Unit Access Keys, equal membership, read-only Household Members |
| 3 | Visitor Record Management | Walk-in registration, QR check-in, current visit and checkout |
| 4 | Visitor Pre-Approval Management | Resident creates/cancels passes; Guard validates one-time QR |
| 5 | Parcel Receiving Management | Guard receives parcel, assigns actual Owner, manages staff-only unassigned queue |
| 6 | Parcel Collection Management | Owner/Delegate personal OTP, actual collector selection, one-time handover history |

## Three approved Unique Features

1. Independent Household Accounts & Privacy-First Parcel Sharing — independent accounts; same active Unit Access Key can join multiple Residents to the same Unit; all members equal; Parcel data remains private by default.
2. QR-Based Visitor Pass with Expiry & One-Time Validation — server-enforced approval, expiry and single use.
3. OTP-Based Parcel Collection Verification with Delegated Pickup — separate Owner/Delegate personal OTPs; Guard records actual collector and verifier.

## Resident registration and membership

1. Admin creates a Unit; server generates a cryptographically random Unit Access Key.
2. Resident A registers independently with personal details and the active Key.
3. Resident B may independently register with the same active Key.
4. Server resolves exactly one active Unit and creates active membership immediately.
5. Both Residents see the same Unit and read-only Household Members list.
6. No Resident approval queue, invitation, acceptance Token, Primary/Secondary or Resident-managed removal exists.
7. Rotating/revoking a key affects future registrations only. Existing memberships remain active.
8. Admin has a separate Remove Resident from Unit action.

## Parcel privacy

- Every assigned parcel has one current Owner (recipient_user_id).
- Unassigned parcels are staff-only; they do not generate Resident notifications or personal OTPs.
- Owner sees own parcels. A Delegate sees only parcels explicitly shared with them while both remain active same-Unit members.
- A Delegate cannot reshare. Owner may revoke a share; revocation immediately blocks access, revokes unused Delegate OTP, writes audit and notifies only the affected Delegate.
- Collection and audit history remain available.

## Backend boundaries

- Supabase Auth owns account identities.
- Trusted resident-registration Edge Function validates Unit Access Key, creates Auth user and assigns membership.
- RLS enforces read isolation. Sensitive writes use role/ownership-checked RPCs.
- Owner/Delegate plaintext OTP appears only to the authenticated requester and is never sent to Guard or stored in notifications/logs.
- Local fixture scripts are restricted to disposable localhost Supabase.
