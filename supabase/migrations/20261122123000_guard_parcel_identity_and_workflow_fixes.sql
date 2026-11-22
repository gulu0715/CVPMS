-- Guard workflow consistency fixes:
-- 1. Let older clients omit optional walk-in visitor phone/vehicle arguments.
-- 2. Add a human-readable parcel label for staff and Residents.
-- 3. Extend parcel registration with a defaulted final argument so old clients remain compatible.
-- 4. Keep all existing parcel records and ownership; do not create demo rows here.

alter table public.parcels
  add column if not exists parcel_label text;

update public.parcels p
set parcel_label = left(
  coalesce(
    nullif(trim(p.description), ''),
    nullif(trim(p.courier_name) || ' · ' || right(nullif(trim(p.tracking_reference), ''), 6), ''),
    nullif(trim(p.courier_name), ''),
    'Parcel ' || left(p.id::text, 8)
  ),
  80
)
where nullif(trim(p.parcel_label), '') is null;

create or replace function public.guard_register_walk_in(
  p_unit_id uuid,
  p_visitor_name text,
  p_visitor_phone text default null,
  p_vehicle_no text default null,
  p_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_id uuid;
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;

  if not exists (
    select 1
    from public.residential_units
    where id = p_unit_id and is_active
  ) then
    raise exception 'unit_not_found_or_inactive';
  end if;

  insert into public.visitor_records(
    unit_id, visitor_name, visitor_phone, visitor_vehicle_no,
    entry_method, checked_in_by, notes
  )
  values (
    p_unit_id, trim(p_visitor_name),
    nullif(trim(p_visitor_phone), ''),
    nullif(trim(p_vehicle_no), ''),
    'walk_in', (select auth.uid()), p_notes
  )
  returning id into v_id;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'visitor_walk_in_registered', 'visitor_record', v_id::text);

  return v_id;
end;
$function$;

drop function if exists public.guard_register_parcel_for_resident(uuid, uuid, text, text, text);

create function public.guard_register_parcel_for_resident(
  p_unit_id uuid,
  p_recipient_user_id uuid,
  p_courier_name text,
  p_tracking_reference text,
  p_description text,
  p_parcel_label text default null
)
returns table(parcel_id uuid, collection_otp text, otp_expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_id uuid;
  v_name text;
  v_status public.parcel_status;
  v_label text;
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;

  if not exists (
    select 1 from public.residential_units
    where id = p_unit_id and is_active
  ) then
    raise exception 'unit_not_found_or_inactive';
  end if;

  v_label := left(coalesce(
    nullif(trim(p_parcel_label), ''),
    nullif(trim(p_description), ''),
    nullif(trim(p_tracking_reference), ''),
    nullif(trim(p_courier_name), ''),
    'Unlabelled parcel'
  ), 80);

  if p_recipient_user_id is null then
    v_name := null;
    v_status := 'received'::public.parcel_status;
  else
    select p.full_name into v_name
    from public.profiles p
    join public.unit_memberships m on m.user_id = p.id
    where p.id = p_recipient_user_id
      and p.app_role = 'resident'
      and p.account_status = 'active'
      and m.unit_id = p_unit_id
      and m.is_active
    limit 1;

    if v_name is null then
      raise exception 'recipient_not_active_member_of_unit';
    end if;
    v_status := 'notified'::public.parcel_status;
  end if;

  insert into public.parcels(
    unit_id, received_by, recipient_name_snapshot, recipient_user_id,
    courier_name, tracking_reference, description, parcel_label, status
  )
  values (
    p_unit_id, (select auth.uid()), v_name, p_recipient_user_id,
    nullif(trim(p_courier_name), ''),
    nullif(trim(p_tracking_reference), ''),
    nullif(trim(p_description), ''),
    v_label,
    v_status
  )
  returning id into v_id;

  if p_recipient_user_id is not null then
    insert into public.parcel_notifications(
      parcel_id, recipient_user_id, notification_type, title, message
    )
    values (
      v_id, p_recipient_user_id, 'parcel_received', 'Parcel received',
      'A parcel addressed to you has arrived. Open CVPMS to view the parcel details and generate your personal collection code.'
    );

    update public.parcels set notified_at = now() where id = v_id;
  end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    (select auth.uid()),
    case when p_recipient_user_id is null
      then 'unassigned_parcel_registered'
      else 'parcel_registered_for_resident'
    end,
    'parcel',
    v_id::text,
    jsonb_build_object(
      'unit_id', p_unit_id,
      'recipient_user_id', p_recipient_user_id,
      'parcel_label', v_label
    )
  );

  -- The Guard never receives the Owner's OTP plaintext.
  return query select v_id, null::text, null::timestamptz;
end;
$function$;

revoke all on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text, text) from public;
revoke all on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text, text) from anon;
grant execute on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text, text) to authenticated, service_role;

notify pgrst, 'reload schema';
