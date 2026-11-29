create or replace function public.admin_create_unit_with_generated_key(
  p_block_name text,
  p_unit_number text,
  p_floor_label text default null::text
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
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  -- floor_label is optional in residential_units; only Block and Unit number
  -- are required to create a Unit.
  if nullif(trim(p_block_name), '') is null
     or nullif(trim(p_unit_number), '') is null then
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

  insert into public.residential_units as inserted_unit (
    block_name,
    unit_number,
    floor_label
  )
  values (
    trim(p_block_name),
    trim(p_unit_number),
    nullif(trim(p_floor_label), '')
  )
  returning inserted_unit.residential_units_id into v_residential_units_id;

  insert into app_private.registration_access_keys(
    residential_units_id,
    key_hash,
    key_value,
    label,
    is_active
  )
  values (
    v_residential_units_id,
    extensions.crypt(v_key, extensions.gen_salt('bf')),
    v_key,
    concat_ws(
      ' / ',
      nullif(trim(p_block_name), ''),
      nullif(trim(p_floor_label), ''),
      nullif(trim(p_unit_number), '')
    ),
    true
  );

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (
    v_admin_profiles_id,
    'unit_created_with_generated_access_key',
    'residential_unit',
    v_residential_units_id::text
  );

  return query select v_residential_units_id, v_key;
end;
$function$;
