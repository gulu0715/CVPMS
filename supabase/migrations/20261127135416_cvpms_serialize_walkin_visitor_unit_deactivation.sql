-- Serialize Guard walk-in check-in with Admin Unit deactivation.
begin;

create or replace function public.guard_register_walk_in(
  p_residential_units_id uuid,
  p_visitor_name text,
  p_visitor_phone text,
  p_vehicle_no text,
  p_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_id uuid;
  v_guard_profile_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;
  if v_guard_profile_id is null then
    raise exception 'guard_profile_not_found';
  end if;
  if nullif(trim(p_visitor_name), '') is null then
    raise exception 'visitor_name_required';
  end if;

  -- Match Admin Unit deactivation and parcel intake: lock and recheck the
  -- active Unit before recording a new walk-in check-in.
  perform 1
  from public.residential_units ru
  where ru.residential_units_id = p_residential_units_id
    and ru.is_active
  for update;

  if not found then
    raise exception 'unit_not_found_or_inactive';
  end if;

  insert into public.visitor_records as inserted_record(
    residential_units_id, visitor_name, visitor_phone, visitor_vehicle_no,
    entry_method, status, notes
  )
  values (
    p_residential_units_id,
    trim(p_visitor_name),
    nullif(trim(p_visitor_phone), ''),
    nullif(trim(p_vehicle_no), ''),
    'walk_in',
    'checked_in',
    nullif(trim(p_notes), '')
  )
  returning inserted_record.visitor_records_id into v_id;

  insert into public.visitor_record_check_ins(visitor_records_id, profiles_id, checked_in_at)
  values (v_id, v_guard_profile_id, now());

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_guard_profile_id, 'visitor_walk_in_registered', 'visitor_record', v_id::text);

  return v_id;
end;
$function$;

revoke all on function public.guard_register_walk_in(uuid, text, text, text, text)
  from public, anon;
grant execute on function public.guard_register_walk_in(uuid, text, text, text, text)
  to authenticated;

notify pgrst, 'reload schema';
commit;
