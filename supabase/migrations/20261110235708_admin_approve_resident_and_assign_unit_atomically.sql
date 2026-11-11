-- Atomic approval + first unit assignment for a pending Resident.
-- The entire operation is one PostgreSQL transaction: a failed unit assignment
-- cannot leave the account activated without its primary-unit membership.

create or replace function public.admin_approve_resident_to_unit(
  p_user_id uuid,
  p_unit_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_membership uuid;
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  if not exists (
    select 1 from public.profiles
    where id = p_user_id
      and app_role = 'resident'
      and account_status = 'pending'
  ) then
    raise exception 'pending_resident_required';
  end if;

  if not exists (
    select 1 from public.residential_units
    where id = p_unit_id and is_active
  ) then
    raise exception 'unit_not_found_or_inactive';
  end if;

  if exists (
    select 1 from public.unit_memberships
    where unit_id = p_unit_id
      and membership_role = 'primary'
      and is_active
  ) then
    raise exception 'unit_already_has_primary_resident';
  end if;

  update public.profiles
  set app_role = 'resident', account_status = 'active', updated_at = now()
  where id = p_user_id;

  insert into public.unit_memberships(unit_id, user_id, membership_role, is_active)
  values (p_unit_id, p_user_id, 'primary', true)
  returning id into v_membership;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    (select auth.uid()), 'resident_approved_and_assigned', 'unit_membership',
    v_membership::text, jsonb_build_object('user_id', p_user_id, 'unit_id', p_unit_id)
  );

  return v_membership;
end;
$function$;

revoke all on function public.admin_approve_resident_to_unit(uuid, uuid) from public, anon;
grant execute on function public.admin_approve_resident_to_unit(uuid, uuid) to authenticated;
