# CVPMS Confirmed Product Specification — 2026-11-16

**Status:** User-confirmed product baseline.  
**Canonical implementation branch:** `main`  
**Draft integration PR:** https://github.com/gulu0715/CVPMS/pull/3

This is the controlling product specification. It records what the product must do; it does not claim every item has passed CI, database validation, or physical-device acceptance.

## 1. Product principles

- CVPMS is a Native Android application built with Kotlin and Jetpack Compose.
- CVPMS App is the only normal user-facing interface. Supabase is the backend service, not a second user interface.
- Supabase Auth, PostgreSQL, PostgREST, RPC, Edge Functions and RLS remain the backend architecture. Android session credentials are protected using Android Keystore.
- The six official module names and the three Unique Features below remain fixed.
- All roles enter their role-specific Dashboard after sign-in.
- The delivery target is one integrated, complete CVPMS release candidate. Internal technical dependency order is allowed; intermediate modules are not presented to the user as separate releases.
- Never claim a feature is complete because a plan, screen, migration file, CI run or APK exists. Report source implementation, automated test, hosted deployment and real-device acceptance separately.

## 2. Six official modules (names must remain unchanged)

1. User Account Management
2. Resident & Unit Management
3. Visitor Record Management
4. Visitor Pre-Approval Management
5. Parcel Receiving Management
6. Parcel Collection Management

## 3. Unique Features

1. **Independent Household Accounts & Privacy-First Parcel Sharing**
   - Every Resident has an independent account.
   - Unit membership does not grant access to another Resident's private parcels.
   - A Resident can explicitly share an individual parcel with a selected active Resident in the same Unit.

2. **QR-Based Visitor Pass with Expiry & One-Time Validation**
   - Visitor passes are server-validated, expire, and can be used once only.
   - Existing visitor/pre-approval visibility rules must remain unchanged by parcel privacy changes.

3. **OTP-Based Parcel Collection Verification with Delegated Pickup**
   - Parcel Owner and each active Delegate have independent OTP credentials.
   - Only the authenticated Owner or Delegate can generate and see their own plaintext OTP in CVPMS.
   - Guard verifies the actual collector and records the Guard separately.

## 4. Resident account and registration

### Equal Unit membership
- Every Resident is an equal Unit member.
- There is no Primary Member, Secondary Member, Household Owner or member hierarchy.
- No Resident receives management privileges based on join order.
- The current database contains no membership_role column or Primary/Member enum. A Unit membership is only an active/inactive relationship between one independent Resident account and one Unit.

### Registration form
Required fields:
- Full Name
- Email Address
- Phone Number
- Password
- Confirm Password

Confirm Password must match Password. It is a client-side confirmation only and must never be stored.

### Registration flow
1. Resident enters personal details in the CVPMS App.
2. Resident enters the Unit Access Key provided by Admin.
3. Server validates the key and resolves exactly one active Unit.
4. App shows Block, Floor and Unit for the Resident to confirm.
5. Server creates the independent Supabase Auth account and Resident Profile.
6. Server creates an Active Unit Membership.
7. App starts the session and opens Resident Dashboard immediately.

**Valid personal details + valid Unit Access Key = direct registration.**

No Resident Admin approval, pending-registration queue, invitation token, email confirmation step, Magic Link or email OTP is part of this flow.

### App-only Auth behavior
- Supabase Auth confirmation emails must not be sent as part of registration.
- The server may use the privileged Auth Admin API from a trusted Edge Function with email confirmation explicitly set there; the service-role key must never be placed in the Android app.
- Email is an account/login identifier, not proof that the user owns that mailbox.
- Login, logout, profile editing, password change, Unit change and business notifications are handled in the CVPMS App.
- No Supabase Dashboard or hosted Auth screen is exposed to normal users.
- Forgot-password recovery without email/SMS remains a separate security design item and must not be replaced with an unsafe unauthenticated password reset.

## 5. Unit Access Key

### Creation
- Admin creates a Unit using Block, Floor and Unit.
- The server generates the Unit Access Key automatically in the same transaction as Unit creation.
- Default key length is 32 characters; 16 characters may be supported as an explicit alternative.
- Current implementation uses 32 lowercase hexadecimal characters produced from 16 cryptographically secure random bytes (128 bits of randomness).
- Same Unit key may be used by multiple Residents of that Unit.
- A different Unit has a different key.

### Storage and lifecycle — current owner decision (2026-11-23)
- A salted password-style hash is stored for Unit Access Key validation.
- The owner has explicitly selected **Admin re-display with plaintext retained in the private database table**. The plaintext is stored in `app_private.registration_access_keys.key_value`; this is an intentional usability/security trade-off.
- Only the Admin-gated `admin_get_unit_access_key` RPC may return the saved plaintext to an authorised Admin. Resident and Guard clients must never receive it from read/list APIs.
- The private key table remains RLS-enabled without direct `anon` or `authenticated` table grants; clients use role-checked RPCs only.
- Admin can view the current Key again and see whether a Unit has an active Key.
- Rotate creates a new key and immediately invalidates the old key.
- Revoke disables future registrations with that key.
- Rotate/Revoke must not deactivate existing Unit Memberships.
- Admin's separate **Remove Resident from Unit** action ends only the selected membership, revokes related active shares and unused OTPs, moves the Resident's pending parcels into the staff-only unassigned queue, and rotates the Unit key (or revokes it if the Unit is inactive). The Resident account and completed parcel history are preserved.
- Rate-limit incorrect key attempts. Key resolution must be server-side and must not expose a brute-forceable public SECURITY DEFINER RPC.
- Deterministic keys such as A1a/A1b are development-only fixtures and must never be production keys.

## 6. Unit changes
- Resident enters a new Unit Access Key and confirms the server-resolved Block/Floor/Unit.
- Old memberships become inactive and the new membership becomes active.
- Preserve the Resident's own parcel and collection history after a move.
- Revoke old household sharing relationships and unused Owner/Delegate OTPs issued under the previous household context.
- Old parcel ownership remains attached to the same Resident. The Owner must be able to access their own parcel history; a Delegate must still have an active same-Unit membership and active share.
- Uncollected old parcels must remain available to staff for safe handover/reassignment where required; moving must not silently delete or lose them.

## 7. Parcel privacy and ownership

### Owner
- Each assigned parcel has `parcels.recipient_user_id`.
- A Resident sees their own parcels in **My Parcels**.
- Unassigned parcels are staff-only; they are never visible to all Unit members.

### Guard Parcel Receiving
- Guard selects Block → Floor → Unit → actual active Resident recipient.
- The UI uses readable labels, never asks Guard to enter a UUID.
- The parcel is assigned to exactly one Owner.
- Arrival notification is sent only to that Owner.
- Guard never receives the Owner's OTP plaintext.

### Sharing
- Owner can share one parcel with one or more active Resident members in the same Unit.
- A Delegate can view and collect only the parcel actively shared with them.
- A Delegate cannot re-share a parcel.
- Owner can inspect the share list and revoke a selected share.
- Revocation immediately blocks visibility/collection, invalidates that Delegate's unused OTP, records an Audit Log and notifies only the affected Delegate.
- Previously completed collection history remains.

### Notifications
- Parcel arrival: Owner only.
- Share granted: selected Delegate only.
- Share revoked: affected Delegate only.
- Notifications are CVPMS in-app records in a per-user Notification Inbox. Do not include OTP plaintext in a notification.

## 8. OTP and collection

- Each Owner and Delegate generates their own OTP from their own signed-in CVPMS session.
- The plaintext is shown only to the person who requested it and only once in that App session.
- Only an OTP hash is stored in the database.
- OTP has an expiry time, used/revoked state and failed-attempt counter.
- Five incorrect attempts trigger a 15-minute lockout.
- OTP can be generated only while a parcel is awaiting collection (`received` or `notified`); returned/completed parcels cannot generate a new OTP.
- Expired, used, revoked or locked OTPs must be rejected.
- Guard chooses the actual Resident collecting and submits OTP for server validation.
- Server verifies parcel, credential, account state, Owner/Share relationship, and Delegate Unit membership at the time of collection.
- Owner retains access to their own uncollected parcel even after Unit transfer; a Delegate must still be active in the same Unit.
- `collected_by` identifies the actual Resident collecting.
- `verified_by` identifies the signed-in Guard/Admin who verified the handover.
- A parcel can be collected only once; successful collection invalidates every other unused OTP for that parcel.
- Preserve the one-record-per-parcel collection invariant and write Audit Log.

## 9. App-only user experience

- No Supabase automatic Auth confirmation email, Magic Link or email OTP.
- No external email/SMS/push delivery in the initial version.
- Business notifications are generated by CVPMS and appear in the user's in-app Notification Inbox.
- Users interact only with the CVPMS App for daily operations.
- Admin manages Units, generated keys, roles and resident records from the Admin workspace.
- The login screen explains in-person, management-assisted account recovery. No email/SMS reset is sent. The management identity-verification and password-reset SOP still requires operational approval.

## 10. Dashboard and navigation

### Admin Dashboard
- Resident Management (including Remove Resident from Unit), Unit Management and Unit Access Key management.
- Operational overview and actual management exceptions.
- No pending Resident registration approval queue.

### Guard Dashboard
- Scan Visitor QR — opens camera scanner immediately.
- Register Walk-in Visitor — opens the registration form.
- Receive Parcel — opens the receiving form.
- Verify Collection — opens awaiting parcel selection and then the OTP verification workflow.
- Visitor checkout and actionable gate/parcel work remain available.

### Resident Dashboard
- Create Visitor Pass.
- My Parcels.
- Shared With Me.
- Household Members.
- Personal Notifications.

### Common
- Dashboard first after sign-in.
- Up to three pinned bottom-navigation destinations plus More.
- Avatar opens a working Profile page.
- Profile includes personal/account information, current Unit, Change Unit, Change Password and Logout.
- Loading, Empty, Error, Offline, camera permission and small-screen states must be handled.
- Quick actions must open real workflows, not simply a generic history list.

## 11. Security and database rules

- RLS enabled on every exposed public table.
- Resident parcel SELECT: Owner OR current active Delegate share. Owner retains own history after Unit change.
- Delegate parcel SELECT requires active same-Unit membership and active share.
- Staff access is restricted to Admin/Guard roles for the work they perform.
- Notifications are recipient-only.
- Credential tables are not directly readable/writable by Android clients; access through vetted RPC only.
- SECURITY DEFINER functions use fixed empty `search_path`, explicit role/ownership checks and least-privilege EXECUTE grants.
- Retire invitation, Resident approval, Primary-member, global registration-key and unit-wide parcel OTP entry points. Preserve profile, Unit, membership, visitor, parcel, notification, collection and audit history. Expired legacy credential hashes may be removed through a reviewed forward migration.
- Auth + Postgres membership creation must compensate/roll back safely when the second system operation fails.
- Never put service-role secrets in Android or public GitHub artifacts.

## 12. Delivery standard

One integrated release candidate must contain all six modules and three Unique Features with matching UI, API, schema, RLS, Edge Functions, automated tests and CI.

Required verification:
- Kotlin compile and JVM unit tests.
- Integration and negative authorization tests.
- Migration validation against a staging database matching the actual schema.
- Edge Function test for registration, key resolve/rate limit, Unit change, session creation and compensation.
- End-to-end tests for Admin, Guard and Resident.
- GitHub Actions build, APK and SHA-256 checksum.
- Real-account and physical Android device acceptance before calling it release-ready.

CI passing is not physical-device acceptance. Draft PR is not production deployment. Source migration is not applied schema. Do not merge PRs or deploy production changes without separate explicit authorization.
