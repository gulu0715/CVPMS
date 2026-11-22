# CVPMS Local Test Fixture Guide

This guide is for disposable local Supabase only. The seed script refuses a hosted Supabase URL. It must never run against production or a shared database with real users.

## Initialize local environment

~~~bash
supabase start
eval "$(supabase status -o env)"
export SUPABASE_URL="$API_URL"
export SUPABASE_SERVICE_ROLE_KEY="$SERVICE_ROLE_KEY"
export DATABASE_URL="$DB_URL"
bash supabase/seed_demo_data.sh
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/verify_demo_seed.sql
~~~

## Local account set

All accounts are independent Auth identities ending in @cvpms.test. The seed script documents the local-only default password in its help/output; never reuse it on a hosted environment.

| Role | Email | Name | Scenario |
|---|---|---|---|
| Admin | admin@cvpms.test | Carmen Lee | Unit/key/account management |
| Guard | guard@cvpms.test | Daniel Rahman | Visitor gate and parcel receiving/collection |
| Resident | alicia.tan@cvpms.test | Alicia Tan | Owner with private parcel and share |
| Resident | brandon.lim@cvpms.test | Brandon Lim | Same-Unit Member and Delegate |
| Resident | chloe.ng@cvpms.test | Chloe Ng | Same-Unit Member without parcel share |
| Resident | darren.wong@cvpms.test | Darren Wong | Separate Unit |
| Resident | evelyn.goh@cvpms.test | Evelyn Goh | Private parcel Owner |
| Resident | farid.aziz@cvpms.test | Farid Aziz | Same-Unit Resident |
| Resident | grace.chan@cvpms.test | Grace Chan | Suspended-account access-denial scenario |

The seed includes 24 Units, independent membership rows, visitor states, gate records, parcel states, private notifications, share/revoke history and completed collection records. Same-Unit Residents are equal; there are no invitation tokens or Primary/Secondary roles.

## Expected tests

1. Alicia, Brandon and Chloe see the same Unit/Household Members but cannot see each other's private parcel by default.
2. Only an explicit per-parcel share grants Brandon Delegate access.
3. Revoking that share immediately removes access and revokes the unused Delegate credential.
4. An unassigned parcel remains staff-only with no Resident notification and no personal OTP.
5. Guard can see operational parcel/visitor records but never receives Owner OTP plaintext.
6. Collection history distinguishes actual Resident collector from signed-in Guard verifier.

## Reset

Use only a disposable local database. Run supabase db reset, then rerun the seed script. No automatic cleanup deletes data. Never use broad DELETE statements against hosted databases.
