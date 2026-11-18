-- Household Members lists the other Residents in the same Unit, not the signed-in user.
-- The current Resident still counts as a Unit member in the underlying membership table.

create or replace function public.resident_get_household_overview()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_role public.app_role;
  v_status public.account_status;
  v_result jsonb;
begin
  if v_uid is null then
    raise exception 'authentication_required';
  end if;

  select p.app_role, p.account_status
    into v_role, v_status
  from public.profiles p
  where p.id = v_uid;

  if v_role <> 'resident' or v_status <> 'active' then
    raise exception 'active_resident_account_required';
  end if;

  select jsonb_build_object(
    'can_manage_members', false,
    'can_accept_household_invitation', false,
    'units',
      coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'id', u.id,
            'unit_code', u.block_name || ' / ' || u.floor_label || ' / ' || u.unit_number,
            'status', case when u.is_active then 'ACTIVE' else 'INACTIVE' end
          ) order by u.block_name, u.floor_label, u.unit_number
        )
        from public.unit_memberships m
        join public.residential_units u on u.id = m.unit_id
        where m.user_id = v_uid and m.is_active
      ), '[]'::jsonb),
    'members',
      coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'id', p.id,
            'display_name', p.full_name,
            'role', 'Resident',
            'unit_id', m.unit_id,
            'unit_code', u.block_name || ' / ' || u.floor_label || ' / ' || u.unit_number
          ) order by p.full_name
        )
        from public.unit_memberships m
        join public.profiles p on p.id = m.user_id
        join public.residential_units u on u.id = m.unit_id
        where m.is_active
          and p.app_role = 'resident'
          and p.account_status = 'active'
          and p.id <> v_uid
          and m.unit_id in (
            select mine.unit_id
            from public.unit_memberships mine
            where mine.user_id = v_uid and mine.is_active
          )
      ), '[]'::jsonb),
    'invitations', '[]'::jsonb
  ) into v_result;

  return v_result;
end;
$function$;

revoke all on function public.resident_get_household_overview() from public, anon;
grant execute on function public.resident_get_household_overview() to authenticated;

notify pgrst, 'reload schema';
