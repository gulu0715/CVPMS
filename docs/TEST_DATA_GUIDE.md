# CVPMS Real-Data Validation Guide

This guide uses only real, owner-authorised accounts and records created through the existing application workflows. Do not add fabricated residents, units, visitors, parcels, QR passes, OTPs or household relationships. Do not recreate a SQL seed script or run manual INSERT statements against the hosted project.

## Current hosted development snapshot

Read-only inspection on 2026-11-16 found:

| Item | Current state |
|---|---:|
| Active Admin profiles | 1 |
| Pending Resident profiles | 4 |
| Guard profiles | 0 |
| Active unit memberships | 0 |
| Residential units | 24, all TEST-BLOCK fixtures |
| Visitor pre-approvals | 3 legacy fixtures |
| QR passes | 2, both expired |
| Marked visitor records | 3 |
| Parcels | 5 legacy fixtures |
| Parcel OTP credentials | 2 still unconsumed, unexpired and not locked |
| In-app parcel notifications | 5 legacy fixtures |
| Parcel collection records | 3 legacy fixtures |
| Household invitations | 0 |

The fixture audit marker is `CVPMS_TEST_SEED_V1`. These records are development fixtures, not real community business records. They remain in the hosted database; no deletion or credential invalidation has been performed. Do not treat the TEST-BLOCK units or fixture transactions as real homes, visitors or parcels.

The former `supabase/test_seed.sql` script was removed from this PR in commit `c23b79c`. Do not restore or run it.

## Required authorised accounts and units

### Admin

The existing active Admin account is the only currently available active role. Use it only through the authorised account holder.

### Resident

The current app registration screen calls the existing `resident-registration` Edge Function. It requires a real active residential unit and a valid registration key. The function creates an active Resident profile and links the account to that unit: the first active membership becomes Primary; later registrations for the same unit become members.

Alternatively, an existing pending real Auth account can be approved by Admin and assigned to an actual unit through User Account Management.

Before this flow can be tested, an authorised Admin must create actual residential units in Resident & Unit Management and use a valid registration key issued through the existing owner-controlled process. Do not copy registration keys into source code, documentation, chat or screenshots.

### Guard

The current registration screen creates Residents only. A real Guard account must already exist as a pending Auth-triggered profile. The existing `on_auth_user_created` trigger creates a pending Resident profile for a new Auth user; an authorised Admin can then choose **Approve Guard** in User Account Management. Use an actual Guard identity and its consent; do not create synthetic Auth users for testing.

### Household member

A Primary Resident must invite the real household member's email address. The invitee must sign in with that same email and accept the one-time invitation token. The token should be shared directly with the intended invitee and must never be committed or logged. Admin approval of an accepted pending member remains part of the existing workflow.

## Real-data acceptance sequence

1. Sign in as the authorised Admin. Verify session restoration, refresh and logout.
2. Create actual units using the real community's approved block, floor and unit details.
3. Register or approve an actual Resident and verify the correct unit membership and role.
4. Provision an actual Guard through the existing Auth-trigger and Admin approval path.
5. Verify Admin, Guard and Resident access to all six fixed modules and confirm denied actions remain denied by RLS/RPC.
6. As a Primary Resident, create a real visitor pre-approval. As Guard, scan its QR with the camera and confirm server-side validation. Test expired, reused, cancelled and network-failure outcomes only with owner-authorised records.
7. As Guard, receive a real parcel for the authorised unit. Give the one-time OTP securely to the intended Resident and verify wrong, expired, locked and successful collection outcomes. Do not put OTPs in logs, documentation or chat.
8. As Primary Resident, invite the real household member. Test acceptance with the matching email, then test invitation revocation and member-access revocation.
9. Recreate the Android process, relaunch the app and verify the encrypted session, selected language and current server-backed role state.
10. Repeat on a small physical screen and verify camera permission denial, offline recovery, empty states, accessibility labels and navigation.

Only create real records when the authorised account holder deliberately performs the workflow. No automated seed or synthetic record generation is part of this plan. No email, SMS or push delivery is claimed; parcel notifications are currently in-app only.

## Credential hygiene and outstanding owner action

The previous version of this guide committed a shared development registration key and sample QR / OTP values in plaintext. Those values are intentionally omitted from the current guide. The repository is private, but committed values remain accessible to repository collaborators and in Git history. Removing the current file contents does not erase historical commits.

Treat the previously committed development registration key as exposed and rotate it through the owner-controlled registration-key process. Two legacy fixture parcel OTP credentials were still valid at the time of inspection; an authorised owner must invalidate them. The two QR fixture passes were already expired.

No key rotation, OTP invalidation, fixture deletion, Auth-setting change or database mutation has been performed by this implementation run. Fixture cleanup requires explicit owner authorisation and a dependency review before any destructive operation.
