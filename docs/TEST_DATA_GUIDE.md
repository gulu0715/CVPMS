# CVPMS Development Test Data Guide

All fixtures are artificial development data, not real residents, visitors, homes, parcels, delivery records or collections. Do not run this seed script on a production database.

## Residential units

Run `supabase/test_seed.sql` against the development Supabase database. It is transactional and idempotent. It creates the requested layout:

- **3 blocks:** TEST-BLOCK-A, TEST-BLOCK-B, TEST-BLOCK-C
- **4 floors per block:** Floor 1 to Floor 4
- **2 units per floor:** F1-U1 / F1-U2, ... F4-U1 / F4-U2
- **24 test residential units total**

Existing earlier test units TEST-BLOCK / T-01 to T-03 are renamed into the first three slots while preserving their foreign-key relationships.

## Feature sample inventory

| Feature / data | Seeded examples |
|---|---:|
| Residential units | 24 (3 × 4 × 2) |
| Visitor pre-approvals | 3 (2 approved, 1 pending) |
| One-time QR passes | 2 |
| Visitor records | 3 (2 checked in, 1 checked out) |
| Parcels | 5 (2 awaiting collection, 3 completed) |
| Active OTP credentials | 2 |
| In-app parcel notifications | 5 |
| Parcel collection history | 3 |

Every fixture includes the `CVPMS_TEST_SEED_V1` marker in a notes, description, notification or audit field. The unit names begin with `TEST-BLOCK-`.

## Development registration key

- Shared development registration key: `CVPMS-DEMO-2026`

This is deliberately a single shared key for the student-project demo. The server stores only a bcrypt hash in the private `app_private.registration_access_keys` table. It is not a per-property ownership proof and must be replaced with an individually issued, revocable property-linked key before a real deployment.

A valid key + active selected unit creates an active Resident profile and links the selected unit without manual Admin approval. Supabase email confirmation still applies if it is enabled in the project's Auth settings.

## QR and parcel OTP test values

Use the existing development Admin account to test the current Admin-authorised QR / parcel verification RPC paths.

- QR pass 1: `CVPMS-DEMO-QR-ONE-TIME-2026-TEST-ONLY`
- QR pass 2: `CVPMS-DEMO-QR-SECOND-2026-TEST-ONLY`
- Parcel TEST-OTP-001: `246810`
- Parcel TEST-OTP-002: `135790`
- Completed parcels: TEST-COL-001, TEST-COL-002, TEST-COL-003

The database stores QR token hashes using SHA-256 and parcel OTP hashes using bcrypt. Each credential is one-time and expires. The seed script does not reset a consumed credential on rerun; request a fresh development fixture to repeat a consumed-token workflow.

## Suggested checks

1. Open Resident & Unit Management. Confirm the three TEST-BLOCK blocks, four floors in each block, and two units on every floor.
2. Open Visitor Pre-Approval Management. Confirm two approved examples and one pending example.
3. Open QR Validation. Validate QR pass 1. It should create a visitor check-in; reusing the same token must fail. Pass 2 is available for a second test.
4. Open Visitor Record Management. Confirm three seeded walk-in records and the new QR check-in after step 3.
5. Open Parcel Receiving Management. Confirm TEST-OTP-001 and TEST-OTP-002 are awaiting collection with in-app notifications.
6. Open the collection verification flow and test OTP 246810 for TEST-OTP-001 or 135790 for TEST-OTP-002. A successful verification must consume the OTP and mark that parcel collected.
7. Open Parcel Collection Management. Confirm TEST-COL-001 through TEST-COL-003 are completed history records; a successfully verified OTP parcel should be added after step 6.

## Account and role limitations

The development database currently contains one active Admin profile. The seed script intentionally does not fabricate Guard or Resident Auth users, because profiles require a real Auth user foreign key and the Guard / Resident permission model should be tested with actual accounts. The 24 units and sample business records can be inspected by the Admin account under existing RLS policies. Test Resident and Guard accounts should be created through the app's registration / Admin approval flows when needed.

There are not yet two or three real household-member relationships; those require actual Resident identities so the shared-unit invitation workflows can be tested correctly.

## Cleanup

No automatic cleanup is performed. This avoids accidentally deleting unrelated records or dependent rows. Fixtures are marked with `CVPMS_TEST_SEED_V1` and units have a `TEST-BLOCK-` prefix. Review dependencies before removing any of them.
