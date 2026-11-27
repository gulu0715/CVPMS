# CVPMS Agent Instructions

This repository has one canonical implementation: **the \`main\` branch**.

Read first:
1. \`docs/CONFIRMED_CHANGE_SPEC_2026-11-16.md\` — approved behavior.
2. \`docs/ARCHITECTURE.md\` — current boundaries and data model.
3. \`docs/IMPLEMENTATION_STATUS.md\` — verified state.
4. \`docs/ACCEPTANCE_TESTS.md\` — role-based workflows.

Old PR descriptions, handoffs, migrations and chats are history, not current requirements.

## Product rules
- Resident registration requires personal details + a valid server-issued Unit Access Key; success directly creates an independent active account and Unit membership.
- Multiple independent Residents may use the same active Unit Access Key to join a Unit.
- All Residents in a Unit are equal. No household owner, Primary/Secondary hierarchy, invitation, acceptance token or Resident-managed member removal exists.
- Household Members is a read-only list of other active Residents in the same Unit.
- Unit membership does not expose another person's parcels. Parcel sharing is explicit, per-parcel and revocable.
- Visitor QR passes are approved, expiring and one-time.
- Owners and active Delegates generate their own private parcel OTP. Guard never receives plaintext OTP from registration or sharing.

## Engineering rules
- Do not add retired invitation routes, DTO fields, RPCs, membership-rank columns, Primary helpers or compatibility shims.
- Current client is Kotlin + Jetpack Compose; backend is Supabase. Do not restore Django/MariaDB as active services.
- Keep service-role credentials server-side. Never commit secrets or OTP plaintext.
- Sensitive writes use role/ownership-checked RPCs or the trusted Edge Function; keep RLS enabled.
- Schema changes are forward migrations. Never rewrite a migration already applied to hosted Supabase.
- Preserve real profiles, Units, memberships, visitors, parcels, notifications, collections and audit history.
- Verify every fix. Report source, automated tests, hosted deployment and physical-device acceptance separately.
- Integrate approved work into \`main\`; avoid long-lived parallel implementations.


## Single-main workflow (user requirement)
- `main` is the only development branch and the single source of truth. Make future changes directly on `main`.
- Do not create feature branches, draft branches, pull requests, or parallel implementations unless the user explicitly requests them.
- Do not create additional PRs to carry work that can be committed directly to `main`.
- GitHub Actions must remain manual-only (`workflow_dispatch`). Do not add automatic `push` or `pull_request` triggers, dispatch workflows, or rerun jobs unless the user explicitly asks.
- Build Android APKs locally on the user's computer; do not add or use Actions-based APK build workflows unless explicitly requested.
- Keep hosted Supabase schema changes as forward-only migrations committed to `main`; preserve existing production data and keep repository migration versions aligned with the hosted migration history.
