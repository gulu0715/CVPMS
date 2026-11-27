-- Enforce two invariants from the approved CVPMS registration model:
-- one active Unit per Resident, and no active unbound/global registration key.
-- Historical inactive memberships and retired unbound keys remain preserved.

begin;

do $preflight$
begin
  if exists (
    select 1
    from public.unit_memberships
    where is_active
    group by profiles_id
    having count(*) > 1
  ) then
    raise exception
      'CVPMS integrity migration stopped: a Resident has more than one active Unit membership';
  end if;

  if exists (
    select 1
    from app_private.registration_access_keys
    where is_active and residential_units_id is null
  ) then
    raise exception
      'CVPMS integrity migration stopped: an active Unit Access Key is not linked to a ResidentialUnit';
  end if;
end;
$preflight$;

-- A Resident can move Units, but can only have one active membership at a time.
-- Inactive rows remain as membership history.
create unique index if not exists uq_unit_memberships_one_active_unit_per_profile
  on public.unit_memberships(profiles_id)
  where is_active;

-- Retired global/unbound keys may remain as inactive history only.
alter table app_private.registration_access_keys
  add constraint registration_access_keys_active_requires_unit
  check (not is_active or residential_units_id is not null);

notify pgrst, 'reload schema';
commit;
