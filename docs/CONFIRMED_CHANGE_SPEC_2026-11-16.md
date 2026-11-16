# Confirmed Change Specification — CVPMS

**Status:** User-confirmed baseline (2026-11-16)  
**Implementation branch:** `feature/confirmed-household-privacy-dashboard`  
**Source branch:** `feature/native-compose-premium-ui`

This document records the confirmed product requirements. It is not evidence that every feature is implemented. UI, API, database, RLS, Edge Function and device acceptance must be tracked separately.

## 1. Confirmed product decisions

1. A resident joins a household by registering an independent account with that Unit's Unit Access Key. Household invitation tokens are retired from the user flow.
2. The first valid active member of a Unit is its Primary Member; later valid registrations are Members. Primary status does not grant access to another member's private parcels.
3. Each Unit has one active Unit Access Key. Registration accepts the key only; the server resolves the exact Unit. Admin must supply or generate a key when creating a Unit.
4. Each parcel has one named Resident owner. It is private to that owner by default.
5. The owner can share an individual parcel with selected household members and revoke each share. Unit membership alone does not grant parcel access.
6. Each authorized collector has an independent OTP credential. Revocation must immediately prevent future use of that delegate credential.
7. Parcel arrival notifications go only to the owner. A share grant sends a notification to the selected delegate.
8. `parcel_collections.collected_by` and `parcels.collected_by` represent the actual Resident collecting; `verified_by` represents the Guard/Admin who verified the handover.
9. Preserve visitor QR expiry and one-time validation. Do not change visitor record visibility scope in this project without a separate decision.
10. All roles land on Dashboard after sign-in. Dashboard is a role-specific action hub, not a report page. Bottom navigation has at most three core destinations plus More. Avatar opens Profile.
11. Preserve the six formal module names exactly; only adjust their internal responsibilities.

## 2. Unique Features

1. **Independent Household Accounts & Privacy-First Parcel Sharing**
   - Individual Auth accounts and profiles.
   - Unit Access Key associates separate accounts with one Unit.
   - Private-by-default parcel ownership and selective per-parcel sharing.
2. **QR-Based Visitor Pass with Expiry & One-Time Validation**
   - Keep the existing server-validated, expiring, one-time QR workflow.
3. **OTP-Based Parcel Collection Verification with Delegated Pickup**
   - Owner and each active delegate receive independent credentials.
   - Credential expiry, one-time use, failed-attempt limit and lockout remain enforced.

RBAC, login/logout, account approval and ordinary profile management remain baseline functions, not Unique Features.

## 3. Unit Access Key and registration

### Registration
- Resident enters personal account details plus Unit Access Key; no separate Unit picker.
- Server normalizes the key, validates it, and resolves exactly one active Unit.
- UI displays Block / Floor / Unit for confirmation before final submission.
- Each person receives a distinct Supabase Auth identity and profile.
- The first active membership becomes `primary`; subsequent registrations become `member`.
- Registration and membership creation must be concurrency-safe. The Unit row should be locked while assigning Primary/Member, with a database uniqueness guarantee for at most one active Primary membership per Unit.
- Auth user creation and database membership creation span Auth and Postgres. Edge Function must handle failure/retry safely and must not leave a misleading active resident without a Unit membership.
- Rate-limit invalid key attempts. Never validate only on Android.

### Admin Unit creation
- Required fields: Block, Floor, Unit and Unit Access Key.
- Create Unit and its hashed key in one database transaction.
- Reject duplicate active keys and duplicate Unit identity.
- Store only a password-style hash; never return the stored hash.
- Key rotation/revocation affects future registrations, not existing memberships.
- Development fixture keys can use A1a/A1b ... C4a/C4b for the 24 test Units only. Production keys must be high-entropy, non-guessable secrets.

### Unit changes
- Resident enters a new Unit Access Key; server resolves and previews the target Unit.
- Confirmed change executes atomically.
- Revoke/expire shares and delegate credentials tied to the old household so old members cannot retain access.
- Do not delete a user's own historical records merely because the membership changes.

## 4. Household page

- Replace Invite / Accept Token UI with Household Overview / Residents.
- Show basic member name and membership relationship only, unless a later privacy decision allows more.
- No household-wide parcel visibility.
- Preserve legacy invitation records and RPCs until dependencies and data are reviewed. Remove them from the active user workflow first; do not destructively drop data as part of the first migration.

## 5. Parcel ownership, sharing and collection

### Receiving
- Guard selects Block → Floor → Unit → actual Resident recipient.
- Persist `parcels.recipient_user_id` (or an equivalent non-nullable owner relation for assigned parcels).
- Unassigned parcels remain visible only to authorized staff until assigned; never expose them to every Unit member.
- Arrival notification goes only to the owner.

### Sharing
- Add `parcel_shares` with parcel, owner, selected recipient, active/revoked state and timestamps; enforce that both users are active members of the parcel's Unit and that the sharer is the owner.
- Owner can share and revoke an individual parcel.
- A selected delegate can see only parcels actively shared with them.
- Revoke immediately removes read and collect authorization, including invalidating that delegate's unused credential.
- Share grant creates a notification for the selected delegate.

### Credentials
- Replace the one-credential-per-parcel assumption with one credential per (parcel, authorized user).
- Store only OTP hashes; each credential has expiry, failed attempts, lockout and used timestamp.
- Keep the existing five-failure / 15-minute lockout unless tests reveal a conflict.
- A successful collection marks the parcel collected exactly once and records the real Resident collector separately from the verifying Guard.
- The API must verify the presented collector is the owner or an active delegate at the moment of collection; do not trust a client-supplied user ID without server-side authorization.

### RLS and RPC
- Parcel Resident SELECT: owner OR active share recipient. Staff access remains role-controlled.
- Collection Resident SELECT: owner OR active share recipient for the related parcel.
- Share SELECT: owner or selected delegate; share INSERT/UPDATE: owner only, with same-Unit and active-membership checks.
- Notification SELECT remains recipient-only (and Admin as explicitly authorized).
- Review SECURITY DEFINER functions, explicit EXECUTE grants and fixed search_path. Do not expose privileged helper functions as unrestricted public RPCs.
- Keep visitor record and pre-approval RLS unchanged unless separately approved.

## 6. Six formal modules (names must not change)

1. **User Account Management** — independent accounts, login/logout, profile, account status, role and approval.
2. **Resident & Unit Management** — Units, Unit Access Keys, resident memberships and household overview. Admin Residents and Units are subpages under this module.
3. **Visitor Record Management** — Guard walk-in registration, entry and checkout records.
4. **Visitor Pre-Approval Management** — Resident visitor pre-approval and QR pass lifecycle.
5. **Parcel Receiving Management** — Guard intake, actual recipient assignment, credential creation and owner notification.
6. **Parcel Collection Management** — OTP verification, delegated pickup, handover and audit trail.

## 7. Role dashboards and navigation

### Admin
- Primary actions: account approvals; Resident & Unit Management; operational oversight.
- Action-required items: pending resident/guard approvals, unit/key management issues, operational exceptions.
- Business records are primarily oversight/read-only except authorized admin actions.

### Guard
- Primary actions: Scan Visitor QR; Register Walk-in Visitor; Receive Parcel; Verify Collection OTP.
- These should open the relevant operation, not merely a history list.
- Action-required: visitors needing checkout/attention and parcels awaiting handover.

### Resident
- Primary actions: Create Visitor Pass; My Parcels; Shared With Me; Household Members.
- Action-required: own new parcels, parcels shared with the resident, personal notifications.
- Unit details belong in Profile, not as a large Dashboard metric.

### Common
- Always start at Dashboard; never force the user into Household because an invitation exists.
- Up to three role-specific bottom destinations plus More.
- Avatar is a working Profile shortcut.
- Add a Resident notification inbox.
- Dashboard must emphasize direct actions and actionable pending work, avoid generic history and oversized statistics, and clearly show loading/error/empty states.
- Do not claim a shortcut directly opens a camera/form unless it actually does.

## 8. Implementation order

1. Unit Access Key schema, resolver, registration and Admin Unit creation.
2. Atomic membership assignment, Household overview and safe legacy invitation retirement.
3. Parcel owner, recipient picker, owner-only notifications and RLS.
4. Per-parcel sharing, revocation and delegate-specific OTP.
5. Collection audit correctness and collection workflow.
6. Six-module UI, Resident notification inbox, Dashboard and role navigation.
7. End-to-end role tests, RLS negative tests, Android build, then physical-device acceptance.

## 9. Required acceptance tests

- Four independent Auth identities: A/B/C use A1a; D uses A1b. A is Primary, B/C are Members, D is Primary of A1b.
- Key mismatch, unknown, revoked, duplicate and rotated keys are rejected/handled correctly.
- Two concurrent first registrations cannot create two Primary memberships.
- Unit creation and key creation either both succeed or both roll back.
- A, B and C each see only their own private parcels.
- A shares one parcel with B: B sees and can collect it; C cannot.
- Revoking B's share removes visibility and invalidates B's unused delegate credential.
- Owner and each delegate use independent one-time OTPs; wrong, expired, used and locked credentials fail.
- Collection records identify the actual Resident and verifying Guard separately.
- Owner-only arrival notification; share-grant notification only to selected delegate.
- QR expiry, one-time use, preapproval status and visitor check-in/out regression tests pass.
- Dashboard starts for all roles; each visible shortcut and Profile action works; no role sees unauthorized actions.

## 10. Delivery and safety

- Work on the feature branch and open/update a Draft PR; do not merge without explicit instruction.
- Do not deploy schema changes to the live Supabase project until the migration is reviewed and safely tested against a disposable/staging database.
- Never put service-role credentials in Android or Git.
- CI build success is not physical-device acceptance. Report actual test coverage and failures honestly.
