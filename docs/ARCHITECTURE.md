# CVPMS Architecture

## Canonical implementation
- Native Android: Kotlin + Jetpack Compose (\`android/\`).
- Backend: Supabase Auth, PostgreSQL, PostgREST, security-checked RPCs and \`resident-registration\` Edge Function.
- Android uses a Supabase publishable key only; service-role credentials remain server-side.
- \`main\` is the only canonical source branch. See root \`AGENTS.md\`.

## Six official modules
1. User Account Management
2. Resident & Unit Management
3. Visitor Record Management
4. Visitor Pre-Approval Management
5. Parcel Receiving Management
6. Parcel Collection Management

## Approved Unique Features
1. Independent Household Accounts & Privacy-First Parcel Sharing.
2. QR-Based Visitor Pass with Expiry & One-Time Validation.
3. OTP-Based Parcel Collection Verification with Delegated Pickup.

## Resident and Unit
- Each Resident has an independent Auth identity and profile.
- Admin creates a Unit; server generates a cryptographically random Unit Access Key.
- Multiple Residents independently register with the same valid key.
- Server resolves one active Unit and creates an active membership during registration.
- Unit Membership stores only Resident, Unit and active/inactive state. No rank or household hierarchy exists.
- Household Members is read-only. Admin has a separate Remove Resident from Unit operation.
- Key rotation/revocation affects future registrations, not existing memberships.

## Visitor, parcel and privacy
- Visitor QR passes are approved, expiring and one-time. Walk-in visitors remain supported.
- Guard registers a parcel for one actual Owner or leaves it staff-only/unassigned.
- An Owner may explicitly share an individual parcel with active same-Unit Residents; Delegates cannot reshare.
- Revocation immediately blocks access, revokes unused Delegate credentials, writes audit and notifies the affected Delegate.
- Owner/Delegate generates their own private OTP. Guard selects the actual collector and is recorded separately as verifier.

## Security
- RLS is enabled on exposed business tables.
- Resident parcel reads are Owner OR active Delegate; notifications are recipient-only.
- Privileged RPCs use fixed empty search_path, explicit authorization and least-privilege grants.
- Unit Key resolution, account creation and membership assignment happen in the trusted server-side path.
- Local test fixtures are restricted to disposable localhost Supabase.
