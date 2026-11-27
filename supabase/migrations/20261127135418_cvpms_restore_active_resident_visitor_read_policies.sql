-- Restore active-Resident authorization after the Phase 3A target-FK policy cutover.
-- The cutover recreated these two policies and accidentally dropped the explicit
-- active-account condition from the Resident owner branches.
begin;

drop policy if exists preapprovals_read_related on public.visitor_pre_approvals;
create policy preapprovals_read_related
on public.visitor_pre_approvals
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

drop policy if exists passes_read_staff_or_owner on public.visitor_passes;
create policy passes_read_staff_or_owner
on public.visitor_passes
for select
to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or (
    (select app_private.is_active_resident())
    and exists (
      select 1
      from public.visitor_pre_approvals v
      where v.visitor_pre_approvals_id = visitor_passes.visitor_pre_approvals_id
        and v.profiles_id = (select app_private.current_profile_id())
        and (select app_private.is_unit_member(v.residential_units_id))
    )
  )
);

notify pgrst, 'reload schema';
commit;
