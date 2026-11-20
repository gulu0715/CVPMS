# CVPMS Record Details UI

## Scope

The Android record cards expose an inline, collapsed-by-default `Details / 详情` section for:

- Resident & Unit Management (`units`)
- User Account Management (`accounts`, Admin workspace only)
- Visitor Record Management (`visitors`)
- Parcel Receiving Management (`parcels`)

The Visitor Pre-Approval and Parcel Collection modules keep their existing cards and actions. The details panel does not replace existing fields, buttons, Unit Access Key controls, or parcel privacy workflows.

## Interaction

- The panel expands inside the existing card; it does not navigate away or open a full-screen dialog.
- Only one record is expanded per current module page.
- Lazy list rows use stable record identifiers.
- Unit membership names and Owner parcel-share history are fetched only after the corresponding card is expanded.
- Existing Admin Unit Access Key Show/Hide stays in its original row. The details panel shows key status only, never the key value.

## Role and data boundaries

| Area | Data source | Boundary |
|---|---|---|
| Unit details, Admin | Active memberships plus Admin-visible active Resident profiles | Names only; no membership hierarchy is shown |
| Unit details, Guard | `guard_list_unit_residents` | Existing Guard/Admin role check remains authoritative; inactive Units do not expose a resident list to Guard |
| Unit details, Resident | `resident_get_household_overview` | Only the current Resident's Unit and active household member names; the signed-in Resident is included as `You` |
| Account details | `admin_list_accounts` plus RLS-protected Unit membership reads | Admin workspace only; includes email, phone, role, status, linked Unit and profile creation time |
| Visitor details | Existing `visitor_records` read under RLS | Visitor identity, visit purpose, entry method and recorded in/out times; no raw actor UUIDs or QR token |
| Parcel details | Existing parcel read under owner/share/staff RLS | Owner, active Delegate or staff sees only the records already returned by policy |
| Parcel share history | `resident_list_parcel_shares` | Loaded only for the parcel Owner; RPC enforces ownership; delegates and staff do not receive other members' share history |

## Parcel notification state

`notification_status` is derived from both the parcel recipient and the canonical `parcels.notified_at` timestamp:

- `NOT_SENT`: no Owner is assigned, or the notification timestamp is absent.
- `IN_APP`: an Owner is assigned and `notified_at` is present.

This is an in-app notification creation status, not proof of delivery, reading, email, SMS or push notification.

## Secret handling

- Parcel OTP plaintext, OTP hashes, expiry credentials and credential-table fields are not part of the details payload.
- Unit Access Key plaintext remains in the existing Admin-only reveal action and is not copied into generic details data.
- Unit, account, visitor and parcel UUIDs are not rendered as user-facing detail values.
- Parcel notification inbox content remains recipient-only under existing RLS.

## Regression checklist

- [ ] Admin: expand/collapse Unit, Account, Visitor and Parcel details; existing actions remain available.
- [ ] Admin: Unit key Show/Hide, Rotate, Revoke and Generate controls remain in the original location.
- [ ] Guard: view permitted Unit/Visitor/Parcel details; check-out and receiving/collection actions remain available.
- [ ] Guard: inactive Unit details do not attempt the active-Unit resident-list RPC.
- [ ] Resident: Unit details list the signed-in Resident plus other active household members.
- [ ] Resident: Account management is not exposed.
- [ ] Resident Owner: parcel detail includes their share history; share/revoke and personal OTP actions remain unchanged.
- [ ] Resident Delegate: only the explicitly shared parcel is shown; no Owner share-history list or OTP plaintext is exposed.
- [ ] Unassigned parcel: notification status reads `Not sent` until Owner assignment creates the notification.
- [ ] English and Chinese labels are complete; small-screen scrolling and expanded-card behavior are checked on a physical device.

CI compilation and automated tests do not replace physical Android device acceptance.