-- DEVELOPMENT ONLY. Never run this fixture script in production.
-- Requires 20261116090000_household_parcel_privacy_foundation.sql first.
-- Creates deterministic keys for the 24 TEST-BLOCK-A/B/C fixtures:
-- A1a/A1b ... C4a/C4b. These are intentionally guessable and are not production secrets.

begin;

update app_private.registration_access_keys
set is_active = false
where is_active and unit_id is null;

insert into app_private.registration_access_keys(unit_id,key_hash,label,is_active)
select
  u.id,
  extensions.crypt(
    lower(
      upper(regexp_replace(u.block_name, '^TEST-BLOCK-', ''))
      || substring(u.floor_label from '([0-9]+)')
      || case when u.unit_number ~ '-U1$' then 'a' else 'b' end
    ),
    extensions.gen_salt('bf')
  ),
  upper(regexp_replace(u.block_name, '^TEST-BLOCK-', ''))
    || substring(u.floor_label from '([0-9]+)')
    || case when u.unit_number ~ '-U1$' then 'a' else 'b' end,
  true
from public.residential_units u
where u.block_name in ('TEST-BLOCK-A','TEST-BLOCK-B','TEST-BLOCK-C')
  and u.floor_label in ('Floor 1','Floor 2','Floor 3','Floor 4')
  and u.unit_number in ('F1-U1','F1-U2','F2-U1','F2-U2','F3-U1','F3-U2','F4-U1','F4-U2')
  and not exists (
    select 1 from app_private.registration_access_keys k
    where k.unit_id=u.id and k.is_active
  );

commit;

-- Expected key pattern: A1a, A1b, A2a, A2b ... C4a, C4b.
-- Keys are not selected or displayed by a public API; share them only in the test setup.
