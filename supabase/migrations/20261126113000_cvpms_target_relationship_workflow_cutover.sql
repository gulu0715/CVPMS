-- CVPMS 23-entity workflow cutover (Phase 3A).
-- Visitor and parcel workflows now use target entity keys and normalized child
-- relationships. Legacy columns are retained only as nullable historical data.

begin;

create or replace function app_private.current_profile_id()
returns uuid language sql stable security definer set search_path = ''
as $function$
  select p.profiles_id from public.profiles p where p.id = (select auth.uid())
$function$;
revoke all on function app_private.current_profile_id() from public, anon;
grant execute on function app_private.current_profile_id() to authenticated;

create or replace function app_private.is_unit_member(p_unit_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $function$
  select exists (
    select 1
    from public.unit_memberships m
    join public.profiles p on p.profiles_id = m.profiles_id
    where m.residential_units_id = p_unit_id
      and m.profiles_id = (select app_private.current_profile_id())
      and m.is_active
      and p.app_role = 'resident'::public.app_role
      and p.account_status = 'active'::public.account_status
  )
$function$;
revoke all on function app_private.is_unit_member(uuid) from public, anon;
grant execute on function app_private.is_unit_member(uuid) to authenticated;

create or replace function app_private.can_access_parcel(p_parcel_id uuid, p_user_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $function$
  select p_user_id is not null
    and p_user_id = (select auth.uid())
    and exists (
      select 1
      from public.parcels parcel
      join public.profiles viewer
        on viewer.id = p_user_id
       and viewer.app_role = 'resident'::public.app_role
       and viewer.account_status = 'active'::public.account_status
      join public.parcel_recipients owner_link
        on owner_link.parcels_id = parcel.parcels_id
      join public.profiles owner_profile
        on owner_profile.profiles_id = owner_link.profiles_id
      where parcel.parcels_id = p_parcel_id
        and (
          owner_profile.id = p_user_id
          or exists (
            select 1
            from public.parcel_shares share_row
            join public.parcel_share_owners share_owner
              on share_owner.parcel_shares_id = share_row.parcel_shares_id
             and share_owner.profiles_id = owner_profile.profiles_id
            join public.parcel_share_recipients share_recipient
              on share_recipient.parcel_shares_id = share_row.parcel_shares_id
            join public.profiles delegate_profile
              on delegate_profile.profiles_id = share_recipient.profiles_id
             and delegate_profile.id = p_user_id
             and delegate_profile.app_role = 'resident'::public.app_role
             and delegate_profile.account_status = 'active'::public.account_status
            join public.unit_memberships membership
              on membership.profiles_id = delegate_profile.profiles_id
             and membership.residential_units_id = parcel.residential_units_id
             and membership.is_active
            where share_row.parcels_id = parcel.parcels_id
              and share_row.revoked_at is null
          )
        )
    )
$function$;
revoke all on function app_private.can_access_parcel(uuid, uuid) from public, anon, service_role;
grant execute on function app_private.can_access_parcel(uuid, uuid) to authenticated;

-- Retire both legacy-to-child and legacy-to-target-FK synchronization triggers.

-- Old columns remain nullable compatibility fields; new RPCs write the target keys and split entities.
alter table public.unit_memberships alter column unit_id drop not null, alter column user_id drop not null;
alter table public.visitor_pre_approvals alter column unit_id drop not null, alter column created_by drop not null;
alter table public.visitor_passes alter column preapproval_id drop not null;
alter table public.visitor_records
  alter column preapproval_id drop not null, alter column unit_id drop not null,
  alter column checked_in_by drop not null, alter column checked_in_at drop not null;
alter table public.parcels
  alter column unit_id drop not null, alter column received_by drop not null;
alter table public.parcel_collection_credentials
  alter column parcel_id drop not null, alter column authorized_user_id drop not null;
alter table public.parcel_collections
  alter column parcel_id drop not null, alter column collected_by drop not null,
  alter column verified_by drop not null, alter column verified_at drop not null;
alter table public.parcel_notifications
  alter column parcel_id drop not null, alter column recipient_user_id drop not null;
alter table public.parcel_shares
  alter column parcel_id drop not null, alter column owner_user_id_snapshot drop not null,
  alter column shared_with_user_id drop not null;

create unique index if not exists uq_visitor_passes_visitor_pre_approvals_id
  on public.visitor_passes(visitor_pre_approvals_id);
create unique index if not exists uq_parcel_collection_credentials_parcels_profiles
  on public.parcel_collection_credentials(parcels_id, profiles_id);
create unique index if not exists uq_parcel_collections_parcels_id
  on public.parcel_collections(parcels_id);
create index if not exists ix_parcel_notifications_profiles_created
  on public.parcel_notifications(profiles_id, created_at desc);

-- Policies no longer inspect legacy relation columns.
drop policy if exists units_read_member_or_staff on public.residential_units;
create policy units_read_member_or_staff on public.residential_units
for select to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or (select app_private.is_unit_member(residential_units_id))
);

drop policy if exists memberships_read_related on public.unit_memberships;
create policy memberships_read_related on public.unit_memberships
for select to authenticated
using (
  profiles_id = (select app_private.current_profile_id())
  or (select app_private.is_admin())
  or (select app_private.is_guard())
  or (select app_private.is_unit_member(residential_units_id))
);

drop policy if exists preapprovals_read_related on public.visitor_pre_approvals;
create policy preapprovals_read_related on public.visitor_pre_approvals
for select to authenticated
using (
  profiles_id = (select app_private.current_profile_id())
  or (select app_private.is_admin())
  or (select app_private.is_guard())
  or (select app_private.is_unit_member(residential_units_id))
);

drop policy if exists passes_read_staff_or_owner on public.visitor_passes;
create policy passes_read_staff_or_owner on public.visitor_passes
for select to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or exists (
    select 1 from public.visitor_pre_approvals v
    where v.visitor_pre_approvals_id = visitor_passes.visitor_pre_approvals_id
      and v.profiles_id = (select app_private.current_profile_id())
  )
);

drop policy if exists visitor_records_read_staff_or_unit on public.visitor_records;
create policy visitor_records_read_staff_or_unit on public.visitor_records
for select to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or (residential_units_id is not null and (select app_private.is_unit_member(residential_units_id)))
);

drop policy if exists parcels_read_staff_or_unit on public.parcels;
drop policy if exists parcels_read_owner_or_active_share_or_staff on public.parcels;
create policy parcels_read_owner_or_active_share_or_staff on public.parcels
for select to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or ((select app_private.is_active_resident())
      and (select app_private.can_access_parcel(parcels_id, (select auth.uid()))))
);

drop policy if exists collections_read_staff_or_unit on public.parcel_collections;
drop policy if exists collections_read_owner_or_active_share_or_staff on public.parcel_collections;
create policy collections_read_owner_or_active_share_or_staff on public.parcel_collections
for select to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or ((select app_private.is_active_resident())
      and (select app_private.can_access_parcel(parcel_collections.parcels_id, (select auth.uid()))))
);

drop policy if exists parcel_shares_read_related on public.parcel_shares;
create policy parcel_shares_read_related on public.parcel_shares
for select to authenticated
using (
  (select app_private.is_active_resident())
  and (select app_private.can_access_parcel(parcel_shares.parcels_id, (select auth.uid())))
);

drop policy if exists notifications_read_own on public.parcel_notifications;
create policy notifications_read_own on public.parcel_notifications
for select to authenticated
using (profiles_id = (select app_private.current_profile_id()));

drop policy if exists notifications_update_own on public.parcel_notifications;
create policy notifications_update_own on public.parcel_notifications
for update to authenticated
using (profiles_id = (select app_private.current_profile_id()))
with check (profiles_id = (select app_private.current_profile_id()));

-- Visitor creation notification now translates Profile ID to the Auth UUID
-- used by UserNotifications.id; no recipient_user_id alias is read or written.
create or replace function app_private.notify_visitor_preapproval_created()
returns trigger language plpgsql security definer set search_path = ''
as $function$
declare
  v_auth_user_id uuid;
begin
  select p.id into v_auth_user_id
  from public.profiles p where p.profiles_id = new.profiles_id;
  if v_auth_user_id is null then raise exception 'visitor_preapproval_profile_not_found'; end if;

  insert into public.user_notifications(
    id, notification_type, title, message, related_entity_type, related_entity_id
  )
  values (
    v_auth_user_id, 'visitor_pass_created', 'Visitor pass created',
    'Your visitor pass for ' || new.visitor_name ||
      ' has been created. Show the QR code at the security gate before ' ||
      to_char(new.expires_at at time zone 'Asia/Kuala_Lumpur', 'YYYY-MM-DD HH24:MI') || '.',
    'visitor_pre_approval', new.visitor_pre_approvals_id
  );
  return new;
end;
$function$;

-- Visitor PreApproval and VisitorPass RPCs.
drop function if exists public.resident_create_visitor_preapproval(uuid, text, timestamptz, timestamptz, text, text, text);
create function public.resident_create_visitor_preapproval(
  p_residential_units_id uuid, p_visitor_name text, p_expected_at timestamptz,
  p_expires_at timestamptz, p_visitor_phone text default null,
  p_vehicle_no text default null, p_notes text default null
)
returns table(visitor_pre_approvals_id uuid, qr_token text, qr_expires_at timestamptz)
language plpgsql security definer set search_path = ''
as $function$
declare
  v_id uuid;
  v_token text;
  v_profile_id uuid := (select app_private.current_profile_id());
begin
  if v_profile_id is null or not (select app_private.is_active_resident())
     or not (select app_private.is_unit_member(p_residential_units_id)) then
    raise exception 'unit_membership_required';
  end if;
  if not exists (select 1 from public.residential_units
                 where residential_units_id = p_residential_units_id and is_active) then
    raise exception 'unit_not_found_or_inactive';
  end if;
  if nullif(trim(p_visitor_name), '') is null then raise exception 'visitor_name_required'; end if;
  if p_expected_at is null or p_expires_at is null
     or p_expires_at <= now() or p_expires_at <= p_expected_at then
    raise exception 'invalid_expiry';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  insert into public.visitor_pre_approvals as inserted_preapproval(
    residential_units_id, profiles_id, visitor_name, visitor_phone,
    visitor_vehicle_no, expected_at, expires_at, status, notes
  )
  values (
    p_residential_units_id, v_profile_id, trim(p_visitor_name),
    nullif(trim(p_visitor_phone), ''), nullif(trim(p_vehicle_no), ''),
    p_expected_at, p_expires_at, 'approved', nullif(trim(p_notes), '')
  )
  returning inserted_preapproval.visitor_pre_approvals_id into v_id;

  insert into public.visitor_passes(visitor_pre_approvals_id, token_hash, expires_at)
  values (v_id, encode(extensions.digest(v_token, 'sha256'), 'hex'), p_expires_at);

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_profile_id, 'visitor_preapproval_created', 'visitor_pre_approval', v_id::text);
  return query select v_id, v_token, p_expires_at;
end;
$function$;
revoke all on function public.resident_create_visitor_preapproval(uuid, text, timestamptz, timestamptz, text, text, text) from public, anon;
grant execute on function public.resident_create_visitor_preapproval(uuid, text, timestamptz, timestamptz, text, text, text) to authenticated;

drop function if exists public.resident_regenerate_visitor_pass(uuid);
create function public.resident_regenerate_visitor_pass(p_visitor_pre_approvals_id uuid)
returns table(visitor_pre_approvals_id uuid, qr_token text, qr_expires_at timestamptz)
language plpgsql security definer set search_path = ''
as $function$
declare
  v_pre public.visitor_pre_approvals%rowtype;
  v_pass public.visitor_passes%rowtype;
  v_token text;
  v_profile_id uuid := (select app_private.current_profile_id());
begin
  if v_profile_id is null or not (select app_private.is_active_resident()) then raise exception 'active_resident_required'; end if;

  select * into v_pre from public.visitor_pre_approvals
  where visitor_pre_approvals_id = p_visitor_pre_approvals_id and profiles_id = v_profile_id
  for update;
  if not found then raise exception 'preapproval_not_reissuable'; end if;
  if not exists (select 1 from public.residential_units
                 where residential_units_id = v_pre.residential_units_id and is_active) then
    raise exception 'unit_not_found_or_inactive';
  end if;
  if v_pre.status <> 'approved' or v_pre.expires_at <= now() then raise exception 'preapproval_not_reissuable'; end if;

  select vp.* into v_pass from public.visitor_passes vp
  where vp.visitor_pre_approvals_id = p_visitor_pre_approvals_id
  for update;
  if not found or v_pass.used_at is not null or v_pass.expires_at <= now() then raise exception 'pass_not_reissuable'; end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  update public.visitor_passes
  set token_hash = encode(extensions.digest(v_token, 'sha256'), 'hex'),
      expires_at = v_pre.expires_at, created_at = now()
  where visitor_passes_id = v_pass.visitor_passes_id;

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_profile_id, 'visitor_qr_reissued', 'visitor_pre_approval', p_visitor_pre_approvals_id::text);

  insert into public.user_notifications(id, notification_type, title, message, related_entity_type, related_entity_id)
  select p.id, 'visitor_pass_reissued', 'Visitor QR refreshed',
         'A new QR code was issued for ' || v_pre.visitor_name || '. The previous QR code has been invalidated.',
         'visitor_pre_approval', p_visitor_pre_approvals_id
  from public.profiles p where p.profiles_id = v_profile_id;

  return query select p_visitor_pre_approvals_id, v_token, v_pre.expires_at;
end;
$function$;
revoke all on function public.resident_regenerate_visitor_pass(uuid) from public, anon;
grant execute on function public.resident_regenerate_visitor_pass(uuid) to authenticated;

drop function if exists public.resident_cancel_visitor_preapproval(uuid);
create function public.resident_cancel_visitor_preapproval(p_visitor_pre_approvals_id uuid)
returns void language plpgsql security definer set search_path = ''
as $function$
declare v_profile_id uuid := (select app_private.current_profile_id());
begin
  if v_profile_id is null or not (select app_private.is_active_resident()) then raise exception 'active_resident_required'; end if;
  update public.visitor_pre_approvals
  set status = 'cancelled', updated_at = now()
  where visitor_pre_approvals_id = p_visitor_pre_approvals_id
    and profiles_id = v_profile_id and status = 'approved';
  if not found then raise exception 'preapproval_not_found_or_not_cancellable'; end if;
  update public.visitor_passes set used_at = coalesce(used_at, now())
  where visitor_pre_approvals_id = p_visitor_pre_approvals_id;
  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_profile_id, 'visitor_preapproval_cancelled', 'visitor_pre_approval', p_visitor_pre_approvals_id::text);
end;
$function$;
revoke all on function public.resident_cancel_visitor_preapproval(uuid) from public, anon;
grant execute on function public.resident_cancel_visitor_preapproval(uuid) to authenticated;

create or replace function public.guard_validate_visitor_qr(p_qr_token text)
returns uuid language plpgsql security definer set search_path = ''
as $function$
declare
  v_pass public.visitor_passes%rowtype;
  v_pre public.visitor_pre_approvals%rowtype;
  v_record uuid;
  v_guard_profile_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then raise exception 'guard_required'; end if;
  if v_guard_profile_id is null then raise exception 'guard_profile_not_found'; end if;

  select * into v_pass from public.visitor_passes
  where token_hash = encode(extensions.digest(p_qr_token, 'sha256'), 'hex')
  for update;
  if not found or v_pass.used_at is not null or v_pass.expires_at <= now() then raise exception 'qr_invalid_expired_or_used'; end if;

  select * into v_pre from public.visitor_pre_approvals
  where visitor_pre_approvals_id = v_pass.visitor_pre_approvals_id
  for update;
  if not found or v_pre.status <> 'approved' or v_pre.expires_at <= now() then raise exception 'preapproval_not_approved'; end if;
  if not exists (select 1 from public.residential_units
                 where residential_units_id = v_pre.residential_units_id and is_active) then raise exception 'unit_inactive'; end if;

  update public.visitor_passes set used_at = now()
  where visitor_passes_id = v_pass.visitor_passes_id;

  insert into public.visitor_records as inserted_record(
    visitor_pre_approvals_id, residential_units_id, visitor_name, visitor_phone,
    visitor_vehicle_no, entry_method, status, notes
  )
  values (
    v_pre.visitor_pre_approvals_id, v_pre.residential_units_id, v_pre.visitor_name,
    v_pre.visitor_phone, v_pre.visitor_vehicle_no, 'qr', 'checked_in', v_pre.notes
  )
  returning inserted_record.visitor_records_id into v_record;

  insert into public.visitor_record_check_ins(visitor_records_id, profiles_id, checked_in_at)
  values (v_record, v_guard_profile_id, now());

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_guard_profile_id, 'visitor_qr_validated', 'visitor_record', v_record::text);
  return v_record;
end;
$function$;
revoke all on function public.guard_validate_visitor_qr(text) from public, anon;
grant execute on function public.guard_validate_visitor_qr(text) to authenticated;

drop function if exists public.guard_register_walk_in(uuid, text, text, text, text);
create function public.guard_register_walk_in(
  p_residential_units_id uuid, p_visitor_name text, p_visitor_phone text,
  p_vehicle_no text, p_notes text default null
)
returns uuid language plpgsql security definer set search_path = ''
as $function$
declare
  v_id uuid;
  v_guard_profile_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then raise exception 'guard_required'; end if;
  if v_guard_profile_id is null then raise exception 'guard_profile_not_found'; end if;
  if not exists (select 1 from public.residential_units where residential_units_id = p_residential_units_id and is_active) then
    raise exception 'unit_not_found_or_inactive';
  end if;
  if nullif(trim(p_visitor_name), '') is null then raise exception 'visitor_name_required'; end if;

  insert into public.visitor_records as inserted_record(
    residential_units_id, visitor_name, visitor_phone, visitor_vehicle_no, entry_method, status, notes
  )
  values (
    p_residential_units_id, trim(p_visitor_name), nullif(trim(p_visitor_phone), ''),
    nullif(trim(p_vehicle_no), ''), 'walk_in', 'checked_in', nullif(trim(p_notes), '')
  )
  returning inserted_record.visitor_records_id into v_id;

  insert into public.visitor_record_check_ins(visitor_records_id, profiles_id, checked_in_at)
  values (v_id, v_guard_profile_id, now());
  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_guard_profile_id, 'visitor_walk_in_registered', 'visitor_record', v_id::text);
  return v_id;
end;
$function$;
revoke all on function public.guard_register_walk_in(uuid, text, text, text, text) from public, anon;
grant execute on function public.guard_register_walk_in(uuid, text, text, text, text) to authenticated;

drop function if exists public.guard_check_out_visitor(uuid);
create function public.guard_check_out_visitor(p_visitor_records_id uuid)
returns void language plpgsql security definer set search_path = ''
as $function$
declare v_guard_profile_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then raise exception 'guard_required'; end if;
  if v_guard_profile_id is null then raise exception 'guard_profile_not_found'; end if;
  update public.visitor_records set status = 'checked_out'
  where visitor_records_id = p_visitor_records_id and status = 'checked_in';
  if not found then raise exception 'visitor_not_checked_in_or_not_found'; end if;
  insert into public.visitor_record_check_outs(visitor_records_id, profiles_id, checked_out_at)
  values (p_visitor_records_id, v_guard_profile_id, now());
  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_guard_profile_id, 'visitor_checked_out', 'visitor_record', p_visitor_records_id::text);
end;
$function$;
revoke all on function public.guard_check_out_visitor(uuid) from public, anon;
grant execute on function public.guard_check_out_visitor(uuid) to authenticated;

-- Parcel reception and assignment.
drop function if exists public.guard_register_parcel_for_resident(uuid, uuid, text, text);
drop function if exists public.guard_register_parcel_for_resident(uuid, uuid, text, text, text);
drop function if exists public.guard_register_parcel_for_resident(uuid, uuid, text, text, text, text);
create function public.guard_register_parcel_for_resident(
  p_residential_units_id uuid, p_recipient_profiles_id uuid, p_courier_name text,
  p_tracking_reference text, p_description text, p_parcel_label text
)
returns table(parcels_id uuid, collection_otp text, otp_expires_at timestamptz)
language plpgsql security definer set search_path = ''
as $function$
declare
  v_parcels_id uuid;
  v_receiver_profiles_id uuid := (select app_private.current_profile_id());
  v_recipient_name text;
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then raise exception 'guard_required'; end if;
  if v_receiver_profiles_id is null then raise exception 'receiver_profile_not_found'; end if;
  if not exists (select 1 from public.residential_units where residential_units_id = p_residential_units_id and is_active) then
    raise exception 'unit_not_found_or_inactive';
  end if;

  if p_recipient_profiles_id is not null then
    select p.full_name into v_recipient_name
    from public.profiles p
    join public.unit_memberships m on m.profiles_id = p.profiles_id
    where p.profiles_id = p_recipient_profiles_id
      and p.app_role = 'resident'::public.app_role
      and p.account_status = 'active'::public.account_status
      and m.residential_units_id = p_residential_units_id and m.is_active
    limit 1;
    if v_recipient_name is null then raise exception 'recipient_not_active_in_unit'; end if;
  end if;

  insert into public.parcels as inserted_parcel(
    residential_units_id, recipient_name_snapshot, courier_name,
    tracking_reference, description, parcel_label, status, received_at, notified_at
  )
  values (
    p_residential_units_id, coalesce(v_recipient_name, 'Unassigned'),
    nullif(trim(p_courier_name), ''), nullif(trim(p_tracking_reference), ''),
    nullif(trim(p_description), ''), nullif(trim(p_parcel_label), ''),
    case when p_recipient_profiles_id is null then 'received'::public.parcel_status else 'notified'::public.parcel_status end,
    now(), case when p_recipient_profiles_id is null then null else now() end
  )
  returning inserted_parcel.parcels_id into v_parcels_id;

  insert into public.parcel_receivers(parcels_id, profiles_id)
  values (v_parcels_id, v_receiver_profiles_id);

  if p_recipient_profiles_id is not null then
    insert into public.parcel_recipients(parcels_id, profiles_id)
    values (v_parcels_id, p_recipient_profiles_id);
    insert into public.parcel_notifications(parcels_id, profiles_id, notification_type, title, message)
    values (
      v_parcels_id, p_recipient_profiles_id, 'parcel_received', 'Parcel received',
      'A parcel for your Unit has arrived. Open CVPMS to generate your personal collection OTP.'
    );
  end if;

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    v_receiver_profiles_id, 'parcel_registered', 'parcel', v_parcels_id::text,
    jsonb_build_object('residential_units_id', p_residential_units_id, 'recipient_profiles_id', p_recipient_profiles_id)
  );
  return query select v_parcels_id, null::text, null::timestamptz;
end;
$function$;
revoke all on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text, text) from public, anon;
grant execute on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text, text) to authenticated;

drop function if exists public.guard_assign_parcel_owner(uuid, uuid);
create function public.guard_assign_parcel_owner(p_parcels_id uuid, p_recipient_profiles_id uuid)
returns void language plpgsql security definer set search_path = ''
as $function$
declare
  v_parcel public.parcels%rowtype;
  v_recipient public.profiles%rowtype;
  v_guard_profiles_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then raise exception 'guard_required'; end if;
  select * into v_parcel from public.parcels where parcels_id = p_parcels_id for update;
  if not found then raise exception 'parcel_not_found'; end if;
  if v_parcel.status not in ('received'::public.parcel_status, 'notified'::public.parcel_status) then raise exception 'parcel_not_awaiting_collection'; end if;
  if exists (select 1 from public.parcel_recipients r where r.parcels_id = p_parcels_id) then raise exception 'parcel_owner_already_assigned'; end if;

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
      status = 'notified', notified_at = now(), updated_at = now()
  where parcels_id = p_parcels_id;

  insert into public.parcel_notifications(parcels_id, profiles_id, notification_type, title, message)
  values (
    p_parcels_id, p_recipient_profiles_id, 'parcel_received', 'Parcel received',
    'A parcel has been assigned to you. Open CVPMS to generate your personal collection OTP.'
  );
  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_guard_profiles_id, 'parcel_owner_assigned', 'parcel', p_parcels_id::text);
end;
$function$;
revoke all on function public.guard_assign_parcel_owner(uuid, uuid) from public, anon;
grant execute on function public.guard_assign_parcel_owner(uuid, uuid) to authenticated;

-- Owner and explicitly delegated Residents generate independent collection credentials.
drop function if exists public.resident_generate_parcel_collection_otp(uuid);
create function public.resident_generate_parcel_collection_otp(p_parcels_id uuid)
returns table(collection_otp text, otp_expires_at timestamptz)
language plpgsql security definer set search_path = ''
as $function$
declare
  v_profile_id uuid := (select app_private.current_profile_id());
  v_unit_id uuid;
  v_owner_profiles_id uuid;
  v_otp text;
  v_exp timestamptz := now() + interval '15 minutes';
  v_rand bytea;
  v_num bigint;
begin
  if v_profile_id is null or not (select app_private.is_active_resident()) then raise exception 'active_resident_required'; end if;

  select parcel.residential_units_id, recipient.profiles_id
  into v_unit_id, v_owner_profiles_id
  from public.parcels parcel
  left join public.parcel_recipients recipient on recipient.parcels_id = parcel.parcels_id
  where parcel.parcels_id = p_parcels_id
    and parcel.status in ('received'::public.parcel_status, 'notified'::public.parcel_status)
  for update of parcel;
  if not found then raise exception 'parcel_not_available_for_collection'; end if;
  if v_owner_profiles_id is null then raise exception 'parcel_has_no_owner'; end if;

  if v_profile_id <> v_owner_profiles_id and not exists (
    select 1
    from public.parcel_shares s
    join public.parcel_share_owners so on so.parcel_shares_id = s.parcel_shares_id and so.profiles_id = v_owner_profiles_id
    join public.parcel_share_recipients sr on sr.parcel_shares_id = s.parcel_shares_id and sr.profiles_id = v_profile_id
    join public.unit_memberships m on m.profiles_id = v_profile_id and m.residential_units_id = v_unit_id and m.is_active
    where s.parcels_id = p_parcels_id and s.revoked_at is null
  ) then raise exception 'parcel_owner_or_active_delegate_required'; end if;

  v_rand := extensions.gen_random_bytes(4);
  v_num := get_byte(v_rand, 0)::bigint * 16777216
         + get_byte(v_rand, 1)::bigint * 65536
         + get_byte(v_rand, 2)::bigint * 256
         + get_byte(v_rand, 3)::bigint;
  v_otp := lpad((100000 + (v_num % 900000))::text, 6, '0');

  insert into public.parcel_collection_credentials(
    parcels_id, profiles_id, otp_hash, expires_at, failed_attempts, locked_until, used_at, revoked_at
  )
  values (
    p_parcels_id, v_profile_id, extensions.crypt(v_otp, extensions.gen_salt('bf')),
    v_exp, 0, null, null, null
  )
  on conflict (parcels_id, profiles_id) do update
    set otp_hash = excluded.otp_hash, expires_at = excluded.expires_at,
        failed_attempts = 0, locked_until = null, used_at = null, revoked_at = null;

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_profile_id, 'parcel_collection_otp_generated', 'parcel', p_parcels_id::text);
  return query select v_otp, v_exp;
end;
$function$;
revoke all on function public.resident_generate_parcel_collection_otp(uuid) from public, anon;
grant execute on function public.resident_generate_parcel_collection_otp(uuid) to authenticated;

drop function if exists public.guard_list_parcel_collectors(uuid);
create function public.guard_list_parcel_collectors(p_parcels_id uuid)
returns table(profiles_id uuid, full_name text, authorization_type text)
language plpgsql security definer set search_path = '' stable
as $function$
declare
  v_unit_id uuid;
  v_owner_profiles_id uuid;
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then raise exception 'guard_required'; end if;
  select parcel.residential_units_id, recipient.profiles_id
  into v_unit_id, v_owner_profiles_id
  from public.parcels parcel
  left join public.parcel_recipients recipient on recipient.parcels_id = parcel.parcels_id
  where parcel.parcels_id = p_parcels_id
    and parcel.status in ('received'::public.parcel_status, 'notified'::public.parcel_status);
  if not found then raise exception 'parcel_not_awaiting_collection'; end if;
  if v_owner_profiles_id is null then raise exception 'parcel_has_no_owner'; end if;

  return query
  select p.profiles_id, p.full_name, 'owner'::text
  from public.profiles p
  where p.profiles_id = v_owner_profiles_id and p.app_role = 'resident' and p.account_status = 'active';

  return query
  select delegate_profile.profiles_id, delegate_profile.full_name, 'delegate'::text
  from public.parcel_shares s
  join public.parcel_share_owners so on so.parcel_shares_id = s.parcel_shares_id and so.profiles_id = v_owner_profiles_id
  join public.parcel_share_recipients sr on sr.parcel_shares_id = s.parcel_shares_id
  join public.profiles delegate_profile on delegate_profile.profiles_id = sr.profiles_id
    and delegate_profile.app_role = 'resident' and delegate_profile.account_status = 'active'
  join public.unit_memberships m on m.profiles_id = delegate_profile.profiles_id
    and m.residential_units_id = v_unit_id and m.is_active
  where s.parcels_id = p_parcels_id and s.revoked_at is null;
end;
$function$;
revoke all on function public.guard_list_parcel_collectors(uuid) from public, anon;
grant execute on function public.guard_list_parcel_collectors(uuid) to authenticated;

drop function if exists public.guard_verify_parcel_collection_otp(uuid, uuid, text);
create function public.guard_verify_parcel_collection_otp(
  p_parcels_id uuid, p_collector_profiles_id uuid, p_otp text
)
returns uuid language plpgsql security definer set search_path = ''
as $function$
declare
  v_cred public.parcel_collection_credentials%rowtype;
  v_parcel public.parcels%rowtype;
  v_owner_profiles_id uuid;
  v_collection_id uuid;
  v_guard_profiles_id uuid := (select app_private.current_profile_id());
  v_next_attempt integer;
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then raise exception 'guard_required'; end if;
  if v_guard_profiles_id is null then raise exception 'guard_profile_not_found'; end if;

  select * into v_parcel from public.parcels where parcels_id = p_parcels_id for update;
  if not found then raise exception 'parcel_not_found'; end if;
  if v_parcel.status = 'collected'::public.parcel_status then raise exception 'parcel_already_collected'; end if;
  select profiles_id into v_owner_profiles_id from public.parcel_recipients where parcels_id = p_parcels_id;
  if v_owner_profiles_id is null then raise exception 'parcel_has_no_owner'; end if;

  select * into v_cred from public.parcel_collection_credentials
  where parcels_id = p_parcels_id and profiles_id = p_collector_profiles_id for update;
  if not found then raise exception 'credential_not_found'; end if;
  if v_cred.revoked_at is not null then raise exception 'credential_revoked'; end if;
  if v_cred.used_at is not null then raise exception 'otp_already_used'; end if;
  if v_cred.expires_at <= now() then raise exception 'otp_expired'; end if;
  if v_cred.locked_until is not null and v_cred.locked_until > now() then raise exception 'otp_temporarily_locked'; end if;

  if not exists (
    select 1 from public.profiles p
    where p.profiles_id = p_collector_profiles_id
      and p.app_role = 'resident' and p.account_status = 'active'
  ) then raise exception 'collector_account_not_active'; end if;

  if p_collector_profiles_id <> v_owner_profiles_id and not exists (
    select 1
    from public.parcel_shares s
    join public.parcel_share_owners so on so.parcel_shares_id = s.parcel_shares_id and so.profiles_id = v_owner_profiles_id
    join public.parcel_share_recipients sr on sr.parcel_shares_id = s.parcel_shares_id and sr.profiles_id = p_collector_profiles_id
    join public.unit_memberships m on m.profiles_id = p_collector_profiles_id
      and m.residential_units_id = v_parcel.residential_units_id and m.is_active
    where s.parcels_id = p_parcels_id and s.revoked_at is null
  ) then raise exception 'collector_not_owner_or_active_delegate'; end if;

  if p_otp is null or p_otp !~ '^[0-9]{6}$'
     or extensions.crypt(p_otp, v_cred.otp_hash) <> v_cred.otp_hash then
    v_next_attempt := case when v_cred.locked_until is not null and v_cred.locked_until <= now()
      then 1 else least(v_cred.failed_attempts + 1, 5) end;
    update public.parcel_collection_credentials
    set failed_attempts = v_next_attempt,
        locked_until = case when v_next_attempt >= 5 then now() + interval '15 minutes' else null end
    where parcel_collection_credentials_id = v_cred.parcel_collection_credentials_id;
    return null;
  end if;

  update public.parcel_collection_credentials set used_at = now()
  where parcel_collection_credentials_id = v_cred.parcel_collection_credentials_id;
  update public.parcel_collection_credentials set revoked_at = now()
  where parcels_id = p_parcels_id
    and parcel_collection_credentials_id <> v_cred.parcel_collection_credentials_id
    and used_at is null and revoked_at is null;
  update public.parcels set status = 'collected'::public.parcel_status, updated_at = now()
  where parcels_id = p_parcels_id;

  insert into public.parcel_collections as inserted_collection(parcels_id)
  values (p_parcels_id) returning inserted_collection.parcel_collections_id into v_collection_id;
  insert into public.parcel_collection_collectors(parcel_collections_id, profiles_id)
  values (v_collection_id, p_collector_profiles_id);
  insert into public.parcel_collection_verifiers(parcel_collections_id, profiles_id, verified_at)
  values (v_collection_id, v_guard_profiles_id, now());

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    v_guard_profiles_id, 'parcel_collected_by_authorized_resident', 'parcel', p_parcels_id::text,
    jsonb_build_object('collector_profiles_id', p_collector_profiles_id)
  );
  return v_collection_id;
end;
$function$;
revoke all on function public.guard_verify_parcel_collection_otp(uuid, uuid, text) from public, anon;
grant execute on function public.guard_verify_parcel_collection_otp(uuid, uuid, text) to authenticated;

drop function if exists public.resident_share_parcel(uuid, uuid);
create function public.resident_share_parcel(p_parcels_id uuid, p_shared_with_profiles_id uuid)
returns table(share_id uuid)
language plpgsql security definer set search_path = ''
as $function$
declare
  v_owner_profiles_id uuid := (select app_private.current_profile_id());
  v_unit_id uuid;
  v_share_id uuid;
  v_recipient_name text;
begin
  if v_owner_profiles_id is null or not (select app_private.is_active_resident()) then raise exception 'active_resident_required'; end if;

  select parcel.residential_units_id into v_unit_id
  from public.parcels parcel
  join public.parcel_recipients recipient on recipient.parcels_id = parcel.parcels_id
  where parcel.parcels_id = p_parcels_id and recipient.profiles_id = v_owner_profiles_id
    and parcel.status in ('received'::public.parcel_status, 'notified'::public.parcel_status)
  for update of parcel;
  if not found then raise exception 'parcel_owner_required'; end if;
  if p_shared_with_profiles_id = v_owner_profiles_id then raise exception 'cannot_share_with_self'; end if;

  select p.full_name into v_recipient_name
  from public.profiles p
  join public.unit_memberships m on m.profiles_id = p.profiles_id
  where p.profiles_id = p_shared_with_profiles_id
    and p.app_role = 'resident' and p.account_status = 'active'
    and m.residential_units_id = v_unit_id and m.is_active
  limit 1;
  if v_recipient_name is null then raise exception 'delegate_not_active_in_unit'; end if;

  if exists (
    select 1
    from public.parcel_shares s
    join public.parcel_share_owners so on so.parcel_shares_id = s.parcel_shares_id
    join public.parcel_share_recipients sr on sr.parcel_shares_id = s.parcel_shares_id
    where s.parcels_id = p_parcels_id and s.revoked_at is null
      and so.profiles_id = v_owner_profiles_id and sr.profiles_id = p_shared_with_profiles_id
  ) then raise exception 'parcel_already_shared_with_delegate'; end if;

  insert into public.parcel_shares as inserted_share(parcels_id, created_at)
  values (p_parcels_id, now()) returning inserted_share.parcel_shares_id into v_share_id;
  insert into public.parcel_share_owners(parcel_shares_id, profiles_id)
  values (v_share_id, v_owner_profiles_id);
  insert into public.parcel_share_recipients(parcel_shares_id, profiles_id)
  values (v_share_id, p_shared_with_profiles_id);
  insert into public.parcel_notifications(parcels_id, profiles_id, notification_type, title, message)
  values (
    p_parcels_id, p_shared_with_profiles_id, 'parcel_shared', 'Parcel shared with you',
    'A household member shared a parcel with you. Generate your own collection OTP if you will collect it.'
  );
  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    v_owner_profiles_id, 'parcel_shared', 'parcel_share', v_share_id::text,
    jsonb_build_object('parcels_id', p_parcels_id, 'shared_with_profiles_id', p_shared_with_profiles_id)
  );
  return query select v_share_id;
end;
$function$;
revoke all on function public.resident_share_parcel(uuid, uuid) from public, anon;
grant execute on function public.resident_share_parcel(uuid, uuid) to authenticated;

drop function if exists public.resident_revoke_parcel_share(uuid);
create function public.resident_revoke_parcel_share(p_parcel_shares_id uuid)
returns void language plpgsql security definer set search_path = ''
as $function$
declare
  v_owner_profiles_id uuid := (select app_private.current_profile_id());
  v_parcels_id uuid;
  v_delegate_profiles_id uuid;
begin
  if v_owner_profiles_id is null or not (select app_private.is_active_resident()) then raise exception 'active_resident_required'; end if;

  select s.parcels_id, recipient.profiles_id
  into v_parcels_id, v_delegate_profiles_id
  from public.parcel_shares s
  join public.parcel_share_owners owner_link on owner_link.parcel_shares_id = s.parcel_shares_id
  join public.parcel_share_recipients recipient on recipient.parcel_shares_id = s.parcel_shares_id
  where s.parcel_shares_id = p_parcel_shares_id
    and owner_link.profiles_id = v_owner_profiles_id and s.revoked_at is null
  for update of s;
  if not found then raise exception 'active_share_not_found'; end if;

  update public.parcel_shares set revoked_at = now()
  where parcel_shares_id = p_parcel_shares_id;
  update public.parcel_collection_credentials set revoked_at = now()
  where parcels_id = v_parcels_id and profiles_id = v_delegate_profiles_id
    and used_at is null and revoked_at is null;

  insert into public.parcel_notifications(parcels_id, profiles_id, notification_type, title, message)
  values (
    v_parcels_id, v_delegate_profiles_id, 'parcel_share_revoked', 'Parcel access revoked',
    'The parcel Owner removed your access. You can no longer view or collect this parcel.'
  );
  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    v_owner_profiles_id, 'parcel_share_revoked', 'parcel_share', p_parcel_shares_id::text,
    jsonb_build_object('parcels_id', v_parcels_id, 'delegate_profiles_id', v_delegate_profiles_id)
  );
end;
$function$;
revoke all on function public.resident_revoke_parcel_share(uuid) from public, anon;
grant execute on function public.resident_revoke_parcel_share(uuid) to authenticated;

drop function if exists public.resident_list_parcel_shares(uuid);
create function public.resident_list_parcel_shares(p_parcels_id uuid)
returns table(share_id uuid, shared_with_profiles_id uuid, display_name text, status text, created_at timestamptz)
language plpgsql security definer set search_path = '' stable
as $function$
declare v_owner_profiles_id uuid := (select app_private.current_profile_id());
begin
  if v_owner_profiles_id is null or not (select app_private.is_active_resident()) then raise exception 'active_resident_required'; end if;
  if not exists (
    select 1 from public.parcel_recipients
    where parcels_id = p_parcels_id and profiles_id = v_owner_profiles_id
  ) then raise exception 'parcel_owner_required'; end if;

  return query
  select s.parcel_shares_id, recipient.profiles_id, p.full_name,
         case when s.revoked_at is null then 'active' else 'revoked' end,
         s.created_at
  from public.parcel_shares s
  join public.parcel_share_owners owner_link on owner_link.parcel_shares_id = s.parcel_shares_id
  join public.parcel_share_recipients recipient on recipient.parcel_shares_id = s.parcel_shares_id
  join public.profiles p on p.profiles_id = recipient.profiles_id
  where s.parcels_id = p_parcels_id and owner_link.profiles_id = v_owner_profiles_id
  order by s.created_at desc;
end;
$function$;
revoke all on function public.resident_list_parcel_shares(uuid) from public, anon;
grant execute on function public.resident_list_parcel_shares(uuid) to authenticated;

drop function if exists public.guard_list_unit_residents(uuid);
create function public.guard_list_unit_residents(p_residential_units_id uuid)
returns table(profiles_id uuid, full_name text, authorization_type text)
language plpgsql security definer set search_path = '' stable
as $function$
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then raise exception 'staff_required'; end if;
  if not exists (select 1 from public.residential_units
                 where residential_units_id = p_residential_units_id and is_active) then
    raise exception 'unit_not_found_or_inactive';
  end if;
  return query
  select p.profiles_id, p.full_name, 'Resident'::text
  from public.unit_memberships m
  join public.profiles p on p.profiles_id = m.profiles_id
  where m.residential_units_id = p_residential_units_id and m.is_active
    and p.app_role = 'resident' and p.account_status = 'active'
  order by p.full_name;
end;
$function$;
revoke all on function public.guard_list_unit_residents(uuid) from public, anon;
grant execute on function public.guard_list_unit_residents(uuid) to authenticated;

create or replace function public.resident_get_household_overview()
returns jsonb language plpgsql security definer set search_path = '' stable
as $function$
declare
  v_profile_id uuid := (select app_private.current_profile_id());
  v_auth_id uuid := (select auth.uid());
  v_units jsonb;
  v_members jsonb;
begin
  if v_profile_id is null or not (select app_private.is_active_resident()) then raise exception 'active_resident_required'; end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', u.residential_units_id, 'residential_units_id', u.residential_units_id,
    'block_name', u.block_name, 'unit_number', u.unit_number, 'floor_label', u.floor_label,
    'unit_code', concat_ws('-', u.block_name, u.floor_label, u.unit_number), 'is_active', u.is_active
  ) order by u.block_name, u.floor_label, u.unit_number), '[]'::jsonb)
  into v_units
  from public.unit_memberships m
  join public.residential_units u on u.residential_units_id = m.residential_units_id
  where m.profiles_id = v_profile_id and m.is_active;

  select coalesce(jsonb_agg(jsonb_build_object(
    'user_id', p.id, 'profiles_id', p.profiles_id,
    'unit_id', m.residential_units_id, 'residential_units_id', m.residential_units_id,
    'display_name', p.full_name, 'full_name', p.full_name
  ) order by p.full_name), '[]'::jsonb)
  into v_members
  from public.unit_memberships mine
  join public.unit_memberships m on m.residential_units_id = mine.residential_units_id and m.is_active
  join public.profiles p on p.profiles_id = m.profiles_id
  where mine.profiles_id = v_profile_id and mine.is_active
    and m.profiles_id <> v_profile_id
    and p.app_role = 'resident' and p.account_status = 'active';

  return jsonb_build_object(
    'user_id', v_auth_id, 'profiles_id', v_profile_id,
    'units', v_units, 'members', v_members, 'invitations', '[]'::jsonb
  );
end;
$function$;
revoke all on function public.resident_get_household_overview() from public, anon;
grant execute on function public.resident_get_household_overview() to authenticated;


drop function if exists public.admin_update_unit(uuid, text, text, text, boolean);
create function public.admin_update_unit(
  p_residential_units_id uuid,
  p_block_name text,
  p_unit_number text,
  p_floor_label text,
  p_is_active boolean
)
returns void language plpgsql security definer set search_path = ''
as $function$
declare
  v_was_active boolean;
  v_cancelled integer := 0;
  v_admin_profiles_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_admin()) then raise exception 'admin_required'; end if;
  select is_active into v_was_active
  from public.residential_units
  where residential_units_id = p_residential_units_id for update;
  if not found then raise exception 'unit_not_found'; end if;

  update public.residential_units
  set block_name = trim(p_block_name), unit_number = trim(p_unit_number),
      floor_label = nullif(trim(p_floor_label), ''), is_active = p_is_active, updated_at = now()
  where residential_units_id = p_residential_units_id;

  if v_was_active and not p_is_active then
    update public.visitor_pre_approvals
    set status = 'cancelled', updated_at = now()
    where residential_units_id = p_residential_units_id
      and status in ('pending'::public.preapproval_status, 'approved'::public.preapproval_status);
    get diagnostics v_cancelled = row_count;
  end if;

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    v_admin_profiles_id, 'unit_updated', 'residential_unit', p_residential_units_id::text,
    jsonb_build_object('is_active', p_is_active, 'cancelled_preapprovals', v_cancelled)
  );
end;
$function$;
revoke all on function public.admin_update_unit(uuid, text, text, text, boolean) from public, anon;
grant execute on function public.admin_update_unit(uuid, text, text, text, boolean) to authenticated;

drop function if exists public.admin_remove_resident_from_unit(uuid, uuid);
create function public.admin_remove_resident_from_unit(p_profiles_id uuid, p_residential_units_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare
  v_role public.app_role;
  v_unit_active boolean;
  v_share record;
  v_other_profiles_id uuid;
  v_new_key text;
  v_revoked_shares integer := 0;
  v_revoked_credentials integer := 0;
  v_unassigned_parcels integer := 0;
  v_admin_profiles_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_admin()) then raise exception 'admin_required'; end if;

  select app_role into v_role from public.profiles
  where profiles_id = p_profiles_id for update;
  if not found then raise exception 'resident_profile_not_found'; end if;
  if v_role <> 'resident'::public.app_role then raise exception 'resident_account_required'; end if;

  select is_active into v_unit_active from public.residential_units
  where residential_units_id = p_residential_units_id for update;
  if not found then raise exception 'unit_not_found'; end if;

  perform 1 from public.unit_memberships
  where profiles_id = p_profiles_id and residential_units_id = p_residential_units_id and is_active
  for update;
  if not found then raise exception 'active_unit_membership_not_found'; end if;

  perform 1 from public.parcels p
  where p.residential_units_id = p_residential_units_id
    and (
      exists (select 1 from public.parcel_recipients r where r.parcels_id = p.parcels_id and r.profiles_id = p_profiles_id)
      or exists (
        select 1 from public.parcel_shares s
        join public.parcel_share_owners o on o.parcel_shares_id = s.parcel_shares_id
        join public.parcel_share_recipients d on d.parcel_shares_id = s.parcel_shares_id
        where s.parcels_id = p.parcels_id and s.revoked_at is null
          and (o.profiles_id = p_profiles_id or d.profiles_id = p_profiles_id)
      )
      or exists (
        select 1 from public.parcel_collection_credentials c
        where c.parcels_id = p.parcels_id
          and c.profiles_id = p_profiles_id
          and c.used_at is null and c.revoked_at is null
      )
    )
  order by p.parcels_id for update;

  for v_share in
    select s.parcel_shares_id, s.parcels_id,
           o.profiles_id as owner_profiles_id, d.profiles_id as delegate_profiles_id
    from public.parcel_shares s
    join public.parcels p on p.parcels_id = s.parcels_id
    join public.parcel_share_owners o on o.parcel_shares_id = s.parcel_shares_id
    join public.parcel_share_recipients d on d.parcel_shares_id = s.parcel_shares_id
    where p.residential_units_id = p_residential_units_id and s.revoked_at is null
      and (o.profiles_id = p_profiles_id or d.profiles_id = p_profiles_id)
    order by s.parcel_shares_id for update of s
  loop
    update public.parcel_shares set revoked_at = now()
    where parcel_shares_id = v_share.parcel_shares_id;
    v_other_profiles_id := case when v_share.owner_profiles_id = p_profiles_id
      then v_share.delegate_profiles_id else v_share.owner_profiles_id end;
    insert into public.parcel_notifications(
      parcels_id, profiles_id, notification_type, title, message
    ) values (
      v_share.parcels_id, v_other_profiles_id, 'parcel_share_revoked',
      'Parcel sharing ended',
      'Parcel access changed because a Resident Unit membership changed. Open CVPMS to review your parcel access.'
    );
    v_revoked_shares := v_revoked_shares + 1;
  end loop;

  update public.parcel_collection_credentials c
  set revoked_at = now()
  where c.revoked_at is null and c.used_at is null
    and c.parcels_id in (
      select p.parcels_id from public.parcels p
      where p.residential_units_id = p_residential_units_id
        and (
          c.profiles_id = p_profiles_id
          or exists (select 1 from public.parcel_recipients r
            where r.parcels_id = p.parcels_id and r.profiles_id = p_profiles_id)
        )
    );
  get diagnostics v_revoked_credentials = row_count;

  delete from public.parcel_recipients r
  using public.parcels p
  where r.parcels_id = p.parcels_id and r.profiles_id = p_profiles_id
    and p.residential_units_id = p_residential_units_id
    and p.status in ('received'::public.parcel_status, 'notified'::public.parcel_status);
  get diagnostics v_unassigned_parcels = row_count;

  update public.parcels p
  set status = 'received'::public.parcel_status, notified_at = null, updated_at = now()
  where p.residential_units_id = p_residential_units_id
    and p.status in ('received'::public.parcel_status, 'notified'::public.parcel_status)
    and not exists (select 1 from public.parcel_recipients r where r.parcels_id = p.parcels_id);

  update public.unit_memberships
  set is_active = false
  where profiles_id = p_profiles_id and residential_units_id = p_residential_units_id and is_active;
  if not found then raise exception 'active_unit_membership_not_found'; end if;

  if v_unit_active then
    v_new_key := public.admin_rotate_unit_access_key(p_residential_units_id);
  else
    update app_private.registration_access_keys
    set is_active = false
    where residential_units_id = p_residential_units_id and is_active;
    v_new_key := null;
  end if;

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    v_admin_profiles_id, 'resident_removed_from_unit', 'unit_membership', p_profiles_id::text,
    jsonb_build_object(
      'residential_units_id', p_residential_units_id, 'profiles_id', p_profiles_id,
      'unassigned_parcels', v_unassigned_parcels, 'revoked_shares', v_revoked_shares,
      'revoked_credentials', v_revoked_credentials, 'unit_key_rotated', v_new_key is not null,
      'unit_key_revoked', not v_unit_active
    )
  );
  return jsonb_build_object(
    'unit_access_key', v_new_key, 'unit_key_revoked', not v_unit_active,
    'unassigned_parcels', v_unassigned_parcels, 'revoked_shares', v_revoked_shares,
    'revoked_credentials', v_revoked_credentials, 'membership_status', 'inactive'
  );
end;
$function$;
revoke all on function public.admin_remove_resident_from_unit(uuid, uuid) from public, anon;
grant execute on function public.admin_remove_resident_from_unit(uuid, uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
