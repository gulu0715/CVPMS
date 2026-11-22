# CVPMS Acceptance Tests

Use these current role workflows. Do not add the retired household-invitation flow.

## Admin
1. Sign in and create a Unit using Block, Floor and Unit.
2. Confirm the server generates a Unit Access Key and shows it to Admin.
3. Rotate/revoke the key; existing memberships remain active.
4. Remove a selected Resident from a Unit. Only that membership ends; related shares/unused OTPs are revoked; pending parcels move to the staff-only unassigned queue; the key rotates/revokes; an audit event is written.

## Resident registration and equal membership
1. Resident A registers independently using personal details and an active Unit Access Key.
2. Confirm A becomes active and is linked to the resolved Unit.
3. Resident B independently registers using the same key.
4. Confirm both are equal active members of the same Unit.
5. Both see the same Unit and Household Members list.
6. Neither can assign, remove, promote or manage another member.
7. No invite, acceptance token, Pending Invitation or Primary/Secondary label exists.

## Resident parcel privacy
1. A sees A's parcels under My Parcels.
2. B cannot see A's parcel merely because they share a Unit.
3. A explicitly shares one parcel with B.
4. B sees only that parcel under Shared With Me and can generate a personal Delegate OTP.
5. A revokes the share; B immediately loses access and unused OTP is revoked.
6. Collection and audit history remain.

## Guard workflows
- Visitor: valid QR one-time check-in, repeated/expired/rejected QR denial, walk-in registration and check-out.
- Parcel: register for a selected Owner or leave unassigned; Owner-only notification; Guard cannot see OTP plaintext; Owner/Delegate generates personal OTP; Guard selects actual collector and verifies.
- Verify wrong/expired/used/revoked/locked OTP outcomes and separate \`collected_by\` / \`verified_by\`.

## Non-functional
- English/Chinese labels are consistent; no duplicate navigation entries.
- Loading, empty, error, offline and camera-permission-denied states are usable.
- Test compact/wide layouts, process recreation and session refresh.
- Install the exact CI APK on a physical Android device. CI is not device acceptance.
