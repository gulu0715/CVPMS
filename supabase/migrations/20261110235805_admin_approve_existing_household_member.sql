-- Admin approval for a Resident who has already accepted a household invitation.
-- Requires an existing active MEMBER relationship in an active residential unit.

create or replace function public.admin_approve_existing_household_member(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  if not exists (
    select 1 from public.profiles p
    where p.id = p_user_id
      and p.app_role = 'resident'
      and p.account_status = 'pending'
  ) then
    raise exception 'pending_resident_required';
  end if;

  if not exists (
    select 1
    from public.unit_memberships m
    join public.residential_units u on u.id = m.unit_id
    where m.user_id = p_user_id
      and m.membership_role = 'member'
      and m.is_active
      and u.is_active
  ) then
    raise exception 'active_household_membership_required';
  end if;

  update public.profiles
  set account_status = 'active', updated_at = now()
  where id = p_user_id;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'household_member_account_approved', 'profile', p_user_id::text);
end;
$function$;

revoke all on function public.admin_approve_existing_household_member(uuid) from public, anon;
grant execute on function public.admin_approve_existing_household_member(uuid) to authenticated;
