-- Restore active-Resident checks on UnitMembership self-read after target-FK cutover.
begin;

drop policy if exists memberships_read_related on public.unit_memberships;
create policy memberships_read_related
on public.unit_memberships
for select
to authenticated
using (
  (
    profiles_id = (select app_private.current_profile_id())
    and (select app_private.is_active_resident())
  )
  or (select app_private.is_admin())
  or (select app_private.is_guard())
  or (select app_private.is_unit_member(residential_units_id))
);

notify pgrst, 'reload schema';
commit;
