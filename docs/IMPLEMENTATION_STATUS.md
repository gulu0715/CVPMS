# CVPMS Implementation Status

**Updated:** 2026-11-22  
**Canonical source:** GitHub \`main\`  
**Product baseline:** \`docs/CONFIRMED_CHANGE_SPEC_2026-11-16.md\`

## Verified before this cleanup
- PR #1's Native Compose changes were merged to \`main\` as \`3cfae810e6edd76e0fae515d82d3c5b11274d0e7\`.
- CI run #336 passed on PR #1's exact head before squash merge; it does not verify later commits.
- Hosted Supabase was ACTIVE_HEALTHY on PostgreSQL 17.11.
- Snapshot: 24 Units, 11 active Resident Unit memberships, 0 invitation rows, 10 visitor pre-approvals, 7 gate records, 17 parcels, 13 notifications, 3 parcel-share history rows and 5 completed collections.
- All 11 Unit memberships used the equal \`member\` value before retirement. Old invitation/Primary functions and a six-argument visitor compatibility overload still existed.
- Hosted \`resident-registration\` Edge Function was version 5 at this snapshot; source changes are not deployed until separately deployed.

## Verification layers
1. Source committed to \`main\`.
2. Clean local migration replay and pgTAP pass.
3. Deno + Kotlin tests and Debug APK build pass.
4. Hosted migration applied and verified.
5. Physical Android device acceptance completed.

Never claim a later layer from an earlier layer's success.
