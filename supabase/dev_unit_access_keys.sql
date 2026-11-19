-- CVPMS DEMO KEY REGENERATION.
-- Replaces the active key set only for the 24 Maple Residences demo units.
-- Keeps key_hash (bcrypt verifier) and key_value (Admin reveal display value) synchronized.
-- Prefer rerunning test_seed.sql for normal idempotent bootstrap.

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
) and k.is_active;

insert into app_private.registration_access_keys(unit_id,key_hash,key_value,label,is_active)
select
  u.id,
  extensions.crypt(k.key_value, extensions.gen_salt('bf')),
  k.key_value,
  'CVPMS DEMO - '||u.block_name||' / '||u.floor_label||' / '||u.unit_number,
  true
from public.residential_units u
cross join lateral (
  select left(encode(extensions.digest(
    'CVPMS-DEMO-UNIT:'
    || substring(u.block_name from 'BLOCK ([A-C])')
    || ':' || substring(u.floor_label from '([1-4])')
    || ':' || case when u.unit_number ~ '-U1$' then '1' else '2' end,
    'sha256'
  ), 'hex'), 32) as key_value
) k
where u.block_name in (
    'MAPLE RESIDENCES - BLOCK A',
    'MAPLE RESIDENCES - BLOCK B',
    'MAPLE RESIDENCES - BLOCK C'
  )
  and u.floor_label in ('Floor 1','Floor 2','Floor 3','Floor 4')
  and u.unit_number in ('F1-U1','F1-U2','F2-U1','F2-U2','F3-U1','F3-U2','F4-U1','F4-U2');

commit;
