-- Deliver the current personal Parcel collection OTP only to its authorized Resident inbox.
-- Guard RPCs continue returning NULL for OTP plaintext. Each Resident has an
-- independent hash; notification rows are recipient-scoped by ParcelNotifications RLS.

begin;

create or replace function app_private.issue_parcel_collection_otp_notification(
  p_parcels_id uuid,
  p_profiles_id uuid,
  p_actor_profiles_id uuid,
  p_notification_type text,
  p_notification_title text,
  p_notification_intro text
)
returns table(collection_otp text, otp_expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_otp text;
  v_random bytea;
  v_number bigint;
  v_expires_at timestamptz := now() + interval '15 minutes';
  v_message text;
  v_updated_rows bigint;
begin
  if p_notification_type not in ('parcel_received', 'parcel_shared') then
    raise exception 'parcel_otp_notification_type_invalid';
  end if;
  if p_parcels_id is null or p_profiles_id is null or p_actor_profiles_id is null then
    raise exception 'parcel_otp_notification_target_required';
  end if;

  v_random := extensions.gen_random_bytes(4);
  v_number := get_byte(v_random, 0)::bigint * 16777216
            + get_byte(v_random, 1)::bigint * 65536
            + get_byte(v_random, 2)::bigint * 256
            + get_byte(v_random, 3)::bigint;
  v_otp := lpad((100000 + (v_number % 900000))::text, 6, '0');

  insert into public.parcel_collection_credentials(
    parcels_id, profiles_id, otp_hash, expires_at,
    failed_attempts, locked_until, used_at, revoked_at
  )
  values (
    p_parcels_id, p_profiles_id,
    extensions.crypt(v_otp, extensions.gen_salt('bf')),
    v_expires_at, 0, null, null, null
  )
  on conflict (parcels_id, profiles_id) do update
    set otp_hash = excluded.otp_hash,
        expires_at = excluded.expires_at,
        failed_attempts = 0,
        locked_until = null,
        used_at = null,
        revoked_at = null;

  v_message := coalesce(nullif(trim(p_notification_intro), ''), 'Your parcel collection code is ready.')
    || ' Collection code: ' || v_otp
    || '. It expires at '
    || to_char(v_expires_at at time zone 'Asia/Kuala_Lumpur', 'YYYY-MM-DD HH24:MI')
    || ' (Malaysia time). Present this code to the Guard when collecting.';

  update public.parcel_notifications n
  set title = p_notification_title,
      message = v_message,
      read_at = null,
      created_at = now()
  where n.parcel_notifications_id = (
    select prior.parcel_notifications_id
    from public.parcel_notifications prior
    where prior.parcels_id = p_parcels_id
      and prior.profiles_id = p_profiles_id
      and prior.notification_type = p_notification_type
    order by prior.created_at desc, prior.parcel_notifications_id desc
    limit 1
  );
  get diagnostics v_updated_rows = row_count;

  if v_updated_rows = 0 then
    insert into public.parcel_notifications(
      parcels_id, profiles_id, notification_type, title, message
    )
    values (
      p_parcels_id, p_profiles_id, p_notification_type,
      p_notification_title, v_message
    );
  end if;

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    p_actor_profiles_id, 'parcel_collection_otp_generated', 'parcel', p_parcels_id::text,
    jsonb_build_object(
      'recipient_profiles_id', p_profiles_id,
      'expires_at', v_expires_at,
      'notification_type', p_notification_type
    )
  );

  return query select v_otp, v_expires_at;
end;
$function$;

revoke all on function app_private.issue_parcel_collection_otp_notification(uuid, uuid, uuid, text, text, text)
  from public, anon, authenticated, service_role;

-- Any code previously delivered to a Delegate becomes visibly invalid when its
-- share is revoked by the Owner, an Admin membership action, or a Unit transfer.
create or replace function app_private.invalidate_revoked_parcel_share_notification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_delegate_profiles_id uuid;
begin
  if old.revoked_at is null and new.revoked_at is not null then
    select sr.profiles_id into v_delegate_profiles_id
    from public.parcel_share_recipients sr
    where sr.parcel_shares_id = new.parcel_shares_id;

    if v_delegate_profiles_id is not null then
      update public.parcel_notifications n
      set title = 'Parcel access revoked',
          message = 'This Parcel share has been revoked. Your previously delivered collection code is invalidated and must not be used.',
          read_at = null,
          created_at = now()
      where n.parcel_notifications_id = (
        select prior.parcel_notifications_id
        from public.parcel_notifications prior
        where prior.parcels_id = new.parcels_id
          and prior.profiles_id = v_delegate_profiles_id
          and prior.notification_type = 'parcel_shared'
        order by prior.created_at desc, prior.parcel_notifications_id desc
        limit 1
      );
    end if;
  end if;
  return new;
end;
$function$;

revoke all on function app_private.invalidate_revoked_parcel_share_notification()
  from public, anon, authenticated, service_role;

drop trigger if exists trg_invalidate_revoked_parcel_share_notification on public.parcel_shares;
create trigger trg_invalidate_revoked_parcel_share_notification
after update of revoked_at on public.parcel_shares
for each row
when (old.revoked_at is null and new.revoked_at is not null)
execute function app_private.invalidate_revoked_parcel_share_notification();

-- When a pending Parcel Owner leaves the Unit, invalidate the notice that
-- contained their now-revoked OTP instead of leaving a stale code in the inbox.
create or replace function app_private.invalidate_unassigned_parcel_owner_notification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  update public.parcel_notifications n
  set title = 'Parcel returned to staff',
      message = 'This pending Parcel is no longer assigned to you because your Unit membership changed. Your previous collection code is invalidated. Contact the Guard or management if the Parcel should be reassigned.',
      read_at = null,
      created_at = now()
  where n.parcel_notifications_id = (
    select prior.parcel_notifications_id
    from public.parcel_notifications prior
    where prior.parcels_id = old.parcels_id
      and prior.profiles_id = old.profiles_id
      and prior.notification_type = 'parcel_received'
    order by prior.created_at desc, prior.parcel_notifications_id desc
    limit 1
  );
  return old;
end;
$function$;

revoke all on function app_private.invalidate_unassigned_parcel_owner_notification()
  from public, anon, authenticated, service_role;

drop trigger if exists trg_invalidate_unassigned_parcel_owner_notification on public.parcel_recipients;
create trigger trg_invalidate_unassigned_parcel_owner_notification
after delete on public.parcel_recipients
for each row
execute function app_private.invalidate_unassigned_parcel_owner_notification();

-- Once a valid OTP creates a ParcelCollection row, no previous Owner or
-- Delegate notification may continue to display a code that can no longer work.
create or replace function app_private.invalidate_collected_parcel_otp_notifications()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  update public.parcel_notifications n
  set title = 'Parcel collected',
      message = 'This Parcel has been collected successfully. Your previous collection code is no longer valid.',
      read_at = null,
      created_at = now()
  where n.parcels_id = new.parcels_id
    and n.notification_type in ('parcel_received', 'parcel_shared');

  return new;
end;
$function$;

revoke all on function app_private.invalidate_collected_parcel_otp_notifications()
  from public, anon, authenticated, service_role;

drop trigger if exists trg_invalidate_collected_parcel_otp_notifications on public.parcel_collections;
create trigger trg_invalidate_collected_parcel_otp_notifications
after insert on public.parcel_collections
for each row
execute function app_private.invalidate_collected_parcel_otp_notifications();

-- Guard receives no plaintext OTP. The private notification and credential are
-- created for the selected Owner in the same transaction as Parcel intake.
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
  if v_receiver_profiles_id is null then raise exception 'receiver_profile_not_found'; end if;
  if not exists (
    select 1 from public.residential_units
    where residential_units_id = p_residential_units_id and is_active
  ) then
    raise exception 'unit_not_found_or_inactive';
  end if;

  if p_recipient_profiles_id is not null then
    select p.full_name into v_recipient_name
    from public.profiles p
    join public.unit_memberships m on m.profiles_id = p.profiles_id
    where p.profiles_id = p_recipient_profiles_id
      and p.app_role = 'resident'::public.app_role
      and p.account_status = 'active'::public.account_status
      and m.residential_units_id = p_residential_units_id
      and m.is_active
    limit 1;
    if v_recipient_name is null then raise exception 'recipient_not_active_in_unit'; end if;
  end if;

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
  v_parcel public.parcels%rowtype;
  v_recipient public.profiles%rowtype;
  v_guard_profiles_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;
  select * into v_parcel from public.parcels
  where parcels_id = p_parcels_id for update;
  if not found then raise exception 'parcel_not_found'; end if;
  if v_parcel.status not in ('received'::public.parcel_status, 'notified'::public.parcel_status) then
    raise exception 'parcel_not_awaiting_collection';
  end if;
  if exists (select 1 from public.parcel_recipients r where r.parcels_id = p_parcels_id) then
    raise exception 'parcel_owner_already_assigned';
  end if;

  select p.* into v_recipient
  from public.profiles p
  join public.unit_memberships m on m.profiles_id = p.profiles_id
  where p.profiles_id = p_recipient_profiles_id
    and p.app_role = 'resident'::public.app_role
    and p.account_status = 'active'::public.account_status
    and m.residential_units_id = v_parcel.residential_units_id
    and m.is_active
  for update of p;
  if not found then raise exception 'recipient_not_active_in_unit'; end if;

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

create or replace function public.resident_generate_parcel_collection_otp(p_parcels_id uuid)
returns table(collection_otp text, otp_expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_profile_id uuid := (select app_private.current_profile_id());
  v_unit_id uuid;
  v_owner_profiles_id uuid;
  v_notification_type text;
  v_notification_title text;
  v_notification_intro text;
begin
  if v_profile_id is null or not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;

  select parcel.residential_units_id, recipient.profiles_id
  into v_unit_id, v_owner_profiles_id
  from public.parcels parcel
  left join public.parcel_recipients recipient on recipient.parcels_id = parcel.parcels_id
  where parcel.parcels_id = p_parcels_id
    and parcel.status in ('received'::public.parcel_status, 'notified'::public.parcel_status)
  for update of parcel;
  if not found then raise exception 'parcel_not_available_for_collection'; end if;
  if v_owner_profiles_id is null then raise exception 'parcel_has_no_owner'; end if;

  if v_profile_id = v_owner_profiles_id then
    v_notification_type := 'parcel_received';
    v_notification_title := 'Parcel received';
    v_notification_intro := 'Your personal Parcel collection code has been refreshed.';
  else
    if not exists (
      select 1
      from public.parcel_shares s
      join public.parcel_share_owners so
        on so.parcel_shares_id = s.parcel_shares_id
       and so.profiles_id = v_owner_profiles_id
      join public.parcel_share_recipients sr
        on sr.parcel_shares_id = s.parcel_shares_id
       and sr.profiles_id = v_profile_id
      join public.unit_memberships m
        on m.profiles_id = v_profile_id
       and m.residential_units_id = v_unit_id
       and m.is_active
      where s.parcels_id = p_parcels_id and s.revoked_at is null
    ) then
      raise exception 'parcel_owner_or_active_delegate_required';
    end if;
    v_notification_type := 'parcel_shared';
    v_notification_title := 'Parcel shared with you';
    v_notification_intro := 'Your personal Delegate collection code has been refreshed.';
  end if;

  return query
  select issued.collection_otp, issued.otp_expires_at
  from app_private.issue_parcel_collection_otp_notification(
    p_parcels_id,
    v_profile_id,
    v_profile_id,
    v_notification_type,
    v_notification_title,
    v_notification_intro
  ) issued;
end;
$function$;

revoke all on function public.resident_generate_parcel_collection_otp(uuid)
  from public, anon;
grant execute on function public.resident_generate_parcel_collection_otp(uuid)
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
  v_share_id uuid;
  v_recipient_name text;
begin
  if v_owner_profiles_id is null or not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;

  select parcel.residential_units_id into v_unit_id
  from public.parcels parcel
  join public.parcel_recipients recipient on recipient.parcels_id = parcel.parcels_id
  where parcel.parcels_id = p_parcels_id
    and recipient.profiles_id = v_owner_profiles_id
    and parcel.status in ('received'::public.parcel_status, 'notified'::public.parcel_status)
  for update of parcel;
  if not found then raise exception 'parcel_owner_required'; end if;
  if p_shared_with_profiles_id = v_owner_profiles_id then
    raise exception 'cannot_share_with_self';
  end if;

  select p.full_name into v_recipient_name
  from public.profiles p
  join public.unit_memberships m on m.profiles_id = p.profiles_id
  where p.profiles_id = p_shared_with_profiles_id
    and p.app_role = 'resident'::public.app_role
    and p.account_status = 'active'::public.account_status
    and m.residential_units_id = v_unit_id
    and m.is_active
  limit 1;
  if v_recipient_name is null then raise exception 'delegate_not_active_in_unit'; end if;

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

comment on function app_private.issue_parcel_collection_otp_notification(uuid, uuid, uuid, text, text, text) is
'Creates/refreshes one Resident-specific hashed collection OTP and places its plaintext only in that Resident''s RLS-protected ParcelNotifications inbox.';

notify pgrst, 'reload schema';
commit;
