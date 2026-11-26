-- CVPMS API identity semantics: keep Auth UUID and Profile/Unit IDs distinct.
begin;

drop function if exists public.admin_list_accounts();
create function public.admin_list_accounts()
returns table(
  profiles_id uuid,
  auth_user_id uuid,
  email text,
  full_name text,
  phone text,
  app_role text,
  account_status text,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not (select app_private.is_admin()) then raise exception 'admin_required'; end if;

  return query
  select p.profiles_id, p.id, u.email::text, p.full_name, p.phone,
         p.app_role::text, p.account_status::text, p.created_at
  from public.profiles p
  join auth.users u on u.id = p.id
  order by p.created_at desc;
end;
$function$;
revoke all on function public.admin_list_accounts() from public, anon;
grant execute on function public.admin_list_accounts() to authenticated;

create or replace function public.resident_get_household_overview()
returns jsonb
language plpgsql
security definer
set search_path = ''
stable
as $function$
declare
  v_profile_id uuid := (select app_private.current_profile_id());
  v_auth_user_id uuid := (select auth.uid());
  v_units jsonb;
  v_members jsonb;
begin
  if v_profile_id is null or not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'residential_units_id', u.residential_units_id,
        'block_name', u.block_name,
        'unit_number', u.unit_number,
        'floor_label', u.floor_label,
        'unit_code', concat_ws('-', u.block_name, u.floor_label, u.unit_number),
        'is_active', u.is_active
      ) order by u.block_name, u.floor_label, u.unit_number
    ),
    '[]'::jsonb
  )
  into v_units
  from public.unit_memberships m
  join public.residential_units u on u.residential_units_id = m.residential_units_id
  where m.profiles_id = v_profile_id and m.is_active;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'auth_user_id', p.id,
        'profiles_id', p.profiles_id,
        'residential_units_id', m.residential_units_id,
        'display_name', p.full_name
      ) order by p.full_name
    ),
    '[]'::jsonb
  )
  into v_members
  from public.unit_memberships mine
  join public.unit_memberships m
    on m.residential_units_id = mine.residential_units_id and m.is_active
  join public.profiles p on p.profiles_id = m.profiles_id
  where mine.profiles_id = v_profile_id
    and mine.is_active
    and m.profiles_id <> v_profile_id
    and p.app_role = 'resident'
    and p.account_status = 'active';

  return jsonb_build_object(
    'auth_user_id', v_auth_user_id,
    'profiles_id', v_profile_id,
    'units', v_units,
    'members', v_members
  );
end;
$function$;
revoke all on function public.resident_get_household_overview() from public, anon;
grant execute on function public.resident_get_household_overview() to authenticated;

notify pgrst, 'reload schema';
commit;
