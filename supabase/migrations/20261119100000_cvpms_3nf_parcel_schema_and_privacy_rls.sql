-- CVPMS normalized parcel schema (3NF) and privacy-first RLS hardening.
-- This migration is additive/reversible where possible. It preserves historical
-- identity snapshots and refuses to discard collection facts unless the canonical
-- parcel_collections record matches the legacy duplicate exactly.

begin;

-- ---------------------------------------------------------------------------
-- 1. Remove policies / indexes that depend on the legacy duplicate columns.
-- ---------------------------------------------------------------------------

drop policy if exists parcels_read_owner_or_active_share_or_staff on public.parcels;
drop policy if exists collections_read_owner_or_active_share_or_staff on public.parcel_collections;
drop policy if exists parcel_shares_read_related on public.parcel_shares;
drop policy if exists parcel_shares_owner_insert on public.parcel_shares;
drop policy if exists parcel_shares_owner_update on public.parcel_shares;
drop policy if exists notifications_read_own on public.parcel_notifications;
drop policy if exists notifications_update_own on public.parcel_notifications;

drop index if exists public.parcel_shares_active_grantee_idx;

-- ---------------------------------------------------------------------------
-- 2. Normalize duplicate parcel/share/credential attributes.
-- ---------------------------------------------------------------------------

-- A Resident's display name is a time-of-assignment snapshot, not a second
-- live copy of profiles.full_name. Preserve existing values for historical rows.
alter table public.parcels
  rename column recipient_name to recipient_name_snapshot;
alter table public.parcels
  alter column recipient_name_snapshot drop not null;

comment on column public.parcels.recipient_name_snapshot is
  'Historical display-name snapshot captured when staff assigned the parcel. Not used for authorization; recipient_user_id is canonical.';

-- Collection facts live only in parcel_collections. Abort rather than lose or
-- silently reconcile any legacy row whose duplicated values disagree.
do $preflight$
declare
  v_inconsistent bigint;
begin
  select count(*) into v_inconsistent
  from public.parcels p
  left join public.parcel_collections c on c.parcel_id = p.id
  where p.status = 'collected'::public.parcel_status
    and (
      c.parcel_id is null
      or p.collected_by is distinct from c.collected_by
      or p.collected_at is distinct from c.verified_at
    );

  if v_inconsistent > 0 then
    raise exception
      'CVPMS 3NF migration stopped: % collected parcel(s) have no matching canonical parcel_collections record. Reconcile those records before retrying.',
      v_inconsistent;
  end if;

  select count(*) into v_inconsistent
  from public.parcel_collections c
  join public.parcels p on p.id = c.parcel_id
  where p.status <> 'collected'::public.parcel_status;

  if v_inconsistent > 0 then
    raise exception
      'CVPMS 3NF migration stopped: % parcel_collections row(s) belong to parcels not marked collected. Reconcile the lifecycle state before retrying.',
      v_inconsistent;
  end if;
end;
$preflight$;

alter table public.parcels
  drop column collected_by,
  drop column collected_at;

comment on table public.parcel_collections is
  'Canonical successful collection event: actual Resident collector, verifying staff member, and verification timestamp. One row per collected parcel.';

-- Share rows are historical grants. The Owner at the time of sharing is a
-- meaningful snapshot because a parcel can later return to the staff queue
-- and be assigned to a different Resident.
alter table public.parcel_shares
  rename column owner_user_id to owner_user_id_snapshot;

alter table public.parcel_shares
  drop constraint if exists parcel_shares_unique_grantee;

-- revoked_at is the sole lifecycle source: NULL = active, non-NULL = revoked.
-- Backfill from the old status before dropping it.
update public.parcel_shares
set revoked_at = case
  when status = 'active' then null
  when status = 'revoked' then coalesce(revoked_at, created_at, now())
  else coalesce(revoked_at, now())
end;

alter table public.parcel_shares
  drop column status;

create unique index if not exists parcel_shares_one_active_grantee_idx
  on public.parcel_shares(parcel_id, shared_with_user_id)
  where revoked_at is null;

create index if not exists parcel_shares_owner_history_idx
  on public.parcel_shares(owner_user_id_snapshot, parcel_id, created_at desc);

create index if not exists parcel_shares_active_grantee_idx
  on public.parcel_shares(shared_with_user_id, parcel_id)
  where revoked_at is null;

-- Full (non-partial) indexes also support FK checks/deletes for historical rows.
create index if not exists parcel_shares_parcel_history_idx
  on public.parcel_shares(parcel_id, created_at desc);
create index if not exists parcel_shares_shared_with_history_idx
  on public.parcel_shares(shared_with_user_id, parcel_id);
create index if not exists parcel_collection_credentials_authorized_user_idx
  on public.parcel_collection_credentials(authorized_user_id);
create index if not exists registration_access_keys_unit_id_idx
  on app_private.registration_access_keys(unit_id);

comment on column public.parcel_shares.owner_user_id_snapshot is
  'Immutable historical Owner identity at the time this access grant was created. Current authorization additionally requires matching parcels.recipient_user_id.';
comment on column public.parcel_shares.revoked_at is
  'Canonical share state: NULL means active; non-NULL records revocation time.';

-- An OTP belongs to exactly one authorized Resident. Whether that Resident is
-- currently the Owner or a Delegate is derived from parcel ownership + active
-- share + active Unit membership at generation and verification time.
alter table public.parcel_collection_credentials
  drop column credential_type,
  drop column created_by;

comment on table public.parcel_collection_credentials is
  'Hashed one-time OTP per (parcel, authorized Resident). Authorization is re-evaluated against current ownership/share/membership; no duplicated role or creator columns.';

-- ---------------------------------------------------------------------------
-- 3. Centralized, non-exposed authorization predicate for parcel access.
-- ---------------------------------------------------------------------------

create or replace function app_private.can_access_parcel(
  p_parcel_id uuid,
  p_user_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select
    p_user_id is not null
    and exists (
      select 1
      from public.profiles viewer
      join public.parcels parcel
        on parcel.id = p_parcel_id
      where viewer.id = p_user_id
        and viewer.app_role = 'resident'::public.app_role
        and viewer.account_status = 'active'::public.account_status
        and parcel.recipient_user_id is not null
        and (
          parcel.recipient_user_id = p_user_id
          or exists (
            select 1
            from public.parcel_shares share_row
            join public.unit_memberships membership
              on membership.user_id = p_user_id
             and membership.unit_id = parcel.unit_id
             and membership.is_active
            where share_row.parcel_id = parcel.id
              and share_row.owner_user_id_snapshot = parcel.recipient_user_id
              and share_row.shared_with_user_id = p_user_id
              and share_row.revoked_at is null
          )
        )
    );
$function$;

revoke all on function app_private.can_access_parcel(uuid, uuid) from public, anon, authenticated;
grant execute on function app_private.can_access_parcel(uuid, uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. Rebuild row-level policies around Owner / active Delegate / staff.
-- ---------------------------------------------------------------------------

alter table public.parcels enable row level security;
alter table public.parcel_collections enable row level security;
alter table public.parcel_shares enable row level security;
alter table public.parcel_collection_credentials enable row level security;
alter table public.parcel_notifications enable row level security;

create policy parcels_read_owner_or_active_share_or_staff
on public.parcels
for select
to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or (
    (select app_private.is_active_resident())
    and (select app_private.can_access_parcel(parcels.id, (select auth.uid())))
  )
);

create policy collections_read_owner_or_active_share_or_staff
on public.parcel_collections
for select
to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or (
    (select app_private.is_active_resident())
    and (select app_private.can_access_parcel(parcel_collections.parcel_id, (select auth.uid())))
  )
);

-- Owners can inspect their own historical share rows. Delegates can inspect
-- only their currently active grant, while they remain active Unit members.
create policy parcel_shares_read_related
on public.parcel_shares
for select
to authenticated
using (
  (select app_private.is_active_resident())
  and (
    owner_user_id_snapshot = (select auth.uid())
    or (
      revoked_at is null
      and shared_with_user_id = (select auth.uid())
      and (select app_private.can_access_parcel(parcel_shares.parcel_id, (select auth.uid())))
    )
  )
);

-- Credential hashes are never directly queryable or writable by app clients.
drop policy if exists parcel_collection_credentials_deny_direct_access
  on public.parcel_collection_credentials;
create policy parcel_collection_credentials_deny_direct_access
on public.parcel_collection_credentials
for all
to authenticated
using (false)
with check (false);

-- Notifications are private to the named recipient. Admin/Guard privileges
-- never override this inbox boundary; the client may change only read_at.
create policy notifications_read_own
on public.parcel_notifications
for select
to authenticated
using (recipient_user_id = (select auth.uid()));

create policy notifications_update_own
on public.parcel_notifications
for update
to authenticated
using (recipient_user_id = (select auth.uid()))
with check (recipient_user_id = (select auth.uid()));

revoke all on table public.parcels, public.parcel_collections, public.parcel_shares
  from public, anon, authenticated;
grant select on table public.parcels, public.parcel_collections, public.parcel_shares
  to authenticated;

revoke all on table public.parcel_collection_credentials
  from public, anon, authenticated;

revoke all on table public.parcel_notifications
  from public, anon, authenticated;
grant select on table public.parcel_notifications to authenticated;
grant update (read_at) on table public.parcel_notifications to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Rebuild parcel RPCs against the canonical normalized columns.
--    Every SECURITY DEFINER function has a fixed empty search_path and checks
--    the caller. No table/credential write is exposed directly to the client.
-- ---------------------------------------------------------------------------

create or replace function public.resident_change_unit_after_key(
  p_user_id uuid,
  p_unit_id uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_old record;
  v_share record;
  v_notice_user uuid;
begin
  if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'service_role_required';
  end if;

  perform 1 from public.profiles where id = p_user_id for update;
  if not found or not exists (
    select 1 from public.profiles
    where id = p_user_id
      and app_role = 'resident'
      and account_status = 'active'
  ) then
    raise exception 'active_resident_required';
  end if;

  if not exists (
    select 1 from public.residential_units where id = p_unit_id and is_active
  ) then
    raise exception 'unit_not_found_or_inactive';
  end if;

  if exists (
    select 1 from public.unit_memberships
    where user_id = p_user_id and unit_id = p_unit_id and is_active
  ) then
    return 'member';
  end if;

  perform 1
  from public.residential_units u
  where u.id = p_unit_id
     or u.id in (
       select m.unit_id from public.unit_memberships m
       where m.user_id = p_user_id and m.is_active
     )
  order by u.id
  for update;

  -- A Unit change invalidates access grants involving this account and every
  -- unused OTP for the account's parcels/delegations. Keep share history.
  for v_share in
    update public.parcel_shares s
       set revoked_at = now()
     where s.revoked_at is null
       and (s.owner_user_id_snapshot = p_user_id or s.shared_with_user_id = p_user_id)
    returning s.parcel_id, s.owner_user_id_snapshot, s.shared_with_user_id
  loop
    v_notice_user := case
      when v_share.owner_user_id_snapshot = p_user_id
        then v_share.shared_with_user_id
      else v_share.owner_user_id_snapshot
    end;

    insert into public.parcel_notifications(
      parcel_id, recipient_user_id, notification_type, title, message
    )
    values (
      v_share.parcel_id, v_notice_user, 'parcel_share_revoked',
      'Parcel sharing ended',
      'Parcel access changed because a Resident Unit membership changed. Open CVPMS to review your parcel access.'
    );
  end loop;

  update public.parcel_collection_credentials
     set revoked_at = now()
   where revoked_at is null
     and used_at is null
     and (
       authorized_user_id = p_user_id
       or parcel_id in (
         select p.id from public.parcels p where p.recipient_user_id = p_user_id
       )
     );

  for v_old in
    select distinct unit_id
    from public.unit_memberships
    where user_id = p_user_id and is_active
  loop
    update public.unit_memberships
       set is_active = false
     where user_id = p_user_id and unit_id = v_old.unit_id and is_active;
  end loop;

  update public.unit_memberships
     set membership_role = 'member'::public.membership_role,
         is_active = true
   where unit_id = p_unit_id and user_id = p_user_id;

  if not found then
    insert into public.unit_memberships(unit_id, user_id, membership_role, is_active)
    values (p_unit_id, p_user_id, 'member'::public.membership_role, true);
  end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values (p_user_id, 'resident_unit_changed', 'residential_unit', p_unit_id::text);

  return 'member';
end;
$function$;

revoke all on function public.resident_change_unit_after_key(uuid, uuid) from public, anon, authenticated;
grant execute on function public.resident_change_unit_after_key(uuid, uuid) to service_role;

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
declare
  v_id uuid;
  v_name text;
  v_status public.parcel_status;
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
    courier_name, tracking_reference, description, status
  )
  values (
    p_unit_id, (select auth.uid()), v_name, p_recipient_user_id,
    nullif(trim(p_courier_name), ''),
    nullif(trim(p_tracking_reference), ''),
    nullif(trim(p_description), ''),
    v_status
  )
  returning id into v_id;

  if p_recipient_user_id is not null then
    insert into public.parcel_notifications(
      parcel_id, recipient_user_id, notification_type, title, message
    )
    values (
      v_id, p_recipient_user_id, 'parcel_received', 'Parcel received',
      'A parcel addressed to you has arrived. Open CVPMS to generate your personal collection code.'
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
    jsonb_build_object('unit_id', p_unit_id, 'recipient_user_id', p_recipient_user_id)
  );

  -- Guard never receives the Owner's OTP plaintext.
  return query select v_id, null::text, null::timestamptz;
end;
$function$;

revoke all on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text)
  from public, anon, authenticated;
grant execute on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text)
  to authenticated;

create or replace function public.resident_share_parcel(
  p_parcel_id uuid,
  p_shared_with_user_id uuid
)
returns table(share_id uuid, delegate_otp text, otp_expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_unit_id uuid;
  v_share_id uuid;
begin
  if v_uid is null or not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;
  if not exists (
    select 1 from public.profiles
    where id = v_uid and app_role = 'resident' and account_status = 'active'
  ) then
    raise exception 'active_resident_account_required';
  end if;
  if v_uid = p_shared_with_user_id then
    raise exception 'cannot_share_with_self';
  end if;

  select unit_id into v_unit_id
  from public.parcels
  where id = p_parcel_id
    and recipient_user_id = v_uid
    and status <> 'collected'
  for update;

  if not found then
    raise exception 'parcel_owner_required_or_already_collected';
  end if;

  if not exists (
    select 1 from public.unit_memberships m
    where m.unit_id = v_unit_id and m.user_id = v_uid and m.is_active
  ) then
    raise exception 'parcel_owner_not_active_member_of_unit';
  end if;

  if not exists (
    select 1
    from public.unit_memberships m
    join public.profiles p on p.id = m.user_id
    where m.unit_id = v_unit_id
      and m.user_id = p_shared_with_user_id
      and m.is_active
      and p.app_role = 'resident'
      and p.account_status = 'active'
  ) then
    raise exception 'delegate_must_be_active_member_of_same_unit';
  end if;

  -- Keep revoked rows as history. A re-share creates a new grant record.
  insert into public.parcel_shares(
    parcel_id, owner_user_id_snapshot, shared_with_user_id, revoked_at
  )
  values (p_parcel_id, v_uid, p_shared_with_user_id, null)
  on conflict (parcel_id, shared_with_user_id) where revoked_at is null
  do nothing
  returning id into v_share_id;

  if v_share_id is null then
    select id into v_share_id
    from public.parcel_shares
    where parcel_id = p_parcel_id
      and shared_with_user_id = p_shared_with_user_id
      and revoked_at is null
    limit 1;
  end if;

  insert into public.parcel_notifications(
    parcel_id, recipient_user_id, notification_type, title, message
  )
  values (
    p_parcel_id, p_shared_with_user_id, 'parcel_shared', 'Parcel shared with you',
    'A household member shared a parcel with you. Open CVPMS to generate your personal collection code.'
  );

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values (v_uid, 'parcel_shared_with_household_member', 'parcel_share', v_share_id::text);

  return query select v_share_id, null::text, null::timestamptz;
end;
$function$;

revoke all on function public.resident_share_parcel(uuid, uuid) from public, anon, authenticated;
grant execute on function public.resident_share_parcel(uuid, uuid) to authenticated;

create or replace function public.resident_generate_parcel_collection_otp(p_parcel_id uuid)
returns table(collection_otp text, otp_expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_unit_id uuid;
  v_owner uuid;
  v_otp text;
  v_exp timestamptz := now() + interval '15 minutes';
  v_rand bytea;
  v_num bigint;
begin
  if v_uid is null or not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;

  if not exists (
    select 1 from public.profiles p
    where p.id = v_uid
      and p.app_role = 'resident'
      and p.account_status = 'active'
  ) then
    raise exception 'active_resident_account_required';
  end if;

  select p.unit_id, p.recipient_user_id
    into v_unit_id, v_owner
  from public.parcels p
  where p.id = p_parcel_id
    and p.status in ('received'::public.parcel_status, 'notified'::public.parcel_status)
  for update;

  if not found then
    raise exception 'parcel_not_available_for_collection';
  end if;
  if v_owner is null then
    raise exception 'parcel_has_no_owner';
  end if;

  -- Owner retains access to their parcel after leaving the Unit.
  if v_uid <> v_owner and not exists (
    select 1
    from public.parcel_shares s
    join public.unit_memberships m
      on m.user_id = v_uid
     and m.unit_id = v_unit_id
     and m.is_active
    where s.parcel_id = p_parcel_id
      and s.owner_user_id_snapshot = v_owner
      and s.shared_with_user_id = v_uid
      and s.revoked_at is null
  ) then
    raise exception 'parcel_owner_or_active_delegate_required';
  end if;

  v_rand := extensions.gen_random_bytes(4);
  v_num := get_byte(v_rand, 0)::bigint * 16777216
         + get_byte(v_rand, 1)::bigint * 65536
         + get_byte(v_rand, 2)::bigint * 256
         + get_byte(v_rand, 3)::bigint;
  v_otp := lpad((100000 + (v_num % 900000))::text, 6, '0');

  insert into public.parcel_collection_credentials(
    parcel_id, authorized_user_id, otp_hash,
    expires_at, failed_attempts, locked_until, used_at, revoked_at
  )
  values (
    p_parcel_id, v_uid,
    extensions.crypt(v_otp, extensions.gen_salt('bf')),
    v_exp, 0, null, null, null
  )
  on conflict (parcel_id, authorized_user_id) do update
    set otp_hash = excluded.otp_hash,
        expires_at = excluded.expires_at,
        failed_attempts = 0,
        locked_until = null,
        used_at = null,
        revoked_at = null;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values (v_uid, 'parcel_collection_otp_generated', 'parcel', p_parcel_id::text);

  return query select v_otp, v_exp;
end;
$function$;

revoke all on function public.resident_generate_parcel_collection_otp(uuid) from public, anon, authenticated;
grant execute on function public.resident_generate_parcel_collection_otp(uuid) to authenticated;

create or replace function public.guard_list_parcel_collectors(p_parcel_id uuid)
returns table(user_id uuid, full_name text, authorization_type text)
language plpgsql
security definer
set search_path = ''
stable
as $function$
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;

  if not exists (
    select 1 from public.parcels
    where id = p_parcel_id
      and status in ('received'::public.parcel_status, 'notified'::public.parcel_status)
      and recipient_user_id is not null
  ) then
    raise exception 'parcel_not_awaiting_collection';
  end if;

  return query
  select p.id, p.full_name, 'owner'::text
  from public.parcels parcel
  join public.profiles p on p.id = parcel.recipient_user_id
  where parcel.id = p_parcel_id
    and p.app_role = 'resident'
    and p.account_status = 'active';

  return query
  select p.id, p.full_name, 'delegate'::text
  from public.parcel_shares s
  join public.parcels parcel on parcel.id = s.parcel_id
  join public.profiles p on p.id = s.shared_with_user_id
  join public.unit_memberships m
    on m.user_id = p.id
   and m.unit_id = parcel.unit_id
   and m.is_active
  where s.parcel_id = p_parcel_id
    and s.owner_user_id_snapshot = parcel.recipient_user_id
    and s.revoked_at is null
    and p.app_role = 'resident'
    and p.account_status = 'active';
end;
$function$;

revoke all on function public.guard_list_parcel_collectors(uuid) from public, anon, authenticated;
grant execute on function public.guard_list_parcel_collectors(uuid) to authenticated;

create or replace function public.guard_verify_parcel_collection_otp(
  p_parcel_id uuid,
  p_collector_user_id uuid,
  p_otp text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_cred public.parcel_collection_credentials%rowtype;
  v_parcel public.parcels%rowtype;
  v_collection uuid;
  v_next_attempt integer;
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;

  select * into v_parcel
  from public.parcels
  where id = p_parcel_id
  for update;
  if not found then raise exception 'parcel_not_found'; end if;
  if v_parcel.status = 'collected' then raise exception 'parcel_already_collected'; end if;

  select * into v_cred
  from public.parcel_collection_credentials
  where parcel_id = p_parcel_id
    and authorized_user_id = p_collector_user_id
  for update;
  if not found then raise exception 'credential_not_found'; end if;
  if v_cred.revoked_at is not null then raise exception 'credential_revoked'; end if;
  if v_cred.used_at is not null then raise exception 'otp_already_used'; end if;
  if v_cred.expires_at <= now() then raise exception 'otp_expired'; end if;
  if v_cred.locked_until is not null and v_cred.locked_until > now() then
    raise exception 'otp_temporarily_locked';
  end if;

  if not exists (
    select 1 from public.profiles p
    where p.id = p_collector_user_id
      and p.app_role = 'resident'
      and p.account_status = 'active'
  ) then
    raise exception 'collector_account_not_active';
  end if;

  -- Resolve the current relationship at verification time; the credential
  -- table itself does not duplicate an Owner/Delegate role.
  if v_parcel.recipient_user_id <> p_collector_user_id then
    if not exists (
      select 1
      from public.parcel_shares s
      join public.unit_memberships m
        on m.user_id = p_collector_user_id
       and m.unit_id = v_parcel.unit_id
       and m.is_active
      where s.parcel_id = p_parcel_id
        and s.owner_user_id_snapshot = v_parcel.recipient_user_id
        and s.shared_with_user_id = p_collector_user_id
        and s.revoked_at is null
    ) then
      raise exception 'collector_not_owner_or_active_delegate';
    end if;
  elsif v_parcel.recipient_user_id is null then
    raise exception 'parcel_has_no_owner';
  end if;

  if p_otp is null
     or p_otp !~ '^[0-9]{6}$'
     or extensions.crypt(p_otp, v_cred.otp_hash) <> v_cred.otp_hash then
    v_next_attempt := case
      when v_cred.locked_until is not null and v_cred.locked_until <= now()
        then 1
      else least(v_cred.failed_attempts + 1, 5)
    end;

    update public.parcel_collection_credentials
       set failed_attempts = v_next_attempt,
           locked_until = case
             when v_next_attempt >= 5 then now() + interval '15 minutes'
             else null
           end
     where id = v_cred.id;

    return null;
  end if;

  update public.parcel_collection_credentials
     set used_at = now()
   where id = v_cred.id;

  update public.parcel_collection_credentials
     set revoked_at = now()
   where parcel_id = p_parcel_id
     and id <> v_cred.id
     and used_at is null
     and revoked_at is null;

  -- Status is the parcel lifecycle flag. Collection identity and timestamp
  -- are recorded only once in parcel_collections.
  update public.parcels
     set status = 'collected',
         updated_at = now()
   where id = p_parcel_id;

  insert into public.parcel_collections(parcel_id, collected_by, verified_by)
  values (p_parcel_id, p_collector_user_id, (select auth.uid()))
  returning id into v_collection;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    (select auth.uid()),
    'parcel_collected_by_authorized_resident',
    'parcel',
    p_parcel_id::text,
    jsonb_build_object('collector_user_id', p_collector_user_id)
  );

  return v_collection;
end;
$function$;

revoke all on function public.guard_verify_parcel_collection_otp(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.guard_verify_parcel_collection_otp(uuid, uuid, text) to authenticated;

create or replace function public.guard_assign_parcel_owner(
  p_parcel_id uuid,
  p_recipient_user_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_unit_id uuid;
  v_owner_name text;
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;

  select p.unit_id into v_unit_id
  from public.parcels p
  where p.id = p_parcel_id
    and p.recipient_user_id is null
    and p.status in ('received', 'notified')
  for update;
  if not found then
    raise exception 'unassigned_parcel_not_found_or_already_assigned';
  end if;

  select p.full_name into v_owner_name
  from public.profiles p
  join public.unit_memberships m
    on m.user_id = p.id
   and m.unit_id = v_unit_id
   and m.is_active
  where p.id = p_recipient_user_id
    and p.app_role = 'resident'
    and p.account_status = 'active'
  limit 1;

  if v_owner_name is null then
    raise exception 'recipient_not_active_member_of_unit';
  end if;

  update public.parcels
     set recipient_user_id = p_recipient_user_id,
         recipient_name_snapshot = v_owner_name,
         status = 'notified',
         notified_at = now(),
         updated_at = now()
   where id = p_parcel_id;

  insert into public.parcel_notifications(
    parcel_id, recipient_user_id, notification_type, title, message
  )
  values (
    p_parcel_id, p_recipient_user_id, 'parcel_received', 'Parcel assigned to you',
    'A parcel has been assigned to you. Open CVPMS to view your personal collection code.'
  );

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    (select auth.uid()),
    'unassigned_parcel_owner_assigned',
    'parcel',
    p_parcel_id::text,
    jsonb_build_object('unit_id', v_unit_id, 'recipient_user_id', p_recipient_user_id)
  );
end;
$function$;

revoke all on function public.guard_assign_parcel_owner(uuid, uuid) from public, anon, authenticated;
grant execute on function public.guard_assign_parcel_owner(uuid, uuid) to authenticated;

create or replace function public.resident_revoke_parcel_share(p_share_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_parcel_id uuid;
  v_delegate uuid;
begin
  if v_uid is null or not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;
  if not exists (
    select 1 from public.profiles
    where id = v_uid and app_role = 'resident' and account_status = 'active'
  ) then
    raise exception 'active_resident_account_required';
  end if;

  update public.parcel_shares
     set revoked_at = now()
   where id = p_share_id
     and owner_user_id_snapshot = v_uid
     and revoked_at is null
  returning parcel_id, shared_with_user_id
  into v_parcel_id, v_delegate;

  if v_parcel_id is null then
    raise exception 'active_share_not_found';
  end if;

  update public.parcel_collection_credentials
     set revoked_at = now()
   where parcel_id = v_parcel_id
     and authorized_user_id = v_delegate
     and used_at is null
     and revoked_at is null;

  insert into public.parcel_notifications(
    parcel_id, recipient_user_id, notification_type, title, message
  )
  values (
    v_parcel_id, v_delegate, 'parcel_share_revoked', 'Parcel access revoked',
    'The parcel Owner removed your access. You can no longer view or collect this parcel.'
  );

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    v_uid, 'parcel_share_revoked', 'parcel_share', p_share_id::text,
    jsonb_build_object('parcel_id', v_parcel_id, 'delegate_user_id', v_delegate)
  );
end;
$function$;

revoke all on function public.resident_revoke_parcel_share(uuid) from public, anon, authenticated;
grant execute on function public.resident_revoke_parcel_share(uuid) to authenticated;

create or replace function public.resident_list_parcel_shares(p_parcel_id uuid)
returns table(
  share_id uuid,
  shared_with_user_id uuid,
  display_name text,
  status text,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
stable
as $function$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null or not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;
  if not exists (
    select 1 from public.profiles
    where id = v_uid and app_role = 'resident' and account_status = 'active'
  ) then
    raise exception 'active_resident_account_required';
  end if;
  if not exists (
    select 1 from public.parcels
    where id = p_parcel_id and recipient_user_id = v_uid
  ) then
    raise exception 'parcel_owner_required';
  end if;

  return query
  select s.id,
         s.shared_with_user_id,
         p.full_name,
         case when s.revoked_at is null then 'active' else 'revoked' end,
         s.created_at
  from public.parcel_shares s
  join public.profiles p on p.id = s.shared_with_user_id
  where s.parcel_id = p_parcel_id
    and s.owner_user_id_snapshot = v_uid
  order by s.created_at desc;
end;
$function$;

revoke all on function public.resident_list_parcel_shares(uuid) from public, anon, authenticated;
grant execute on function public.resident_list_parcel_shares(uuid) to authenticated;

-- Replace the existing Admin removal RPC so it no longer depends on the
-- normalized-away owner/status/credential columns. Pending parcels keep their
-- historical name snapshot but lose the live recipient relationship.
create or replace function public.admin_remove_resident_from_unit(
  p_user_id uuid,
  p_unit_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_role public.app_role;
  v_unit_active boolean;
  v_share record;
  v_notice_user uuid;
  v_new_key text;
  v_revoked_shares integer := 0;
  v_revoked_credentials integer := 0;
  v_unassigned_parcels integer := 0;
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  select p.app_role into v_role
  from public.profiles p
  where p.id = p_user_id
  for update;

  if not found then raise exception 'resident_profile_not_found'; end if;
  if v_role <> 'resident'::public.app_role then
    raise exception 'resident_account_required';
  end if;

  select u.is_active into v_unit_active
  from public.residential_units u
  where u.id = p_unit_id
  for update;

  if not found then raise exception 'unit_not_found'; end if;

  perform 1
  from public.unit_memberships m
  where m.user_id = p_user_id
    and m.unit_id = p_unit_id
    and m.is_active
  for update;

  if not found then raise exception 'active_unit_membership_not_found'; end if;

  perform 1
  from public.parcels p
  where p.unit_id = p_unit_id
    and (
      p.recipient_user_id = p_user_id
      or exists (
        select 1
        from public.parcel_shares s
        where s.parcel_id = p.id
          and s.revoked_at is null
          and (
            s.owner_user_id_snapshot = p_user_id
            or s.shared_with_user_id = p_user_id
          )
      )
    )
  order by p.id
  for update;

  for v_share in
    select s.id, s.parcel_id, s.owner_user_id_snapshot, s.shared_with_user_id
    from public.parcel_shares s
    join public.parcels p on p.id = s.parcel_id
    where p.unit_id = p_unit_id
      and s.revoked_at is null
      and (
        s.owner_user_id_snapshot = p_user_id
        or s.shared_with_user_id = p_user_id
      )
    order by s.id
    for update of s
  loop
    update public.parcel_shares
       set revoked_at = now()
     where id = v_share.id;

    v_notice_user := case
      when v_share.owner_user_id_snapshot = p_user_id
        then v_share.shared_with_user_id
      else v_share.owner_user_id_snapshot
    end;

    insert into public.parcel_notifications(
      parcel_id, recipient_user_id, notification_type, title, message
    )
    values (
      v_share.parcel_id, v_notice_user, 'parcel_share_revoked',
      'Parcel sharing ended',
      'Parcel access changed because a Resident Unit membership changed. Open CVPMS to review your parcel access.'
    );

    v_revoked_shares := v_revoked_shares + 1;
  end loop;

  update public.parcel_collection_credentials c
     set revoked_at = now()
   where c.revoked_at is null
     and c.used_at is null
     and (
       (
         c.authorized_user_id = p_user_id
         and c.parcel_id in (
           select p.id from public.parcels p where p.unit_id = p_unit_id
         )
       )
       or c.parcel_id in (
         select p.id
         from public.parcels p
         where p.unit_id = p_unit_id
           and p.recipient_user_id = p_user_id
       )
     );
  get diagnostics v_revoked_credentials = row_count;

  update public.parcels
     set recipient_user_id = null,
         status = 'received'::public.parcel_status,
         notified_at = null,
         updated_at = now()
   where unit_id = p_unit_id
     and recipient_user_id = p_user_id
     and status in ('received'::public.parcel_status, 'notified'::public.parcel_status);
  get diagnostics v_unassigned_parcels = row_count;

  update public.unit_memberships
     set is_active = false
   where user_id = p_user_id
     and unit_id = p_unit_id
     and is_active;

  if not found then raise exception 'active_unit_membership_not_found'; end if;

  if v_unit_active then
    v_new_key := public.admin_rotate_unit_access_key(p_unit_id);
  else
    update app_private.registration_access_keys
       set is_active = false
     where unit_id = p_unit_id
       and is_active;
    v_new_key := null;
  end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    (select auth.uid()),
    'resident_removed_from_unit',
    'unit_membership',
    p_user_id::text,
    jsonb_build_object(
      'unit_id', p_unit_id,
      'resident_user_id', p_user_id,
      'unassigned_parcels', v_unassigned_parcels,
      'revoked_shares', v_revoked_shares,
      'revoked_credentials', v_revoked_credentials,
      'unit_key_rotated', v_new_key is not null,
      'unit_key_revoked', not v_unit_active
    )
  );

  return jsonb_build_object(
    'unit_access_key', v_new_key,
    'unit_key_revoked', not v_unit_active,
    'unassigned_parcels', v_unassigned_parcels,
    'revoked_shares', v_revoked_shares,
    'revoked_credentials', v_revoked_credentials,
    'membership_status', 'inactive'
  );
end;
$function$;

revoke all on function public.admin_remove_resident_from_unit(uuid, uuid) from public, anon, authenticated;
grant execute on function public.admin_remove_resident_from_unit(uuid, uuid) to authenticated;

comment on column app_private.registration_access_keys.label is
  'Unit address label snapshot at key creation/rotation. It is deliberately not the current source of Unit identity; residential_units is canonical.';


-- Retire legacy Primary/invitation approval and unit-wide parcel OTP RPCs.
-- Current mobile clients use generated Unit Keys, direct household membership,
-- and per-Resident parcel OTPs; these old functions must not remain callable.
revoke all on function public.admin_approve_existing_household_member(uuid) from public, anon, authenticated;
revoke all on function public.admin_approve_resident_to_unit(uuid, uuid) from public, anon, authenticated;
revoke all on function public.admin_assign_primary_resident(uuid, uuid) from public, anon, authenticated;
revoke all on function public.admin_change_primary_resident(uuid, uuid) from public, anon, authenticated;
revoke all on function public.admin_create_unit(text, text, text) from public, anon, authenticated;
revoke all on function public.guard_register_parcel(uuid, text, text, text, text) from public, anon, authenticated;
revoke all on function public.guard_verify_parcel_otp(uuid, text) from public, anon, authenticated;
revoke all on function public.resident_accept_household_invitation(text) from public, anon, authenticated;
revoke all on function public.resident_invite_household_member(uuid, text, integer) from public, anon, authenticated;
revoke all on function public.resident_revoke_household_invitation(uuid) from public, anon, authenticated;
revoke all on function public.resident_revoke_household_member(uuid, uuid) from public, anon, authenticated;

comment on table public.parcel_credentials is
  'Legacy unit-wide OTP credentials retained for historical reference only. The current flow uses parcel_collection_credentials with one independent OTP per authorized Resident; direct client access is denied.';

commit;
