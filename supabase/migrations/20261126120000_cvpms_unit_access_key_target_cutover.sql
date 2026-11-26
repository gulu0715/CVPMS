-- CVPMS 23-entity Unit Access Key and registration API cutover.
-- Every Unit relationship uses ResidentialUnits.residential_units_id.
-- Auth UUID remains Profiles.id only at the authentication boundary.

begin;

create unique index if not exists uq_unit_memberships_residential_units_profiles
  on public.unit_memberships(residential_units_id, profiles_id);

drop function if exists public.resolve_unit_access_key(text);
create function public.resolve_unit_access_key(p_unit_access_key text)
returns table(residential_units_id uuid, block_name text, floor_label text, unit_number text)
language sql
security definer
set search_path = ''
stable
as $function$
  select u.residential_units_id, u.block_name, u.floor_label, u.unit_number
  from app_private.registration_access_keys k
  join public.residential_units u
    on u.residential_units_id = k.residential_units_id
  where k.is_active
    and u.is_active
    and nullif(trim(p_unit_access_key), '') is not null
    and length(trim(p_unit_access_key)) in (16, 32)
    and trim(p_unit_access_key) !~ '[^A-Za-z0-9]'
    and extensions.crypt(lower(trim(p_unit_access_key)), k.key_hash) = k.key_hash
  limit 1;
$function$;
revoke all on function public.resolve_unit_access_key(text) from public, anon, authenticated;
grant execute on function public.resolve_unit_access_key(text) to service_role;

drop function if exists public.admin_create_unit_with_generated_key(text, text, text);
create function public.admin_create_unit_with_generated_key(
  p_block_name text,
  p_unit_number text,
  p_floor_label text
)
returns table(residential_units_id uuid, unit_access_key text)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_residential_units_id uuid;
  v_key text;
  v_admin_profiles_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_admin()) then raise exception 'admin_required'; end if;
  if nullif(trim(p_block_name), '') is null
     or nullif(trim(p_unit_number), '') is null
     or nullif(trim(p_floor_label), '') is null then
    raise exception 'unit_details_required';
  end if;

  loop
    v_key := encode(extensions.gen_random_bytes(16), 'hex');
    exit when not exists (
      select 1 from app_private.registration_access_keys k
      where k.is_active and extensions.crypt(v_key, k.key_hash) = k.key_hash
    );
  end loop;

  insert into public.residential_units as inserted_unit (block_name, unit_number, floor_label)
  values (trim(p_block_name), trim(p_unit_number), trim(p_floor_label))
  returning inserted_unit.residential_units_id into v_residential_units_id;

  insert into app_private.registration_access_keys(
    residential_units_id, key_hash, key_value, label, is_active
  )
  values (
    v_residential_units_id,
    extensions.crypt(v_key, extensions.gen_salt('bf')),
    v_key,
    trim(p_block_name) || ' / ' || trim(p_floor_label) || ' / ' || trim(p_unit_number),
    true
  );

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (
    v_admin_profiles_id, 'unit_created_with_generated_access_key',
    'residential_unit', v_residential_units_id::text
  );

  return query select v_residential_units_id, v_key;
end;
$function$;
revoke all on function public.admin_create_unit_with_generated_key(text, text, text) from public, anon;
grant execute on function public.admin_create_unit_with_generated_key(text, text, text) to authenticated;

drop function if exists public.admin_rotate_unit_access_key(uuid);
create function public.admin_rotate_unit_access_key(p_residential_units_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_key text;
  v_unit record;
  v_admin_profiles_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_admin()) then raise exception 'admin_required'; end if;

  select residential_units_id, block_name, floor_label, unit_number
    into v_unit
  from public.residential_units
  where residential_units_id = p_residential_units_id and is_active
  for update;
  if not found then raise exception 'unit_not_found_or_inactive'; end if;

  update app_private.registration_access_keys
     set is_active = false
   where residential_units_id = p_residential_units_id and is_active;

  loop
    v_key := encode(extensions.gen_random_bytes(16), 'hex');
    exit when not exists (
      select 1 from app_private.registration_access_keys k
      where k.is_active and extensions.crypt(v_key, k.key_hash) = k.key_hash
    );
  end loop;

  insert into app_private.registration_access_keys(
    residential_units_id, key_hash, key_value, label, is_active
  )
  values (
    p_residential_units_id,
    extensions.crypt(v_key, extensions.gen_salt('bf')),
    v_key,
    v_unit.block_name || ' / ' || v_unit.floor_label || ' / ' || v_unit.unit_number,
    true
  );

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_admin_profiles_id, 'unit_access_key_rotated', 'residential_unit', p_residential_units_id::text);
  return v_key;
end;
$function$;
revoke all on function public.admin_rotate_unit_access_key(uuid) from public, anon;
grant execute on function public.admin_rotate_unit_access_key(uuid) to authenticated;

drop function if exists public.admin_revoke_unit_access_key(uuid);
create function public.admin_revoke_unit_access_key(p_residential_units_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_admin_profiles_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_admin()) then raise exception 'admin_required'; end if;

  update app_private.registration_access_keys
     set is_active = false
   where residential_units_id = p_residential_units_id and is_active;
  if not found then raise exception 'active_unit_access_key_not_found'; end if;

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_admin_profiles_id, 'unit_access_key_revoked', 'residential_unit', p_residential_units_id::text);
end;
$function$;
revoke all on function public.admin_revoke_unit_access_key(uuid) from public, anon;
grant execute on function public.admin_revoke_unit_access_key(uuid) to authenticated;

drop function if exists public.admin_get_unit_access_key(uuid);
create function public.admin_get_unit_access_key(p_residential_units_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_key text;
  v_admin_profiles_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_admin()) then raise exception 'admin_required'; end if;

  select k.key_value into v_key
  from app_private.registration_access_keys k
  join public.residential_units u
    on u.residential_units_id = k.residential_units_id
  where k.residential_units_id = p_residential_units_id
    and k.is_active and u.is_active
  order by k.created_at desc
  limit 1;

  if v_key is null then raise exception 'active_unit_access_key_not_revealable_rotate_required'; end if;

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_admin_profiles_id, 'unit_access_key_revealed', 'residential_unit', p_residential_units_id::text);
  return v_key;
end;
$function$;
revoke all on function public.admin_get_unit_access_key(uuid) from public, anon;
grant execute on function public.admin_get_unit_access_key(uuid) to authenticated;

drop function if exists public.admin_list_unit_access_key_status();
create function public.admin_list_unit_access_key_status()
returns table(residential_units_id uuid, has_active_access_key boolean, key_created_at timestamptz)
language plpgsql
security definer
set search_path = ''
stable
as $function$
begin
  if not (select app_private.is_admin()) then raise exception 'admin_required'; end if;

  return query
  select
    u.residential_units_id,
    exists (
      select 1 from app_private.registration_access_keys k
      where k.residential_units_id = u.residential_units_id and k.is_active
    ),
    (
      select max(k.created_at) from app_private.registration_access_keys k
      where k.residential_units_id = u.residential_units_id and k.is_active
    )
  from public.residential_units u
  order by u.block_name, u.floor_label, u.unit_number;
end;
$function$;
revoke all on function public.admin_list_unit_access_key_status() from public, anon;
grant execute on function public.admin_list_unit_access_key_status() to authenticated;

drop function if exists public.admin_list_accounts();
create function public.admin_list_accounts()
returns table(
  profiles_id uuid,
  id uuid,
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

-- Service-role registration boundary: p_user_id remains the Auth identity;
-- relationship storage below uses Profiles.profiles_id and target Unit IDs.
drop function if exists public.resident_assign_unit_after_registration(uuid, uuid);
create function public.resident_assign_unit_after_registration(
  p_user_id uuid,
  p_residential_units_id uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_profile_id uuid;
begin
  if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'service_role_required';
  end if;

  select p.profiles_id into v_profile_id
  from public.profiles p
  where p.id = p_user_id
    and p.app_role = 'resident'::public.app_role
    and p.account_status = 'active'::public.account_status
  for update;
  if v_profile_id is null then raise exception 'active_resident_required'; end if;

  perform 1 from public.residential_units
  where residential_units_id = p_residential_units_id and is_active
  for update;
  if not found then raise exception 'unit_not_found_or_inactive'; end if;

  insert into public.unit_memberships(residential_units_id, profiles_id, is_active, joined_at)
  values (p_residential_units_id, v_profile_id, true, now())
  on conflict (residential_units_id, profiles_id) do update
    set is_active = true, joined_at = now();
  return 'member';
end;
$function$;
revoke all on function public.resident_assign_unit_after_registration(uuid, uuid) from public, anon, authenticated;
grant execute on function public.resident_assign_unit_after_registration(uuid, uuid) to service_role;

drop function if exists public.resident_change_unit_after_key(uuid, uuid);
create function public.resident_change_unit_after_key(
  p_user_id uuid,
  p_residential_units_id uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_profile_id uuid;
  v_share record;
  v_other_profiles_id uuid;
begin
  if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'service_role_required';
  end if;

  select p.profiles_id into v_profile_id
  from public.profiles p
  where p.id = p_user_id
    and p.app_role = 'resident'::public.app_role
    and p.account_status = 'active'::public.account_status
  for update;
  if v_profile_id is null then raise exception 'active_resident_required'; end if;

  perform 1 from public.residential_units
  where residential_units_id = p_residential_units_id and is_active
  for update;
  if not found then raise exception 'unit_not_found_or_inactive'; end if;

  if exists (
    select 1 from public.unit_memberships
    where profiles_id = v_profile_id
      and residential_units_id = p_residential_units_id
      and is_active
  ) then return 'member'; end if;

  -- Serialize active source and destination Unit changes in deterministic order.
  perform 1
  from public.residential_units u
  where u.residential_units_id = p_residential_units_id
     or u.residential_units_id in (
       select m.residential_units_id from public.unit_memberships m
       where m.profiles_id = v_profile_id and m.is_active
     )
  order by u.residential_units_id
  for update;

  -- Revoke all individual grants involving this Resident and notify the other side.
  for v_share in
    select s.parcel_shares_id, s.parcels_id,
           o.profiles_id as owner_profiles_id,
           d.profiles_id as delegate_profiles_id
    from public.parcel_shares s
    join public.parcel_share_owners o on o.parcel_shares_id = s.parcel_shares_id
    join public.parcel_share_recipients d on d.parcel_shares_id = s.parcel_shares_id
    where s.revoked_at is null
      and (o.profiles_id = v_profile_id or d.profiles_id = v_profile_id)
    order by s.parcel_shares_id
    for update of s
  loop
    update public.parcel_shares
    set revoked_at = now()
    where parcel_shares_id = v_share.parcel_shares_id;

    v_other_profiles_id := case
      when v_share.owner_profiles_id = v_profile_id then v_share.delegate_profiles_id
      else v_share.owner_profiles_id
    end;

    insert into public.parcel_notifications(
      parcels_id, profiles_id, notification_type, title, message
    )
    values (
      v_share.parcels_id, v_other_profiles_id, 'parcel_share_revoked',
      'Parcel sharing ended',
      'Parcel access changed because a Resident Unit membership changed. Open CVPMS to review your parcel access.'
    );
  end loop;

  update public.parcel_collection_credentials c
  set revoked_at = now()
  where c.revoked_at is null and c.used_at is null
    and (
      c.profiles_id = v_profile_id
      or c.parcels_id in (
        select r.parcels_id from public.parcel_recipients r
        where r.profiles_id = v_profile_id
      )
    );

  update public.unit_memberships
  set is_active = false
  where profiles_id = v_profile_id and is_active;

  insert into public.unit_memberships(residential_units_id, profiles_id, is_active, joined_at)
  values (p_residential_units_id, v_profile_id, true, now())
  on conflict (residential_units_id, profiles_id) do update
    set is_active = true, joined_at = now();

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    v_profile_id, 'resident_unit_changed', 'residential_unit', p_residential_units_id::text,
    jsonb_build_object('residential_units_id', p_residential_units_id)
  );
  return 'member';
end;
$function$;
revoke all on function public.resident_change_unit_after_key(uuid, uuid) from public, anon, authenticated;
grant execute on function public.resident_change_unit_after_key(uuid, uuid) to service_role;

notify pgrst, 'reload schema';
commit;
