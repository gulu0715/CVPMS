-- DEVELOPMENT ONLY. Never run this fixture script in production.
-- Requires the unified Unit-bound key schema and all 24 MAPLE RESIDENCES demo units.
-- Keys are exactly 32 alphanumeric characters and pass the current registration validator.
-- Run this script only when regenerating the demo keys; test_seed.sql already creates them.

begin;

update app_private.registration_access_keys k
set is_active=false
where k.unit_id in (
  select id from public.residential_units
  where block_name in (
    'MAPLE RESIDENCES - BLOCK A',
    'MAPLE RESIDENCES - BLOCK B',
    'MAPLE RESIDENCES - BLOCK C'
  )
);

insert into app_private.registration_access_keys(unit_id,key_hash,label,is_active)
select
  u.id,
  extensions.crypt(
    lower(
      'CVPMS'
      || substring(u.block_name from 'BLOCK ([A-C])')
      || substring(u.floor_label from '([1-4])')
      || case when u.unit_number ~ '-U1$' then 'A' else 'B' end
      || repeat('0',24)
    ),
    extensions.gen_salt('bf')
  ),
  'LOCAL DEMO ONLY - '||u.block_name||' / '||u.floor_label||' / '||u.unit_number,
  true
from public.residential_units u
where u.block_name in (
    'MAPLE RESIDENCES - BLOCK A',
    'MAPLE RESIDENCES - BLOCK B',
    'MAPLE RESIDENCES - BLOCK C'
  )
  and u.floor_label in ('Floor 1','Floor 2','Floor 3','Floor 4')
  and u.unit_number in ('F1-U1','F1-U2','F2-U1','F2-U2','F3-U1','F3-U2','F4-U1','F4-U2');

commit;

-- Unit key pattern (32 characters):
-- CVPMS + block(A/B/C) + floor(1-4) + unit(A/B) + 24 zeroes.
-- Example: CVPMSA1A000000000000000000000000
-- Plaintext keys are development-only and must never be reused in production.
