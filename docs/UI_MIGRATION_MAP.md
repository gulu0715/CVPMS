# CVPMS MagicPath-to-Compose migration map

## Shared visual tokens
| Token | Value |
|---|---|
| Navy | `#142B45` |
| Blue | `#2463A6` |
| Teal | `#16877D` |
| Background | `#F4F6F8` |
| Surface | `#FFFFFF` |
| Main text | `#172B3A` |
| Secondary text | `#637381` |
| Border | `#DCE4EA` |
| Success / Warning / Error | `#16835D / #B7791F / #C2413B` |

## Role page mapping
| MagicPath role page | Native route | Existing data / operation |
|---|---|---|
| Admin Overview | dashboard | `dashboard/summary/` |
| Admin Accounts | accounts | `admin/accounts/` and current approval/status RPC adapter |
| Admin Residents | residents | `residents/` |
| Admin Units | units | `units/` |
| Admin Visitors | visitors | `visitors/` |
| Admin Passes | preapprovals | `visitor-pre-approvals/` |
| Admin Parcels | parcels | `parcels/` |
| Admin Collection | collections | `parcel-collections/` |
| Admin Approvals | accounts approval workflow | Existing route; no invented API |
| Admin Profile | profile | `auth/me/` |
| Guard Overview / Units / Visitors | dashboard / units / visitors | Role-restricted current reads |
| Guard QR Validation | qrvalidate | ZXing scan/manual input + existing QR validation RPC |
| Guard Parcels / Collection / Profile | parcels / collections / profile | Existing Guard RPC and Auth adapters |
| Resident Overview / My Unit / Household | dashboard / units / household | Existing RLS reads and household RPCs |
| Resident Passes / Visitors / Parcels / Collection / Profile | preapprovals / visitors / parcels / collections / profile | Existing Resident-scoped reads and RPCs |

## Native adaptations
- The wide MagicPath workspace is adapted to a phone-first bottom navigation with a More sheet. Each role keeps three frequent destinations visible and all other authorised pages one tap away.
- Notifications remain Admin-only because the current Android/Supabase project only exposes the Admin notifications route.
- OTP, invitation tokens and QR payloads keep their one-time semantics; the UI does not fabricate or reconstruct secrets.
- The new screen files are presentation-only. Existing session-bound backend adapters continue to own business logic and authorization.
