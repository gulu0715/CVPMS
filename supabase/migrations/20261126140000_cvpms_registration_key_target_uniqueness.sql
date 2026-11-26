-- Ensure one active Unit Access Key per target ResidentialUnit.
-- The older unit_id unique index remains only as compatibility protection.

begin;

do $guard$
begin
  if exists (
    select residential_units_id
    from app_private.registration_access_keys
    where is_active and residential_units_id is not null
    group by residential_units_id
    having count(*) > 1
  ) then
    raise exception 'Cannot create normalized active Unit Key index: duplicate active keys exist for a ResidentialUnit';
  end if;
end;
$guard$;

create unique index if not exists uq_registration_access_keys_one_active_per_residential_unit
  on app_private.registration_access_keys(residential_units_id)
  where is_active and residential_units_id is not null;

notify pgrst, 'reload schema';
commit;
