-- Serialize Guard intake/assignment and Resident sharing with Unit changes.
-- Profile locks are acquired before Unit/Parcel locks so a Resident cannot move
-- concurrently with a new parcel assignment or Delegate grant.

begin;

create or replace function public.guard_register_parcel_for_resident(
  p_residential_units_id uuid,
  p_recipient_profiles_id uuid,
  p_courier_name text,
  p_tracking_reference text,
  p_description text,
  p_parcel_label text
)
returns table(parcels_id uuid, collection_otp text, otp_expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_parcels_id uuid;
  v_receiver_profiles_id uuid := (select app_private.current_profile_id());
  v_recipient_name text;
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;
  if v_receiver_profiles_id is null then
    raise exception 'receiver_profile_not_found';
  end if;

  -- When a Resident is identified, lock their Profile and active membership
  -- first. A concurrent Unit change takes the same Profile-first lock order.
  if p_recipient_profiles_id is not null then
    select p.full_name into v_recipient_name
    from public.profiles p
    join public.unit_memberships m on m.profiles_id = p.profiles_id
    where p.profiles_id = p_recipient_profiles_id
      and p.app_role = 'resident'::public.app_role
      and p.account_status = 'active'::public.account_status
      and m.residential_units_id = p_residential_units_id
      and m.is_active
    for update of p, m;
    if not found or v_recipient_name is null then
      raise exception 'recipient_not_active_in_unit';
    end if;
  end if;

  -- Profile -> Unit lock order matches Admin removal and Resident Unit change.
  perform 1
  from public.residential_units
  where residential_units_id = p_residential_units_id and is_active
  for update;
  if not found then raise exception 'unit_not_found_or_inactive'; end if;

  insert into public.parcels as inserted_parcel(
    residential_units_id, recipient_name_snapshot, courier_name,
    tracking_reference, description, parcel_label, status, received_at, notified_at
  )
  values (
    p_residential_units_id,
    coalesce(v_recipient_name, 'Unassigned'),
    nullif(trim(p_courier_name), ''),
    nullif(trim(p_tracking_reference), ''),
    nullif(trim(p_description), ''),
    nullif(trim(p_parcel_label), ''),
    case
      when p_recipient_profiles_id is null then 'received'::public.parcel_status
      else 'notified'::public.parcel_status
    end,
    now(),
    case when p_recipient_profiles_id is null then null else now() end
  )
  returning inserted_parcel.parcels_id into v_parcels_id;

  insert into public.parcel_receivers(parcels_id, profiles_id)
  values (v_parcels_id, v_receiver_profiles_id);

  if p_recipient_profiles_id is not null then
    insert into public.parcel_recipients(parcels_id, profiles_id)
    values (v_parcels_id, p_recipient_profiles_id);

    perform 1
    from app_private.issue_parcel_collection_otp_notification(
      v_parcels_id,
      p_recipient_profiles_id,
      v_receiver_profiles_id,
      'parcel_received',
      'Parcel received',
      'A parcel for your Unit has arrived. Your personal collection code is included in this private notification.'
    );
  end if;

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    v_receiver_profiles_id, 'parcel_registered', 'parcel', v_parcels_id::text,
    jsonb_build_object(
      'residential_units_id', p_residential_units_id,
      'recipient_profiles_id', p_recipient_profiles_id
    )
  );

  -- Never expose the Owner's notification code to the Guard caller.
  return query select v_parcels_id, null::text, null::timestamptz;
end;
$function$;

revoke all on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text, text)
  from public, anon;
grant execute on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text, text)
  to authenticated;

create or replace function public.guard_assign_parcel_owner(
  p_parcels_id uuid,
  p_recipient_profiles_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_unit_id uuid;
  v_parcel public.parcels%rowtype;
  v_recipient public.profiles%rowtype;
  v_guard_profiles_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;

  -- Read the Unit identifier without locking the Parcel, then acquire the
  -- target Profile/membership before locking Unit and Parcel rows.
  select residential_units_id into v_unit_id
  from public.parcels
  where parcels_id = p_parcels_id;
  if not found then raise exception 'parcel_not_found'; end if;

  select p.* into v_recipient
  from public.profiles p
  join public.unit_memberships m on m.profiles_id = p.profiles_id
  where p.profiles_id = p_recipient_profiles_id
    and p.app_role = 'resident'::public.app_role
    and p.account_status = 'active'::public.account_status
    and m.residential_units_id = v_unit_id
    and m.is_active
  for update of p, m;
  if not found then raise exception 'recipient_not_active_in_unit'; end if;

  perform 1
  from public.residential_units
  where residential_units_id = v_unit_id and is_active
  for update;
  if not found then raise exception 'unit_not_found_or_inactive'; end if;

  select * into v_parcel
  from public.parcels
  where parcels_id = p_parcels_id
  for update;
  if not found then raise exception 'parcel_not_found'; end if;
  if v_parcel.residential_units_id <> v_unit_id then
    raise exception 'parcel_unit_changed';
  end if;
  if v_parcel.status not in ('received'::public.parcel_status, 'notified'::public.parcel_status) then
    raise exception 'parcel_not_awaiting_collection';
  end if;
  if exists (
    select 1 from public.parcel_recipients r
    where r.parcels_id = p_parcels_id
  ) then
    raise exception 'parcel_owner_already_assigned';
  end if;

  insert into public.parcel_recipients(parcels_id, profiles_id)
  values (p_parcels_id, p_recipient_profiles_id);

  update public.parcels
  set recipient_name_snapshot = v_recipient.full_name,
      status = 'notified'::public.parcel_status,
      notified_at = now(),
      updated_at = now()
  where parcels_id = p_parcels_id;

  perform 1
  from app_private.issue_parcel_collection_otp_notification(
    p_parcels_id,
    p_recipient_profiles_id,
    v_guard_profiles_id,
    'parcel_received',
    'Parcel received',
    'A parcel has been assigned to you. Your personal collection code is included in this private notification.'
  );

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_guard_profiles_id, 'parcel_owner_assigned', 'parcel', p_parcels_id::text);
end;
$function$;

revoke all on function public.guard_assign_parcel_owner(uuid, uuid)
  from public, anon;
grant execute on function public.guard_assign_parcel_owner(uuid, uuid)
  to authenticated;

create or replace function public.resident_revoke_parcel_share(p_parcel_shares_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_owner_profiles_id uuid := (select app_private.current_profile_id());
  v_parcels_id uuid;
  v_delegate_profiles_id uuid;
begin
  if v_owner_profiles_id is null or not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;

  -- Read Parcel identity first, then lock Parcel -> Share -> Credential.
  select s.parcels_id into v_parcels_id
  from public.parcel_shares s
  join public.parcel_share_owners owner_link
    on owner_link.parcel_shares_id = s.parcel_shares_id
  where s.parcel_shares_id = p_parcel_shares_id
    and owner_link.profiles_id = v_owner_profiles_id;
  if not found then raise exception 'active_share_not_found'; end if;

  perform 1
  from public.parcels p
  where p.parcels_id = v_parcels_id
  for update;
  if not found then raise exception 'parcel_not_found'; end if;

  select recipient.profiles_id into v_delegate_profiles_id
  from public.parcel_shares s
  join public.parcel_share_owners owner_link
    on owner_link.parcel_shares_id = s.parcel_shares_id
  join public.parcel_share_recipients recipient
    on recipient.parcel_shares_id = s.parcel_shares_id
  where s.parcel_shares_id = p_parcel_shares_id
    and owner_link.profiles_id = v_owner_profiles_id
    and s.revoked_at is null
  for update of s;
  if not found then raise exception 'active_share_not_found'; end if;

  update public.parcel_shares
  set revoked_at = now()
  where parcel_shares_id = p_parcel_shares_id;

  update public.parcel_collection_credentials
  set revoked_at = now()
  where parcels_id = v_parcels_id
    and profiles_id = v_delegate_profiles_id
    and used_at is null
    and revoked_at is null;

  insert into public.parcel_notifications(
    parcels_id, profiles_id, notification_type, title, message
  )
  values (
    v_parcels_id, v_delegate_profiles_id, 'parcel_share_revoked',
    'Parcel access revoked',
    'The parcel Owner removed your access. You can no longer view or collect this parcel.'
  );

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    v_owner_profiles_id, 'parcel_share_revoked', 'parcel_share', p_parcel_shares_id::text,
    jsonb_build_object('parcels_id', v_parcels_id, 'delegate_profiles_id', v_delegate_profiles_id)
  );
end;
$function$;

revoke all on function public.resident_revoke_parcel_share(uuid)
  from public, anon;
grant execute on function public.resident_revoke_parcel_share(uuid)
  to authenticated;

create or replace function public.resident_share_parcel(
  p_parcels_id uuid,
  p_shared_with_profiles_id uuid
)
returns table(share_id uuid)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_owner_profiles_id uuid := (select app_private.current_profile_id());
  v_unit_id uuid;
  v_locked_unit_id uuid;
  v_current_owner_profiles_id uuid;
  v_share_id uuid;
  v_recipient_name text;
begin
  if v_owner_profiles_id is null or not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;
  if p_shared_with_profiles_id is null then
    raise exception 'delegate_not_active_in_unit';
  end if;
  if p_shared_with_profiles_id = v_owner_profiles_id then
    raise exception 'cannot_share_with_self';
  end if;

  -- Read the current Parcel Owner/Unit without taking a Parcel lock.
  select parcel.residential_units_id, recipient.profiles_id
  into v_unit_id, v_current_owner_profiles_id
  from public.parcels parcel
  join public.parcel_recipients recipient on recipient.parcels_id = parcel.parcels_id
  where parcel.parcels_id = p_parcels_id
    and parcel.status in ('received'::public.parcel_status, 'notified'::public.parcel_status);
  if not found or v_current_owner_profiles_id <> v_owner_profiles_id then
    raise exception 'parcel_owner_required';
  end if;

  -- Lock both parties in a deterministic order before Unit and Parcel locks.
  -- A concurrent transfer locks the same Profile first and therefore cannot
  -- leave a newly-created active share attached to a departed Delegate.
  perform 1
  from public.profiles p
  where p.profiles_id in (v_owner_profiles_id, p_shared_with_profiles_id)
  order by p.profiles_id
  for update;

  perform 1
  from public.residential_units
  where residential_units_id = v_unit_id and is_active
  for update;
  if not found then raise exception 'unit_not_found_or_inactive'; end if;

  select parcel.residential_units_id, recipient.profiles_id
  into v_locked_unit_id, v_current_owner_profiles_id
  from public.parcels parcel
  join public.parcel_recipients recipient on recipient.parcels_id = parcel.parcels_id
  where parcel.parcels_id = p_parcels_id
    and parcel.status in ('received'::public.parcel_status, 'notified'::public.parcel_status)
  for update of parcel;
  if not found
     or v_locked_unit_id <> v_unit_id
     or v_current_owner_profiles_id <> v_owner_profiles_id then
    raise exception 'parcel_owner_required';
  end if;

  select p.full_name into v_recipient_name
  from public.profiles p
  join public.unit_memberships m on m.profiles_id = p.profiles_id
  where p.profiles_id = p_shared_with_profiles_id
    and p.app_role = 'resident'::public.app_role
    and p.account_status = 'active'::public.account_status
    and m.residential_units_id = v_unit_id
    and m.is_active
  for update of p, m;
  if not found or v_recipient_name is null then
    raise exception 'delegate_not_active_in_unit';
  end if;

  if exists (
    select 1
    from public.parcel_shares s
    join public.parcel_share_owners so on so.parcel_shares_id = s.parcel_shares_id
    join public.parcel_share_recipients sr on sr.parcel_shares_id = s.parcel_shares_id
    where s.parcels_id = p_parcels_id
      and s.revoked_at is null
      and so.profiles_id = v_owner_profiles_id
      and sr.profiles_id = p_shared_with_profiles_id
  ) then
    raise exception 'parcel_already_shared_with_delegate';
  end if;

  insert into public.parcel_shares as inserted_share(parcels_id, created_at)
  values (p_parcels_id, now())
  returning inserted_share.parcel_shares_id into v_share_id;

  insert into public.parcel_share_owners(parcel_shares_id, profiles_id)
  values (v_share_id, v_owner_profiles_id);
  insert into public.parcel_share_recipients(parcel_shares_id, profiles_id)
  values (v_share_id, p_shared_with_profiles_id);

  perform 1
  from app_private.issue_parcel_collection_otp_notification(
    p_parcels_id,
    p_shared_with_profiles_id,
    v_owner_profiles_id,
    'parcel_shared',
    'Parcel shared with you',
    'A household member shared a Parcel with you. Your personal collection code is included in this private notification.'
  );

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    v_owner_profiles_id, 'parcel_shared', 'parcel_share', v_share_id::text,
    jsonb_build_object('parcels_id', p_parcels_id, 'shared_with_profiles_id', p_shared_with_profiles_id)
  );

  return query select v_share_id;
end;
$function$;

revoke all on function public.resident_share_parcel(uuid, uuid)
  from public, anon;
grant execute on function public.resident_share_parcel(uuid, uuid)
  to authenticated;

notify pgrst, 'reload schema';
commit;
