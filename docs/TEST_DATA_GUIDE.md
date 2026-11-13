# CVPMS Test Data Guide

These fixtures are for development and UI / workflow testing only. They are not real residents, visitors, units, parcels, notifications, or collection events. Do not seed them into a production database.

## Seed data

Run `supabase/test_seed.sql` against the development Supabase database. The script is transactional and idempotent: re-running it does not create duplicate units or fixture records. All seeded business records carry the marker `CVPMS_TEST_SEED_V1` in notes, descriptions, notification text, or audit metadata. Unit names use the `TEST-BLOCK` prefix.

## Fixture inventory

| Area | Test fixture |
|---|---|
| Residential units | TEST-BLOCK / T-01, T-02, T-03 |
| Visitor pre-approval | TEST VISITOR - QR VALIDATION (approved) |
| Visitor pre-approval | TEST VISITOR - PENDING (pending) |
| Visitor history | TEST VISITOR - WALK IN (checked in) |
| Visitor history | TEST VISITOR - COMPLETED (checked out) |
| Parcel receiving | Tracking reference TEST-OTP-001 (notified; OTP available) |
| Parcel collection history | Tracking reference TEST-COL-002 (completed test history) |
| In-app notification | TEST DATA - Parcel received |

## Manual test values

Use the currently configured development Admin account.

- QR validation test token: `CVPMS-DEMO-QR-ONE-TIME-2026-TEST-ONLY`
- Parcel collection test OTP: `246810`
- Parcel OTP fixture: tracking reference `TEST-OTP-001`
- Completed collection fixture: tracking reference `TEST-COL-002`

The QR value is stored only as a SHA-256 digest in `visitor_passes`. The OTP is stored only as a bcrypt hash in `parcel_credentials`. Both are test-only values, not real credentials.

## Suggested checks

1. Open Residential Units and confirm the three TEST-BLOCK units appear.
2. Open Visitor Pre-Approvals and confirm one approved and one pending test record appear.
3. Open QR Validation and enter the QR test token manually (or scan the companion QR image). A successful validation creates a QR visitor check-in. The pass is one-time and cannot be reused.
4. Open Visitor Records and confirm the walk-in examples appear; after step 3, confirm a QR check-in appears too.
5. Open Parcel Receiving and confirm TEST-OTP-001 appears with its test notification.
6. Use the collection verification flow with OTP 246810. A successful verification consumes the OTP and marks that test parcel collected.
7. Open Parcel Collection history and confirm TEST-COL-002 is present. After step 6, TEST-OTP-001 should also appear as collected.

The QR test token expires two days after seeding. The OTP expires seven days after seeding. Their one-time state is intentionally not reset by rerunning the seed script. To repeat a consumed QR / OTP test, request a fresh development test fixture rather than weakening the one-time validation behavior.

## Current account limitation

The development database currently has one active Admin profile. These fixtures are visible to the Admin role and can exercise the Admin-allowed QR / parcel verification RPCs. They do not create Guard or Resident Auth accounts, and they do not prove Resident-only household invitation / shared-unit access behavior. Those flows still require real test accounts created through Supabase Auth and then activated / assigned through the existing Admin workflow.

## Cleanup

No automatic cleanup is performed. This avoids accidentally deleting unrelated records. The fixtures are identifiable by the `CVPMS_TEST_SEED_V1` marker and the `TEST-BLOCK` unit prefix; review dependent records before deleting them.
