-- CVPMS Demo: allow Admins to re-display the current Unit Access Key.
-- The key and its verification hash remain in the non-exposed app_private schema.
-- Only this Admin-checked RPC can return the current key to the Android Admin UI.

alter table app_private.registration_access_keys
  add column if not exists key_value text;

comment on column app_private.registration_access_keys.key_value is
  'Current Unit Access Key value for the Admin reveal UI. Kept in the non-exposed app_private schema; ordinary client table access remains revoked. key_hash remains the verifier used by registration.';

revoke all on app_private.registration_access_keys from public, anon, authenticated;

create or replace function public.admin_create_unit_with_generated_key(
  p_block_name text,
  p_unit_number text,
  p_floor_label text
)
returns table(unit_id uuid, unit_access_key text)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_unit_id uuid;
  v_key text;
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  if nullif(trim(p_block_name), '') is null
     or nullif(trim(p_unit_number), '') is null
     or nullif(trim(p_floor_label), '') is null then
    raise exception 'unit_details_required';
  end if;

  loop
    v_key := encode(extensions.gen_random_bytes(16), 'hex');
    exit when not exists (
      select 1
      from app_private.registration_access_keys k
      where k.is_active
        and extensions.crypt(v_key, k.key_hash) = k.key_hash
    );
  end loop;

  insert into public.residential_units(block_name, unit_number, floor_label)
  values (trim(p_block_name), trim(p_unit_number), trim(p_floor_label))
  returning id into v_unit_id;

  insert into app_private.registration_access_keys(unit_id, key_hash, key_value, label, is_active)
  values (
    v_unit_id,
    extensions.crypt(v_key, extensions.gen_salt('bf')),
    v_key,
    trim(p_block_name) || ' / ' || trim(p_floor_label) || ' / ' || trim(p_unit_number),
    true
  );

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'unit_created_with_generated_access_key', 'residential_unit', v_unit_id::text);

  return query select v_unit_id, v_key;
end;
$function$;

revoke all on function public.admin_create_unit_with_generated_key(text, text, text) from public, anon;
grant execute on function public.admin_create_unit_with_generated_key(text, text, text) to authenticated;

create or replace function public.admin_rotate_unit_access_key(p_unit_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_key text;
  v_unit record;
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  select id, block_name, floor_label, unit_number
    into v_unit
  from public.residential_units
  where id = p_unit_id and is_active
  for update;
  if not found then raise exception 'unit_not_found_or_inactive'; end if;

  update app_private.registration_access_keys
     set is_active = false
   where unit_id = p_unit_id and is_active;

  loop
    v_key := encode(extensions.gen_random_bytes(16), 'hex');
    exit when not exists (
      select 1 from app_private.registration_access_keys k
      where k.is_active and extensions.crypt(v_key, k.key_hash) = k.key_hash
    );
  end loop;

  insert into app_private.registration_access_keys(unit_id, key_hash, key_value, label, is_active)
  values (
    p_unit_id,
    extensions.crypt(v_key, extensions.gen_salt('bf')),
    v_key,
    v_unit.block_name || ' / ' || v_unit.floor_label || ' / ' || v_unit.unit_number,
    true
  );

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'unit_access_key_rotated', 'residential_unit', p_unit_id::text);

  return v_key;
end;
$function$;

revoke all on function public.admin_rotate_unit_access_key(uuid) from public, anon;
grant execute on function public.admin_rotate_unit_access_key(uuid) to authenticated;

create or replace function public.admin_get_unit_access_key(p_unit_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_key text;
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  select k.key_value
    into v_key
  from app_private.registration_access_keys k
  join public.residential_units u on u.id = k.unit_id
  where k.unit_id = p_unit_id
    and k.is_active
    and u.is_active
  order by k.created_at desc
  limit 1;

  if v_key is null then
    raise exception 'active_unit_access_key_not_revealable_rotate_required';
  end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'unit_access_key_revealed', 'residential_unit', p_unit_id::text);

  return v_key;
end;
$function$;

revoke all on function public.admin_get_unit_access_key(uuid) from public, anon;
grant execute on function public.admin_get_unit_access_key(uuid) to authenticated;

-- Include the current active-key version so the Android masked reveal state is
-- automatically discarded after a key rotation or revocation.
drop function if exists public.admin_list_unit_access_key_status();

create function public.admin_list_unit_access_key_status()
returns table(unit_id uuid, has_active_access_key boolean, key_created_at timestamptz)
language plpgsql
security definer
set search_path = ''
stable
as $function$
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  return query
  select
    u.id,
    exists (
      select 1
      from app_private.registration_access_keys k
      where k.unit_id = u.id
        and k.is_active
    ),
    (
      select max(k.created_at)
      from app_private.registration_access_keys k
      where k.unit_id = u.id
        and k.is_active
    )
  from public.residential_units u
  order by u.block_name, u.floor_label, u.unit_number;
end;
$function$;

revoke all on function public.admin_list_unit_access_key_status() from public, anon;
grant execute on function public.admin_list_unit_access_key_status() to authenticated;
notify pgrst, 'reload schema';
