# CVPMS Implementation Handoff — 2026-11-16

This document records the current implementation state for the confirmed household, parcel privacy and role-dashboard changes.

## Development location

- Repository: `gulu0715/CVPMS`
- Branch: `feature/confirmed-household-privacy-dashboard`
- Draft PR: https://github.com/gulu0715/CVPMS/pull/2
- Base branch: `feature/native-compose-premium-ui`

Do not merge this Draft PR or apply the database migration until the release checks below are completed.

## Implemented in source

### Unit Access Key and household membership
- Resident registration UI accepts a Unit Access Key rather than asking the Resident to select a Unit.
- The Edge Function supports key verification, exact Unit resolution, registration and key-based Unit change.
- SQL source adds Unit-bound key storage, disables legacy global keys, and adds atomic Primary/Member assignment.
- Admin Unit creation form asks for a 12+ character Unit Access Key, calls the four-argument RPC, and shows the entered key once after creation.
- The former global-key validator and invitation-token create/accept RPCs are revoked by the migration.
- The household page now presents separate account membership rather than inviting accounts through one-time invitation tokens.
- Admin Residents and Units navigation is grouped through the Resident & Unit Management workspace.

### Parcel privacy and delegated collection
- SQL source adds `parcels.recipient_user_id`, per-parcel `parcel_shares`, and per-user hashed one-time collection credentials.
- SQL source adds Guard recipient lookup, Guard collector lookup, owner-only parcel intake, share, revoke and OTP verification RPCs.
- Old unit-wide parcel intake and OTP RPC execution is revoked by the migration.
- Parcel intake UI lets Guard select a Unit and an individual Resident.
- Resident parcel cards show owner/shared status, split into **My Parcels** and **Shared With Me**, and support per-parcel sharing and revocation.
- Guard's Parcel Collection Management workspace lists parcels awaiting handover and asks which authorized Resident is physically collecting.
- Successful collection records the Resident as `collected_by` and the signed-in Guard as `verified_by`; other outstanding OTPs are invalidated.
- Parcel and collection RLS requires an active Resident membership in the parcel's Unit; moving Unit revokes old household shares and promotes the longest-standing remaining active Resident to Primary when needed.
- Notifications are addressed to the parcel Owner on intake, to the selected delegate on share, and to the delegate when a share is revoked.

### Dashboard and navigation
- Native navigation starts every role at Dashboard.
- Bottom navigation is limited to three pinned destinations plus More.
- Resident Notifications is available from More.
- Dashboard has role-specific quick actions and an Action Required section.
- Guard's Receive Parcel and Resident's Create Visitor Pass shortcuts open their forms directly.
- Resident Unit details remain in Profile/Unit workspace, not on the Dashboard.

## Not yet deployed or verified

- The SQL migration is committed as source only; it has **not** been applied to the active Supabase project.
- The updated `resident-registration` Edge Function is committed as source only; it has **not** been deployed to the active project.
- The 24 deterministic development keys in `supabase/dev_unit_access_keys.sql` have **not** been inserted into the active database.
- No real Resident test accounts have been created for the new model.
- No physical-device acceptance test has been performed.
- The latest Android CI runs were still in progress at the time this handoff was written; no successful build is claimed here.
- No APK is considered ready for unified testing until CI produces an artifact from the final branch head.

## Release / cutover order

1. Review the migration against the active database schema and test it on a staging project.
2. Deploy the updated `resident-registration` Edge Function together with the matching SQL migration.
3. Run the development Unit Key fixture script only in the development database.
4. Register separate Auth accounts with keys such as `A1a`, `A1b`, ... `C4b`.
5. Verify Resident membership and privacy with actual authenticated accounts.
6. Verify Guard parcel intake, owner-only notifications, share/revoke and delegated OTP.
7. Verify Dashboard and role navigation on physical Android devices.
8. Only then update the Draft PR status and prepare the APK for the user's unified test.

## Unified acceptance checklist

### Unit keys and independent accounts
- [ ] A1a resolves only to Block A / Floor 1 / Unit 1.
- [ ] A1b resolves only to Block A / Floor 1 / Unit 2.
- [ ] Case variants of a key resolve consistently.
- [ ] Invalid, revoked and inactive-Unit keys are rejected.
- [ ] First active account is Primary; subsequent accounts are Members.
- [ ] Every person signs in with their own Auth account.
- [ ] Admin cannot create a Unit without a unique Unit Access Key.
- [ ] Changing Unit requires a valid key and server-confirmed Unit preview, revokes old-household parcel shares and delegate OTPs, and promotes a remaining Primary when needed.

### Parcel privacy
- [ ] Guard must select the exact Unit and an active Resident owner.
- [ ] New parcel appears to the Owner only; other household members cannot see it.
- [ ] Owner can share a parcel with one or more active members of the same Unit.
- [ ] Only selected recipients can view a shared parcel.
- [ ] Revoking a share immediately removes access and revokes unused delegate OTP.
- [ ] A new parcel notification goes only to its Owner.
- [ ] Share and revoke notifications go only to the affected delegate.

### OTP and collection audit
- [ ] Owner and each delegate have independent OTP credentials.
- [ ] Wrong OTP increments attempts and locks after five failures for 15 minutes.
- [ ] Expired, used and revoked OTPs are rejected.
- [ ] Guard selects the actual Resident collecting the parcel.
- [ ] `parcel_collections.collected_by` and `verified_by` record different correct identities.
- [ ] Successful collection invalidates all other unused credentials for that parcel.

### Visitors
- [ ] QR expiry and one-time validation remain enforced.
- [ ] Existing visitor data visibility is unchanged by this parcel-privacy migration.

### Dashboard and navigation
- [ ] Admin, Guard and Resident all start at Dashboard.
- [ ] Three pinned navigation destinations plus More are visible.
- [ ] Quick actions open the correct workflow.
- [ ] Action Required reflects actionable pending work.
- [ ] Resident Notifications inbox shows only that Resident's notifications.
- [ ] Resident Unit information is not a prominent Dashboard metric.

## Important test-data warning

The short keys `A1a` through `C4b` are development fixtures only. Production Unit Access Keys must be long, random, unique per Unit, and delivered securely. Never use the development fixture script on production data.
