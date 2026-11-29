-- Keep both the legacy five-argument intake RPC and the current six-argument
-- parcel-label RPC. Do not use a default on the sixth argument: PostgREST must
-- resolve each named-argument payload to one unambiguous function signature.

drop function if exists public.guard_register_parcel_for_resident(uuid, uuid, text, text, text, text);

create function public.guard_register_parcel_for_resident(
  p_unit_id uuid,
  p_recipient_user_id uuid,
  p_courier_name text,
  p_tracking_reference text,
  p_description text,
  p_parcel_label text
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

  -- Guard never receives the Owner's OTP plaintext.
  return query select v_id, null::text, null::timestamptz;
end;
$function$;

-- Compatibility for existing APKs and the repository's five-argument DB contract.
create or replace function public.guard_register_parcel_for_resident(
  p_unit_id uuid,
  p_recipient_user_id uuid,
  p_courier_name text,
  p_tracking_reference text,
  p_description text
)
returns table(parcel_id uuid, collection_otp text, otp_expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
begin
  -- The delegated implementation stores recipient_name_snapshot.
  -- It preserves the Guard contract: return query select v_id, null::text, null::timestamptz
  return query
  select intake.parcel_id, intake.collection_otp, intake.otp_expires_at
  from public.guard_register_parcel_for_resident(
    p_unit_id,
    p_recipient_user_id,
    p_courier_name,
    p_tracking_reference,
    p_description,
    p_description
  ) as intake;
end;
$function$;

revoke all on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text) from public, anon;
revoke all on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text, text) from public, anon;
grant execute on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text) to authenticated, service_role;
grant execute on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text, text) to authenticated, service_role;

notify pgrst, 'reload schema';
