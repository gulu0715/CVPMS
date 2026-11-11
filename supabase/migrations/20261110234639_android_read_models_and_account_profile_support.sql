-- Migration deployed to project kungburtizbyaxiifkck on 2026-11-11.
-- Android read models and profile support. SECURITY DEFINER functions are intentional
-- authenticated RPC entry points; each validates caller role / unit ownership.

grant update (full_name, phone) on public.profiles to authenticated;

create or replace function public.admin_list_accounts()
returns table (
  user_id uuid,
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
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  return query
  select p.id, u.email::text, p.full_name, p.phone,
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
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_email text;
  v_role public.app_role;
  v_status public.account_status;
  v_result jsonb;
begin
  if v_uid is null then
    raise exception 'authentication_required';
  end if;

  select lower(u.email), p.app_role, p.account_status
    into v_email, v_role, v_status
  from auth.users u
  join public.profiles p on p.id = u.id
  where u.id = v_uid;

  if v_role <> 'resident' or v_status not in ('pending', 'active') then
    raise exception 'resident_account_required';
  end if;

  select jsonb_build_object(
    'can_manage_members',
      exists (
        select 1 from public.unit_memberships m
        where m.user_id = v_uid
          and m.is_active
          and m.membership_role = 'primary'
      ),
    'can_accept_household_invitation',
      exists (
        select 1 from public.household_invitations i
        where lower(i.invitee_email) = v_email
          and i.status = 'pending'
          and i.expires_at > now()
      ),
    'units',
      coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'id', u.id,
            'unit_code', u.block_name || ' / ' || u.unit_number,
            'status', case when u.is_active then 'ACTIVE' else 'INACTIVE' end
          ) order by u.block_name, u.unit_number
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
            'role', upper(m.membership_role::text),
            'unit_id', m.unit_id,
            'unit_code', u.block_name || ' / ' || u.unit_number
          ) order by (m.membership_role = 'primary') desc, p.full_name
        )
        from public.unit_memberships m
        join public.profiles p on p.id = m.user_id
        join public.residential_units u on u.id = m.unit_id
        where m.is_active
          and m.unit_id in (
            select mine.unit_id
            from public.unit_memberships mine
            where mine.user_id = v_uid and mine.is_active
          )
      ), '[]'::jsonb),
    'invitations',
      coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'id', i.id,
            'invitee_email', i.invitee_email,
            'status', upper(i.status::text),
            'expires_at', i.expires_at,
            'unit_id', i.unit_id,
            'unit_code', u.block_name || ' / ' || u.unit_number
          ) order by i.created_at desc
        )
        from public.household_invitations i
        join public.residential_units u on u.id = i.unit_id
        where (
          (i.invited_by = v_uid and exists (
            select 1 from public.unit_memberships own
            where own.unit_id = i.unit_id
              and own.user_id = v_uid
              and own.is_active
              and own.membership_role = 'primary'
          ))
          or (lower(i.invitee_email) = v_email and i.status = 'pending' and i.expires_at > now())
        )
      ), '[]'::jsonb)
  ) into v_result;

  return v_result;
end;
$function$;

revoke all on function public.resident_get_household_overview() from public, anon;
grant execute on function public.resident_get_household_overview() to authenticated;

create or replace function public.resident_revoke_household_invitation(p_invitation_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;

  update public.household_invitations i
  set status = 'revoked'
  where i.id = p_invitation_id
    and i.invited_by = (select auth.uid())
    and i.status = 'pending'
    and exists (
      select 1 from public.unit_memberships m
      where m.unit_id = i.unit_id
        and m.user_id = (select auth.uid())
        and m.is_active
        and m.membership_role = 'primary'
    );

  if not found then
    raise exception 'invitation_not_found_or_not_revokeable';
  end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'household_invitation_revoked',
          'household_invitation', p_invitation_id::text);
end;
$function$;

revoke all on function public.resident_revoke_household_invitation(uuid) from public, anon;
grant execute on function public.resident_revoke_household_invitation(uuid) to authenticated;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  insert into public.profiles(id, full_name, phone, app_role, account_status)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name',''),
    coalesce(new.phone, new.raw_user_meta_data ->> 'phone'),
    'resident',
    'pending'
  );
  return new;
end;
$function$;
