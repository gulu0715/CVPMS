# CVPMS Development Test Data Guide

All fixtures are artificial development data, not real residents, visitors, homes, parcels, delivery records or collections. Never run fixture scripts on a production database.

## Residential units

Run `supabase/test_seed.sql` against the development Supabase database. It is transactional and idempotent. It creates the requested layout:

- **3 blocks:** TEST-BLOCK-A, TEST-BLOCK-B, TEST-BLOCK-C
- **4 floors per block:** Floor 1 to Floor 4
- **2 units per floor:** F1-U1 / F1-U2, ... F4-U1 / F4-U2
- **24 test residential units total**

Existing earlier test units TEST-BLOCK / T-01 to T-03 are renamed into the first three slots while preserving their foreign-key relationships.

## Unit Access Key fixtures

After applying the household/parcel privacy migration in a development database, run:

```sql
\i supabase/dev_unit_access_keys.sql
```

This creates 24 Unit-bound development keys:

- Block A: `A1a`, `A1b`, ... `A4a`, `A4b`
- Block B: `B1a`, `B1b`, ... `B4a`, `B4b`
- Block C: `C1a`, `C1b`, ... `C4a`, `C4b`

Each key resolves to one exact Unit. These short keys are **development fixtures only**. Production Unit Access Keys must be long, random, unique per Unit and securely delivered. The Admin Unit creation flow enforces a minimum length of 12 characters.

The old global `CVPMS-DEMO-2026` key is obsolete and is disabled by the new migration. Resident registration no longer presents a Unit dropdown; enter a key and confirm the Unit returned by the server.

## Feature sample inventory

| Feature / data | Seeded examples |
|---|---:|
| Residential units | 24 (3 × 4 × 2) |
| Visitor pre-approvals | 3 (2 approved, 1 pending) |
| One-time QR passes | 2 |
| Visitor records | 3 (2 checked in, 1 checked out) |
| Legacy parcel records | 5 (2 awaiting collection, 3 completed) |
| Legacy parcel credentials | 2 |
| In-app parcel notifications | 5 |
| Parcel collection history | 3 |

Every fixture includes the `CVPMS_TEST_SEED_V1` marker in a notes, description, notification or audit field. The unit names begin with `TEST-BLOCK-`.

The seeded parcel and OTP records predate the Owner-based privacy model. Once the new migration is applied, parcels with no `recipient_user_id` remain visible to staff only and are not suitable for testing Resident parcel access or delegated collection. The old `parcel_credentials` values are legacy fixtures; the new workflow uses `parcel_collection_credentials` and the new RPCs.

## Create real test accounts

The seed script intentionally does not fabricate Resident or Guard Auth users. Use the app and the actual Supabase Auth flow:

1. Apply the new migration in the development database.
2. Run the Unit Access Key fixture script.
3. Register Resident A with `A1a`.
4. Register Resident B with `A1a`.
5. Register Resident C with `A1a`.
6. Register Resident D with `A1b`.
7. Verify A, B and C each have independent Auth accounts and are linked to the same Unit. D must be linked to a different Unit.
8. Create a Guard Auth account and approve it as Guard using the Admin account.

The first successfully linked active Resident in a Unit becomes Primary. Later Residents using that Unit's key become Members. Primary status does not grant access to another person's private parcels.

## Parcel privacy and delegated collection checks

Use the Guard account to receive a new parcel and select Resident A as the individual Owner.

1. Confirm only A sees the parcel in **My Parcels** and receives the new-parcel notification.
2. Confirm B, C and D cannot see the parcel.
3. A shares the parcel with B and receives a one-time delegated OTP for B.
4. Confirm B sees the parcel under **Shared With Me**; C and D still cannot see it.
5. A revokes B's share. Confirm B immediately loses parcel visibility and B's unused delegated OTP is revoked.
6. A can share the parcel again with B or C; each authorized Resident receives their own independent OTP.
7. In **Parcel Collection Management**, Guard selects the actual Resident collecting the parcel and enters that person's OTP.
8. Confirm `parcel_collections.collected_by` is the actual Resident and `verified_by` is the signed-in Guard.
9. Test incorrect, expired, used and revoked OTPs. Five failed attempts must lock verification for 15 minutes.

## Visitor QR regression checks

Use the existing development Admin account to inspect the seeded QR pass records.

- QR pass 1: `CVPMS-DEMO-QR-ONE-TIME-2026-TEST-ONLY`
- QR pass 2: `CVPMS-DEMO-QR-SECOND-2026-TEST-ONLY`

Validate a pass once; reusing the same token must fail. The parcel privacy migration must not change visitor QR expiry, one-time validation or the existing visitor-record visibility rules.

## Role and data limitations

The development database currently contains one active Admin profile. The seed script intentionally does not fabricate Guard or Resident Auth users. Create separate Auth identities through the app before testing household membership, parcel privacy, notifications and delegated collection.

## Cleanup

No automatic cleanup is performed. This avoids accidentally deleting unrelated records or dependent rows. Fixtures are marked with `CVPMS_TEST_SEED_V1` and units have a `TEST-BLOCK-` prefix. Review dependencies before removing any of them.
