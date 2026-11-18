-- CVPMS unified registration and Unit Access Key rules.
-- Source-only migration: do not apply to the hosted database without a separate deployment approval.
-- This migration intentionally removes the Primary/Member hierarchy while retaining the
-- legacy enum column as a compatibility field. Every active membership is stored as 'member'.

-- Existing rows become equal memberships. No member receives extra privileges by join order.
update public.unit_memberships
set membership_role = 'member'::public.membership_role
where membership_role <> 'member'::public.membership_role;

-- Remove both the pre-existing hosted index and the name used by the
-- intermediate local privacy foundation. Either one would preserve the
-- obsolete Primary Resident hierarchy and block multiple equal residents.
drop index if exists public.uq_one_active_primary_per_unit;
drop index if exists public.unit_memberships_one_active_primary_per_unit;

comment on column public.unit_memberships.membership_role is
  'Legacy compatibility field only. All CVPMS residents are equal Unit members; this value grants no additional permissions.';

-- The server creates a 32-character, lowercase hexadecimal key (128 bits of randomness).
-- The plaintext is returned once to the Admin; only a bcrypt hash is stored.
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

  -- Collision probability is negligible, but the active-key comparison is still enforced.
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

  insert into app_private.registration_access_keys(unit_id, key_hash, label, is_active)
  values (
    v_unit_id,
    extensions.crypt(v_key, extensions.gen_salt('bf')),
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

-- Old client-supplied-key function is retired; new clients cannot choose their own keys.
revoke execute on function public.admin_create_unit(text, text, text) from public, anon, authenticated;
revoke execute on function public.admin_create_unit(text, text, text, text) from public, anon, authenticated;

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

  insert into app_private.registration_access_keys(unit_id, key_hash, label, is_active)
  values (
    p_unit_id,
    extensions.crypt(v_key, extensions.gen_salt('bf')),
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

create or replace function public.admin_revoke_unit_access_key(p_unit_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  update app_private.registration_access_keys
     set is_active = false
   where unit_id = p_unit_id and is_active;

  if not found then raise exception 'active_unit_access_key_not_found'; end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'unit_access_key_revoked', 'residential_unit', p_unit_id::text);
end;
$function$;

revoke all on function public.admin_revoke_unit_access_key(uuid) from public, anon;
grant execute on function public.admin_revoke_unit_access_key(uuid) to authenticated;

-- Only the Edge Function's service-role client can resolve a key. Never expose this
-- SECURITY DEFINER resolver as an anonymous/authenticated RPC.
create or replace function public.resolve_unit_access_key(p_unit_access_key text)
returns table(unit_id uuid, block_name text, floor_label text, unit_number text)
language sql
security definer
set search_path = ''
stable
as $function$
  select u.id, u.block_name, u.floor_label, u.unit_number
  from app_private.registration_access_keys k
  join public.residential_units u on u.id = k.unit_id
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

-- Durable, privacy-preserving per-IP rate limiting for the public key-resolution endpoint.
create table if not exists app_private.unit_access_key_rate_limits (
  ip_fingerprint text primary key,
  window_started_at timestamptz not null,
  attempt_count integer not null default 0 check (attempt_count >= 0)
);

revoke all on app_private.unit_access_key_rate_limits from public, anon, authenticated, service_role;

create or replace function public.consume_unit_access_key_attempt(
  p_ip_fingerprint text,
  p_max_attempts integer default 60,
  p_window_seconds integer default 900
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_attempts integer;
  v_now timestamptz := now();
  v_window integer := greatest(60, least(coalesce(p_window_seconds, 900), 3600));
  v_limit integer := greatest(1, least(coalesce(p_max_attempts, 60), 100));
begin
  if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'service_role_required';
  end if;
  if nullif(trim(p_ip_fingerprint), '') is null then
    raise exception 'ip_fingerprint_required';
  end if;

  delete from app_private.unit_access_key_rate_limits
  where window_started_at < v_now - interval '1 day';

  insert into app_private.unit_access_key_rate_limits(ip_fingerprint, window_started_at, attempt_count)
  values (p_ip_fingerprint, v_now, 1)
  on conflict (ip_fingerprint) do update
     set window_started_at = case
           when app_private.unit_access_key_rate_limits.window_started_at
                < v_now - make_interval(secs => v_window)
           then v_now
           else app_private.unit_access_key_rate_limits.window_started_at
         end,
         attempt_count = case
           when app_private.unit_access_key_rate_limits.window_started_at
                < v_now - make_interval(secs => v_window)
           then 1
           else app_private.unit_access_key_rate_limits.attempt_count + 1
         end
  returning attempt_count into v_attempts;

  return v_attempts <= v_limit;
end;
$function$;

revoke all on function public.consume_unit_access_key_attempt(text, integer, integer) from public, anon, authenticated;
grant execute on function public.consume_unit_access_key_attempt(text, integer, integer) to service_role;

-- Every valid resident is simply a 'member'. The Unit row lock serializes parallel registrations.
create or replace function public.resident_assign_unit_after_registration(
  p_user_id uuid,
  p_unit_id uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'service_role_required';
  end if;

  perform 1
  from public.residential_units
  where id = p_unit_id and is_active
  for update;
  if not found then raise exception 'unit_not_found_or_inactive'; end if;

  if not exists (
    select 1 from public.profiles
    where id = p_user_id and app_role = 'resident' and account_status = 'active'
  ) then
    raise exception 'active_resident_required';
  end if;

  update public.unit_memberships
     set membership_role = 'member'::public.membership_role,
         is_active = true
   where unit_id = p_unit_id and user_id = p_user_id;

  if not found then
    insert into public.unit_memberships(unit_id, user_id, membership_role, is_active)
    values (p_unit_id, p_user_id, 'member'::public.membership_role, true);
  end if;

  return 'member';
end;
$function$;

revoke all on function public.resident_assign_unit_after_registration(uuid, uuid) from public, anon, authenticated;
grant execute on function public.resident_assign_unit_after_registration(uuid, uuid) to service_role;

-- Unit changes preserve parcel history but invalidate all old-household share and delegate access.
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
    where id = p_user_id and app_role = 'resident' and account_status = 'active'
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

  -- Serialize source and destination Unit changes in a deterministic order.
  perform 1
  from public.residential_units u
  where u.id = p_unit_id
     or u.id in (
       select m.unit_id from public.unit_memberships m
       where m.user_id = p_user_id and m.is_active
     )
  order by u.id
  for update;

  -- Revoke every active share involving this user, then invalidate unused credentials
  -- for parcels they own and credentials issued to them as a delegate.
  for v_share in
    update public.parcel_shares
       set status = 'revoked', revoked_at = now()
     where status = 'active'
       and (owner_user_id = p_user_id or shared_with_user_id = p_user_id)
    returning parcel_id, owner_user_id, shared_with_user_id
  loop
    v_notice_user := case
      when v_share.owner_user_id = p_user_id then v_share.shared_with_user_id
      else v_share.owner_user_id
    end;

    insert into public.parcel_notifications(
      parcel_id, recipient_user_id, notification_type, title, message
    )
    values (
      v_share.parcel_id, v_notice_user, 'parcel_share_revoked', 'Parcel sharing ended',
      'Parcel access changed because a Resident Unit membership changed. Open CVPMS to review your parcel access.'
    );
  end loop;

  update public.parcel_collection_credentials
     set revoked_at = now()
   where revoked_at is null and used_at is null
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

-- No new client should use invitation/acceptance or Primary-only member-management paths.
revoke execute on function public.resident_invite_household_member(uuid, text, integer) from public, anon, authenticated;
revoke execute on function public.resident_accept_household_invitation(text) from public, anon, authenticated;


-- Resident-facing Unit Key status for the Admin Unit workspace. Never returns key material.
create or replace function public.admin_list_unit_access_key_status()
returns table(unit_id uuid, has_active_access_key boolean)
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
  select u.id,
         exists (
           select 1
           from app_private.registration_access_keys k
           where k.unit_id = u.id and k.is_active
         )
  from public.residential_units u
  order by u.block_name, u.floor_label, u.unit_number;
end;
$function$;

revoke all on function public.admin_list_unit_access_key_status() from public, anon;
grant execute on function public.admin_list_unit_access_key_status() to authenticated;

-- Parcel Receiving never discloses an OTP to the Guard. The Owner generates
-- their own personal OTP after signing in to CVPMS.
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
    -- Unassigned parcels stay staff-only; no household notification is created.
    v_name := 'Unassigned';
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
    unit_id, received_by, recipient_name, recipient_user_id,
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
      'A parcel addressed to you has arrived. Open CVPMS to view your personal collection code.'
    );
    update public.parcels set notified_at = now() where id = v_id;
  end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    (select auth.uid()),
    case when p_recipient_user_id is null then 'unassigned_parcel_registered' else 'parcel_registered_for_resident' end,
    'parcel',
    v_id::text,
    jsonb_build_object('unit_id', p_unit_id, 'recipient_user_id', p_recipient_user_id)
  );

  -- OTP plaintext is never returned to Guard, whether assigned or unassigned.
  return query select v_id, null::text, null::timestamptz;
end;
$function$;

revoke all on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text) from public, anon;
grant execute on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text) to authenticated;

-- Sharing grants visibility only. The delegate must sign in and generate their own OTP.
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

  insert into public.parcel_shares(
    parcel_id, owner_user_id, shared_with_user_id, status, revoked_at
  )
  values (p_parcel_id, v_uid, p_shared_with_user_id, 'active', null)
  on conflict (parcel_id, shared_with_user_id) do update
    set status = 'active', revoked_at = null
  returning id into v_share_id;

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

revoke all on function public.resident_share_parcel(uuid, uuid) from public, anon;
grant execute on function public.resident_share_parcel(uuid, uuid) to authenticated;

-- Each authorized Resident generates their own one-time code in their own App session.
-- The plaintext is returned only to auth.uid(); only its bcrypt hash is stored.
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

  -- A parcel Owner keeps access to their own historical/uncollected parcel
  -- after moving Units. A Delegate must still belong to the parcel's Unit.
  if v_uid <> v_owner and not exists (
    select 1 from public.unit_memberships m
    where m.user_id = v_uid
      and m.unit_id = v_unit_id
      and m.is_active
  ) then
    raise exception 'active_unit_membership_required';
  end if;

  if v_uid <> v_owner and not exists (
    select 1 from public.parcel_shares s
    where s.parcel_id = p_parcel_id
      and s.owner_user_id = v_owner
      and s.shared_with_user_id = v_uid
      and s.status = 'active'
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
    parcel_id, authorized_user_id, credential_type, otp_hash,
    expires_at, failed_attempts, locked_until, used_at, revoked_at, created_by
  )
  values (
    p_parcel_id, v_uid,
    case when v_uid = v_owner then 'owner' else 'delegate' end,
    extensions.crypt(v_otp, extensions.gen_salt('bf')),
    v_exp, 0, null, null, null, v_uid
  )
  on conflict (parcel_id, authorized_user_id) do update
    set credential_type = excluded.credential_type,
        otp_hash = excluded.otp_hash,
        expires_at = excluded.expires_at,
        failed_attempts = 0,
        locked_until = null,
        used_at = null,
        revoked_at = null,
        created_by = excluded.created_by;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values (v_uid, 'parcel_collection_otp_generated', 'parcel', p_parcel_id::text);

  return query select v_otp, v_exp;
end;
$function$;

revoke all on function public.resident_generate_parcel_collection_otp(uuid) from public, anon;
grant execute on function public.resident_generate_parcel_collection_otp(uuid) to authenticated;


-- Resident household overview is now read-only: equal members have no hierarchy,
-- and the previous email-invitation workflow is no longer exposed to Residents.
create or replace function public.resident_get_household_overview()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_role public.app_role;
  v_status public.account_status;
  v_result jsonb;
begin
  if v_uid is null then
    raise exception 'authentication_required';
  end if;

  select p.app_role, p.account_status
    into v_role, v_status
  from public.profiles p
  where p.id = v_uid;

  if v_role <> 'resident' or v_status <> 'active' then
    raise exception 'active_resident_account_required';
  end if;

  select jsonb_build_object(
    'can_manage_members', false,
    'can_accept_household_invitation', false,
    'units',
      coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'id', u.id,
            'unit_code', u.block_name || ' / ' || u.floor_label || ' / ' || u.unit_number,
            'status', case when u.is_active then 'ACTIVE' else 'INACTIVE' end
          ) order by u.block_name, u.floor_label, u.unit_number
        )
        from public.unit_memberships m
        join public.residential_units u on u.id = m.unit_id
        where m.user_id = v_uid and m.is_active
      ), '[]'::jsonb),
    'members',
      coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'id', p.id,
            'display_name', p.full_name,
            'role', 'Resident',
            'unit_id', m.unit_id,
            'unit_code', u.block_name || ' / ' || u.floor_label || ' / ' || u.unit_number
          ) order by p.full_name
        )
        from public.unit_memberships m
        join public.profiles p on p.id = m.user_id
        join public.residential_units u on u.id = m.unit_id
        where m.is_active
          and p.app_role = 'resident'
          and p.account_status = 'active'
          and m.unit_id in (
            select mine.unit_id
            from public.unit_memberships mine
            where mine.user_id = v_uid and mine.is_active
          )
      ), '[]'::jsonb),
    'invitations', '[]'::jsonb
  ) into v_result;

  return v_result;
end;
$function$;

revoke all on function public.resident_get_household_overview() from public, anon;
grant execute on function public.resident_get_household_overview() to authenticated;

-- Legacy member-management invitations remain stored for history but cannot be
-- created, accepted, or revoked through resident-facing RPC endpoints.
revoke all on function public.resident_revoke_household_invitation(uuid) from public, anon, authenticated;


-- Preserve a Resident's own parcel and collection history after a Unit change.
-- An Owner is identified by recipient_user_id; a Delegate still needs an active
-- same-Unit membership and a currently active share.
drop policy if exists parcels_read_owner_or_active_share_or_staff on public.parcels;
create policy parcels_read_owner_or_active_share_or_staff
on public.parcels
for select
to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or (
    (select app_private.is_active_resident())
    and recipient_user_id = (select auth.uid())
    and exists (
      select 1 from public.profiles profile
      where profile.id = (select auth.uid())
        and profile.account_status = 'active'
    )
  )
  or (
    (select app_private.is_active_resident())
    and exists (
      select 1
      from public.profiles profile
      join public.unit_memberships m
        on m.user_id = profile.id
       and m.unit_id = parcels.unit_id
       and m.is_active
      join public.parcel_shares s
        on s.shared_with_user_id = profile.id
       and s.parcel_id = parcels.id
       and s.status = 'active'
      where profile.id = (select auth.uid())
        and profile.account_status = 'active'
    )
  )
);

drop policy if exists collections_read_owner_or_active_share_or_staff on public.parcel_collections;
create policy collections_read_owner_or_active_share_or_staff
on public.parcel_collections
for select
to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or exists (
    select 1
    from public.parcels p
    join public.profiles profile on profile.id = (select auth.uid())
    where p.id = parcel_collections.parcel_id
      and (select app_private.is_active_resident())
      and profile.account_status = 'active'
      and (
        p.recipient_user_id = (select auth.uid())
        or exists (
          select 1
          from public.parcel_shares s
          join public.unit_memberships m
            on m.user_id = s.shared_with_user_id
           and m.unit_id = p.unit_id
           and m.is_active
          where s.parcel_id = p.id
            and s.shared_with_user_id = (select auth.uid())
            and s.status = 'active'
        )
      )
  )
);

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
    where id = p_parcel_id and status <> 'collected'
  ) then
    raise exception 'parcel_not_awaiting_collection';
  end if;

  -- Owner remains entitled to their own parcel even after a Unit transfer.
  return query
  select p.id, p.full_name, 'owner'::text
  from public.parcels parcel
  join public.profiles p on p.id = parcel.recipient_user_id
  where parcel.id = p_parcel_id
    and parcel.recipient_user_id is not null
    and p.app_role = 'resident'
    and p.account_status = 'active';

  -- Delegates must remain active members of the parcel's current Unit.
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
    and s.status = 'active'
    and p.app_role = 'resident'
    and p.account_status = 'active';
end;
$function$;

revoke all on function public.guard_list_parcel_collectors(uuid) from public, anon;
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
  v_is_owner boolean;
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

  v_is_owner := v_cred.credential_type = 'owner'
    and v_parcel.recipient_user_id = p_collector_user_id;

  if v_cred.credential_type = 'owner' and not v_is_owner then
    raise exception 'parcel_owner_mismatch';
  end if;

  if v_cred.credential_type = 'delegate' then
    if not exists (
      select 1
      from public.unit_memberships m
      where m.user_id = p_collector_user_id
        and m.unit_id = v_parcel.unit_id
        and m.is_active
    ) then
      raise exception 'delegate_not_active_member_of_parcel_unit';
    end if;

    if not exists (
      select 1 from public.parcel_shares s
      where s.parcel_id = p_parcel_id
        and s.shared_with_user_id = p_collector_user_id
        and s.owner_user_id = v_parcel.recipient_user_id
        and s.status = 'active'
    ) then
      raise exception 'delegate_share_inactive';
    end if;
  end if;

  if extensions.crypt(p_otp, v_cred.otp_hash) <> v_cred.otp_hash then
    update public.parcel_collection_credentials
       set failed_attempts = case
             -- A completed lockout starts a fresh five-attempt window.
             when locked_until is not null and locked_until <= now() then 1
             else least(failed_attempts + 1, 5)
           end,
           locked_until = case
             when (
               case
                 when locked_until is not null and locked_until <= now() then 1
                 else failed_attempts + 1
               end
             ) >= 5 then now() + interval '15 minutes'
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

  update public.parcels
     set status = 'collected',
         collected_at = now(),
         collected_by = p_collector_user_id,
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
    jsonb_build_object('collector_user_id', p_collector_user_id, 'credential_type', v_cred.credential_type)
  );

  return v_collection;
end;
$function$;

revoke all on function public.guard_verify_parcel_collection_otp(uuid, uuid, text) from public, anon;
grant execute on function public.guard_verify_parcel_collection_otp(uuid, uuid, text) to authenticated;

-- Retire every old Resident approval / Primary-member management endpoint.
revoke all on function public.admin_approve_resident_to_unit(uuid, uuid) from public, anon, authenticated;
revoke all on function public.admin_approve_existing_household_member(uuid) from public, anon, authenticated;
revoke all on function public.admin_assign_primary_resident(uuid, uuid) from public, anon, authenticated;
revoke all on function public.admin_change_primary_resident(uuid, uuid) from public, anon, authenticated;
revoke all on function public.resident_revoke_household_member(uuid, uuid) from public, anon, authenticated;
revoke all on function public.resident_invite_household_member(uuid, text, integer) from public, anon, authenticated;
revoke all on function public.resident_accept_household_invitation(text) from public, anon, authenticated;
revoke all on function public.resident_revoke_household_invitation(uuid) from public, anon, authenticated;
revoke all on function public.validate_resident_registration_key(uuid, text) from public, anon, authenticated;

-- Auth signup trigger: keep the function callable only through its trigger.
-- Direct EXECUTE is unnecessary for Postgres trigger invocation and must not be
-- exposed as a PostgREST RPC entry point.
revoke all on function public.handle_new_user() from public, anon, authenticated;


-- Staff can assign a previously unassigned parcel to exactly one active Resident.
-- The notification is created only after the server has validated Unit membership.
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
    and p.status in ('received','notified')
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
         recipient_name = v_owner_name,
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

revoke all on function public.guard_assign_parcel_owner(uuid, uuid) from public, anon;
grant execute on function public.guard_assign_parcel_owner(uuid, uuid) to authenticated;


-- Keep the Resident revoke flow private and notify only the former Delegate.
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
     set status = 'revoked', revoked_at = now()
   where id = p_share_id
     and owner_user_id = v_uid
     and status = 'active'
   returning parcel_id, shared_with_user_id
   into v_parcel_id, v_delegate;

  if v_parcel_id is null then
    raise exception 'active_share_not_found';
  end if;

  update public.parcel_collection_credentials
     set revoked_at = now()
   where parcel_id = v_parcel_id
     and authorized_user_id = v_delegate
     and credential_type = 'delegate'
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

revoke all on function public.resident_revoke_parcel_share(uuid) from public, anon;
grant execute on function public.resident_revoke_parcel_share(uuid) to authenticated;

-- Unit member listing is label-only and has no Primary/Member ordering or privileges.
create or replace function public.guard_list_unit_residents(p_unit_id uuid)
returns table(user_id uuid, full_name text, membership_role text)
language plpgsql
security definer
set search_path = ''
stable
as $function$
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'staff_required';
  end if;

  if not exists (
    select 1 from public.residential_units where id = p_unit_id and is_active
  ) then
    raise exception 'unit_not_found_or_inactive';
  end if;

  return query
  select p.id, p.full_name, 'Resident'::text
  from public.unit_memberships m
  join public.profiles p on p.id = m.user_id
  where m.unit_id = p_unit_id
    and m.is_active
    and p.app_role = 'resident'
    and p.account_status = 'active'
  order by p.full_name;
end;
$function$;

revoke all on function public.guard_list_unit_residents(uuid) from public, anon;
grant execute on function public.guard_list_unit_residents(uuid) to authenticated;


-- Resident Owner can inspect every active share on their own parcel.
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
  select s.id, s.shared_with_user_id, p.full_name, s.status::text, s.created_at
  from public.parcel_shares s
  join public.profiles p on p.id = s.shared_with_user_id
  where s.parcel_id = p_parcel_id
  order by s.created_at desc;
end;
$function$;

revoke all on function public.resident_list_parcel_shares(uuid) from public, anon;
grant execute on function public.resident_list_parcel_shares(uuid) to authenticated;


-- Parcel notifications are private inbox items. Even Admin can only read their own
-- recipient rows through the notification Inbox; business oversight uses parcel records.
drop policy if exists notifications_read_own on public.parcel_notifications;
create policy notifications_read_own
on public.parcel_notifications
for select
to authenticated
using (recipient_user_id = (select auth.uid()));

-- Authenticated users may only mark their own notification as read.
-- Supabase's default privileges can grant broader table DML to API roles,
-- so remove INSERT/DELETE explicitly (including inherited PUBLIC grants).
revoke insert, update, delete on public.parcel_notifications from public, anon, authenticated;
grant update (read_at) on public.parcel_notifications to authenticated;


-- Re-enable the safe Parcel Receiving RPC after the foundation migration has
-- revoked the legacy OTP-returning implementation. Guard never receives OTP plaintext.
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
    v_name := 'Unassigned';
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
    unit_id, received_by, recipient_name, recipient_user_id,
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
    case when p_recipient_user_id is null then 'unassigned_parcel_registered' else 'parcel_registered_for_resident' end,
    'parcel',
    v_id::text,
    jsonb_build_object('unit_id', p_unit_id, 'recipient_user_id', p_recipient_user_id)
  );

  return query select v_id, null::text, null::timestamptz;
end;
$function$;

revoke all on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text) from public, anon;
grant execute on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text) to authenticated;

-- Re-enable safe Parcel Sharing. The Delegate generates their own OTP after login;
-- the Owner never receives or learns the Delegate's plaintext code.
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

  insert into public.parcel_shares(
    parcel_id, owner_user_id, shared_with_user_id, status, revoked_at
  )
  values (p_parcel_id, v_uid, p_shared_with_user_id, 'active', null)
  on conflict (parcel_id, shared_with_user_id) do update
    set status = 'active', revoked_at = null
  returning id into v_share_id;

  insert into public.parcel_notifications(
    parcel_id, recipient_user_id, notification_type, title, message
  )
  values (
    p_parcel_id, p_shared_with_user_id, 'parcel_shared', 'Parcel shared with you',
    'A household member shared a parcel with you. Open CVPMS to generate your personal collection code.'
  );

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    v_uid, 'parcel_shared_with_household_member', 'parcel_share', v_share_id::text,
    jsonb_build_object('parcel_id', p_parcel_id, 'delegate_user_id', p_shared_with_user_id)
  );

  return query select v_share_id, null::text, null::timestamptz;
end;
$function$;

revoke all on function public.resident_share_parcel(uuid, uuid) from public, anon;
grant execute on function public.resident_share_parcel(uuid, uuid) to authenticated;


-- Durable, privacy-preserving per-IP rate limiting for the public key-resolution endpoint.
create table if not exists app_private.unit_access_key_rate_limits (
  ip_fingerprint text primary key,
  window_started_at timestamptz not null,
  attempt_count integer not null default 0 check (attempt_count >= 0)
);

revoke all on app_private.unit_access_key_rate_limits from public, anon, authenticated, service_role;

create or replace function public.consume_unit_access_key_attempt(
  p_ip_fingerprint text,
  p_max_attempts integer default 60,
  p_window_seconds integer default 900
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_attempts integer;
  v_now timestamptz := now();
  v_window integer := greatest(60, least(coalesce(p_window_seconds, 900), 3600));
  v_limit integer := greatest(1, least(coalesce(p_max_attempts, 60), 100));
begin
  if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'service_role_required';
  end if;
  if nullif(trim(p_ip_fingerprint), '') is null then
    raise exception 'ip_fingerprint_required';
  end if;

  delete from app_private.unit_access_key_rate_limits
  where window_started_at < v_now - interval '1 day';

  insert into app_private.unit_access_key_rate_limits(ip_fingerprint, window_started_at, attempt_count)
  values (p_ip_fingerprint, v_now, 1)
  on conflict (ip_fingerprint) do update
     set window_started_at = case
           when app_private.unit_access_key_rate_limits.window_started_at
                < v_now - make_interval(secs => v_window)
           then v_now
           else app_private.unit_access_key_rate_limits.window_started_at
         end,
         attempt_count = case
           when app_private.unit_access_key_rate_limits.window_started_at
                < v_now - make_interval(secs => v_window)
           then 1
           else app_private.unit_access_key_rate_limits.attempt_count + 1
         end
  returning attempt_count into v_attempts;

  return v_attempts <= v_limit;
end;
$function$;

revoke all on function public.consume_unit_access_key_attempt(text, integer, integer) from public, anon, authenticated;
grant execute on function public.consume_unit_access_key_attempt(text, integer, integer) to service_role;

-- Every valid resident is simply a 'member'. The Unit row lock serializes parallel registrations.
create or replace function public.resident_assign_unit_after_registration(
  p_user_id uuid,
  p_unit_id uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'service_role_required';
  end if;

  perform 1
  from public.residential_units
  where id = p_unit_id and is_active
  for update;
  if not found then raise exception 'unit_not_found_or_inactive'; end if;

  if not exists (
    select 1 from public.profiles
    where id = p_user_id and app_role = 'resident' and account_status = 'active'
  ) then
    raise exception 'active_resident_required';
  end if;

  update public.unit_memberships
     set membership_role = 'member'::public.membership_role,
         is_active = true
   where unit_id = p_unit_id and user_id = p_user_id;

  if not found then
    insert into public.unit_memberships(unit_id, user_id, membership_role, is_active)
    values (p_unit_id, p_user_id, 'member'::public.membership_role, true);
  end if;

  return 'member';
end;
$function$;

revoke all on function public.resident_assign_unit_after_registration(uuid, uuid) from public, anon, authenticated;
grant execute on function public.resident_assign_unit_after_registration(uuid, uuid) to service_role;

-- Unit changes preserve parcel history but invalidate all old-household share and delegate access.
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
    where id = p_user_id and app_role = 'resident' and account_status = 'active'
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

  -- Serialize source and destination Unit changes in a deterministic order.
  perform 1
  from public.residential_units u
  where u.id = p_unit_id
     or u.id in (
       select m.unit_id from public.unit_memberships m
       where m.user_id = p_user_id and m.is_active
     )
  order by u.id
  for update;

  -- Revoke every active share involving this user, then invalidate unused credentials
  -- for parcels they own and credentials issued to them as a delegate.
  for v_share in
    update public.parcel_shares
       set status = 'revoked', revoked_at = now()
     where status = 'active'
       and (owner_user_id = p_user_id or shared_with_user_id = p_user_id)
    returning parcel_id, owner_user_id, shared_with_user_id
  loop
    v_notice_user := case
      when v_share.owner_user_id = p_user_id then v_share.shared_with_user_id
      else v_share.owner_user_id
    end;

    insert into public.parcel_notifications(
      parcel_id, recipient_user_id, notification_type, title, message
    )
    values (
      v_share.parcel_id, v_notice_user, 'parcel_share_revoked', 'Parcel sharing ended',
      'Parcel access changed because a Resident Unit membership changed. Open CVPMS to review your parcel access.'
    );
  end loop;

  update public.parcel_collection_credentials
     set revoked_at = now()
   where revoked_at is null and used_at is null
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

-- No new client should use invitation/acceptance or Primary-only member-management paths.
revoke execute on function public.resident_invite_household_member(uuid, text, integer) from public, anon, authenticated;
revoke execute on function public.resident_accept_household_invitation(text) from public, anon, authenticated;


-- Resident-facing Unit Key status for the Admin Unit workspace. Never returns key material.
create or replace function public.admin_list_unit_access_key_status()
returns table(unit_id uuid, has_active_access_key boolean)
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
  select u.id,
         exists (
           select 1
           from app_private.registration_access_keys k
           where k.unit_id = u.id and k.is_active
         )
  from public.residential_units u
  order by u.block_name, u.floor_label, u.unit_number;
end;
$function$;

revoke all on function public.admin_list_unit_access_key_status() from public, anon;
grant execute on function public.admin_list_unit_access_key_status() to authenticated;

-- Parcel Receiving never discloses an OTP to the Guard. The Owner generates
-- their own personal OTP after signing in to CVPMS.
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
    -- Unassigned parcels stay staff-only; no household notification is created.
    v_name := 'Unassigned';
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
    unit_id, received_by, recipient_name, recipient_user_id,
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
      'A parcel addressed to you has arrived. Open CVPMS to view your personal collection code.'
    );
    update public.parcels set notified_at = now() where id = v_id;
  end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    (select auth.uid()),
    case when p_recipient_user_id is null then 'unassigned_parcel_registered' else 'parcel_registered_for_resident' end,
    'parcel',
    v_id::text,
    jsonb_build_object('unit_id', p_unit_id, 'recipient_user_id', p_recipient_user_id)
  );

  -- OTP plaintext is never returned to Guard, whether assigned or unassigned.
  return query select v_id, null::text, null::timestamptz;
end;
$function$;

revoke all on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text) from public, anon;
grant execute on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text) to authenticated;

-- Sharing grants visibility only. The delegate must sign in and generate their own OTP.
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

  insert into public.parcel_shares(
    parcel_id, owner_user_id, shared_with_user_id, status, revoked_at
  )
  values (p_parcel_id, v_uid, p_shared_with_user_id, 'active', null)
  on conflict (parcel_id, shared_with_user_id) do update
    set status = 'active', revoked_at = null
  returning id into v_share_id;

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

revoke all on function public.resident_share_parcel(uuid, uuid) from public, anon;
grant execute on function public.resident_share_parcel(uuid, uuid) to authenticated;

-- Each authorized Resident generates their own one-time code in their own App session.
-- The plaintext is returned only to auth.uid(); only its bcrypt hash is stored.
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

  -- A parcel Owner keeps access to their own historical/uncollected parcel
  -- after moving Units. A Delegate must still belong to the parcel's Unit.
  if v_uid <> v_owner and not exists (
    select 1 from public.unit_memberships m
    where m.user_id = v_uid
      and m.unit_id = v_unit_id
      and m.is_active
  ) then
    raise exception 'active_unit_membership_required';
  end if;

  if v_uid <> v_owner and not exists (
    select 1 from public.parcel_shares s
    where s.parcel_id = p_parcel_id
      and s.owner_user_id = v_owner
      and s.shared_with_user_id = v_uid
      and s.status = 'active'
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
    parcel_id, authorized_user_id, credential_type, otp_hash,
    expires_at, failed_attempts, locked_until, used_at, revoked_at, created_by
  )
  values (
    p_parcel_id, v_uid,
    case when v_uid = v_owner then 'owner' else 'delegate' end,
    extensions.crypt(v_otp, extensions.gen_salt('bf')),
    v_exp, 0, null, null, null, v_uid
  )
  on conflict (parcel_id, authorized_user_id) do update
    set credential_type = excluded.credential_type,
        otp_hash = excluded.otp_hash,
        expires_at = excluded.expires_at,
        failed_attempts = 0,
        locked_until = null,
        used_at = null,
        revoked_at = null,
        created_by = excluded.created_by;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values (v_uid, 'parcel_collection_otp_generated', 'parcel', p_parcel_id::text);

  return query select v_otp, v_exp;
end;
$function$;

revoke all on function public.resident_generate_parcel_collection_otp(uuid) from public, anon;
grant execute on function public.resident_generate_parcel_collection_otp(uuid) to authenticated;


-- Resident household overview is now read-only: equal members have no hierarchy,
-- and the previous email-invitation workflow is no longer exposed to Residents.
create or replace function public.resident_get_household_overview()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_role public.app_role;
  v_status public.account_status;
  v_result jsonb;
begin
  if v_uid is null then
    raise exception 'authentication_required';
  end if;

  select p.app_role, p.account_status
    into v_role, v_status
  from public.profiles p
  where p.id = v_uid;

  if v_role <> 'resident' or v_status <> 'active' then
    raise exception 'active_resident_account_required';
  end if;

  select jsonb_build_object(
    'can_manage_members', false,
    'can_accept_household_invitation', false,
    'units',
      coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'id', u.id,
            'unit_code', u.block_name || ' / ' || u.floor_label || ' / ' || u.unit_number,
            'status', case when u.is_active then 'ACTIVE' else 'INACTIVE' end
          ) order by u.block_name, u.floor_label, u.unit_number
        )
        from public.unit_memberships m
        join public.residential_units u on u.id = m.unit_id
        where m.user_id = v_uid and m.is_active
      ), '[]'::jsonb),
    'members',
      coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'id', p.id,
            'display_name', p.full_name,
            'role', 'Resident',
            'unit_id', m.unit_id,
            'unit_code', u.block_name || ' / ' || u.floor_label || ' / ' || u.unit_number
          ) order by p.full_name
        )
        from public.unit_memberships m
        join public.profiles p on p.id = m.user_id
        join public.residential_units u on u.id = m.unit_id
        where m.is_active
          and p.app_role = 'resident'
          and p.account_status = 'active'
          and m.unit_id in (
            select mine.unit_id
            from public.unit_memberships mine
            where mine.user_id = v_uid and mine.is_active
          )
      ), '[]'::jsonb),
    'invitations', '[]'::jsonb
  ) into v_result;

  return v_result;
end;
$function$;

revoke all on function public.resident_get_household_overview() from public, anon;
grant execute on function public.resident_get_household_overview() to authenticated;

-- Legacy member-management invitations remain stored for history but cannot be
-- created, accepted, or revoked through resident-facing RPC endpoints.
revoke all on function public.resident_revoke_household_invitation(uuid) from public, anon, authenticated;


-- Preserve a Resident's own parcel and collection history after a Unit change.
-- An Owner is identified by recipient_user_id; a Delegate still needs an active
-- same-Unit membership and a currently active share.
drop policy if exists parcels_read_owner_or_active_share_or_staff on public.parcels;
create policy parcels_read_owner_or_active_share_or_staff
on public.parcels
for select
to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or (
    (select app_private.is_active_resident())
    and recipient_user_id = (select auth.uid())
    and exists (
      select 1 from public.profiles profile
      where profile.id = (select auth.uid())
        and profile.account_status = 'active'
    )
  )
  or (
    (select app_private.is_active_resident())
    and exists (
      select 1
      from public.profiles profile
      join public.unit_memberships m
        on m.user_id = profile.id
       and m.unit_id = parcels.unit_id
       and m.is_active
      join public.parcel_shares s
        on s.shared_with_user_id = profile.id
       and s.parcel_id = parcels.id
       and s.status = 'active'
      where profile.id = (select auth.uid())
        and profile.account_status = 'active'
    )
  )
);

drop policy if exists collections_read_owner_or_active_share_or_staff on public.parcel_collections;
create policy collections_read_owner_or_active_share_or_staff
on public.parcel_collections
for select
to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or exists (
    select 1
    from public.parcels p
    join public.profiles profile on profile.id = (select auth.uid())
    where p.id = parcel_collections.parcel_id
      and (select app_private.is_active_resident())
      and profile.account_status = 'active'
      and (
        p.recipient_user_id = (select auth.uid())
        or exists (
          select 1
          from public.parcel_shares s
          join public.unit_memberships m
            on m.user_id = s.shared_with_user_id
           and m.unit_id = p.unit_id
           and m.is_active
          where s.parcel_id = p.id
            and s.shared_with_user_id = (select auth.uid())
            and s.status = 'active'
        )
      )
  )
);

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
    where id = p_parcel_id and status <> 'collected'
  ) then
    raise exception 'parcel_not_awaiting_collection';
  end if;

  -- Owner remains entitled to their own parcel even after a Unit transfer.
  return query
  select p.id, p.full_name, 'owner'::text
  from public.parcels parcel
  join public.profiles p on p.id = parcel.recipient_user_id
  where parcel.id = p_parcel_id
    and parcel.recipient_user_id is not null
    and p.app_role = 'resident'
    and p.account_status = 'active';

  -- Delegates must remain active members of the parcel's current Unit.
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
    and s.status = 'active'
    and p.app_role = 'resident'
    and p.account_status = 'active';
end;
$function$;

revoke all on function public.guard_list_parcel_collectors(uuid) from public, anon;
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
  v_is_owner boolean;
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

  v_is_owner := v_cred.credential_type = 'owner'
    and v_parcel.recipient_user_id = p_collector_user_id;

  if v_cred.credential_type = 'owner' and not v_is_owner then
    raise exception 'parcel_owner_mismatch';
  end if;

  if v_cred.credential_type = 'delegate' then
    if not exists (
      select 1
      from public.unit_memberships m
      where m.user_id = p_collector_user_id
        and m.unit_id = v_parcel.unit_id
        and m.is_active
    ) then
      raise exception 'delegate_not_active_member_of_parcel_unit';
    end if;

    if not exists (
      select 1 from public.parcel_shares s
      where s.parcel_id = p_parcel_id
        and s.shared_with_user_id = p_collector_user_id
        and s.owner_user_id = v_parcel.recipient_user_id
        and s.status = 'active'
    ) then
      raise exception 'delegate_share_inactive';
    end if;
  end if;

  if extensions.crypt(p_otp, v_cred.otp_hash) <> v_cred.otp_hash then
    update public.parcel_collection_credentials
       set failed_attempts = case
             -- A completed lockout starts a fresh five-attempt window.
             when locked_until is not null and locked_until <= now() then 1
             else least(failed_attempts + 1, 5)
           end,
           locked_until = case
             when (
               case
                 when locked_until is not null and locked_until <= now() then 1
                 else failed_attempts + 1
               end
             ) >= 5 then now() + interval '15 minutes'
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

  update public.parcels
     set status = 'collected',
         collected_at = now(),
         collected_by = p_collector_user_id,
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
    jsonb_build_object('collector_user_id', p_collector_user_id, 'credential_type', v_cred.credential_type)
  );

  return v_collection;
end;
$function$;

revoke all on function public.guard_verify_parcel_collection_otp(uuid, uuid, text) from public, anon;
grant execute on function public.guard_verify_parcel_collection_otp(uuid, uuid, text) to authenticated;

-- Retire every old Resident approval / Primary-member management endpoint.
revoke all on function public.admin_approve_resident_to_unit(uuid, uuid) from public, anon, authenticated;
revoke all on function public.admin_approve_existing_household_member(uuid) from public, anon, authenticated;
revoke all on function public.admin_assign_primary_resident(uuid, uuid) from public, anon, authenticated;
revoke all on function public.admin_change_primary_resident(uuid, uuid) from public, anon, authenticated;
revoke all on function public.resident_revoke_household_member(uuid, uuid) from public, anon, authenticated;
revoke all on function public.resident_invite_household_member(uuid, text, integer) from public, anon, authenticated;
revoke all on function public.resident_accept_household_invitation(text) from public, anon, authenticated;
revoke all on function public.resident_revoke_household_invitation(uuid) from public, anon, authenticated;
revoke all on function public.validate_resident_registration_key(uuid, text) from public, anon, authenticated;


-- Staff can assign a previously unassigned parcel to exactly one active Resident.
-- The notification is created only after the server has validated Unit membership.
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
    and p.status in ('received','notified')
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
         recipient_name = v_owner_name,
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

revoke all on function public.guard_assign_parcel_owner(uuid, uuid) from public, anon;
grant execute on function public.guard_assign_parcel_owner(uuid, uuid) to authenticated;


-- Keep the Resident revoke flow private and notify only the former Delegate.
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
     set status = 'revoked', revoked_at = now()
   where id = p_share_id
     and owner_user_id = v_uid
     and status = 'active'
   returning parcel_id, shared_with_user_id
   into v_parcel_id, v_delegate;

  if v_parcel_id is null then
    raise exception 'active_share_not_found';
  end if;

  update public.parcel_collection_credentials
     set revoked_at = now()
   where parcel_id = v_parcel_id
     and authorized_user_id = v_delegate
     and credential_type = 'delegate'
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

revoke all on function public.resident_revoke_parcel_share(uuid) from public, anon;
grant execute on function public.resident_revoke_parcel_share(uuid) to authenticated;

-- Unit member listing is label-only and has no Primary/Member ordering or privileges.
create or replace function public.guard_list_unit_residents(p_unit_id uuid)
returns table(user_id uuid, full_name text, membership_role text)
language plpgsql
security definer
set search_path = ''
stable
as $function$
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'staff_required';
  end if;

  if not exists (
    select 1 from public.residential_units where id = p_unit_id and is_active
  ) then
    raise exception 'unit_not_found_or_inactive';
  end if;

  return query
  select p.id, p.full_name, 'Resident'::text
  from public.unit_memberships m
  join public.profiles p on p.id = m.user_id
  where m.unit_id = p_unit_id
    and m.is_active
    and p.app_role = 'resident'
    and p.account_status = 'active'
  order by p.full_name;
end;
$function$;

revoke all on function public.guard_list_unit_residents(uuid) from public, anon;
grant execute on function public.guard_list_unit_residents(uuid) to authenticated;


-- Resident Owner can inspect every active share on their own parcel.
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
  select s.id, s.shared_with_user_id, p.full_name, s.status::text, s.created_at
  from public.parcel_shares s
  join public.profiles p on p.id = s.shared_with_user_id
  where s.parcel_id = p_parcel_id
  order by s.created_at desc;
end;
$function$;

revoke all on function public.resident_list_parcel_shares(uuid) from public, anon;
grant execute on function public.resident_list_parcel_shares(uuid) to authenticated;


-- Parcel notifications are private inbox items. Even Admin can only read their own
-- recipient rows through the notification Inbox; business oversight uses parcel records.
drop policy if exists notifications_read_own on public.parcel_notifications;
create policy notifications_read_own
on public.parcel_notifications
for select
to authenticated
using (recipient_user_id = (select auth.uid()));

-- Authenticated users may only mark their own notification as read.
revoke update on public.parcel_notifications from public, anon, authenticated;
grant update (read_at) on public.parcel_notifications to authenticated;


-- Re-enable the safe Parcel Receiving RPC after the foundation migration has
-- revoked the legacy OTP-returning implementation. Guard never receives OTP plaintext.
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
    v_name := 'Unassigned';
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
    unit_id, received_by, recipient_name, recipient_user_id,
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
    case when p_recipient_user_id is null then 'unassigned_parcel_registered' else 'parcel_registered_for_resident' end,
    'parcel',
    v_id::text,
    jsonb_build_object('unit_id', p_unit_id, 'recipient_user_id', p_recipient_user_id)
  );

  return query select v_id, null::text, null::timestamptz;
end;
$function$;

revoke all on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text) from public, anon;
grant execute on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text) to authenticated;

-- Re-enable safe Parcel Sharing. The Delegate generates their own OTP after login;
-- the Owner never receives or learns the Delegate's plaintext code.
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

  insert into public.parcel_shares(
    parcel_id, owner_user_id, shared_with_user_id, status, revoked_at
  )
  values (p_parcel_id, v_uid, p_shared_with_user_id, 'active', null)
  on conflict (parcel_id, shared_with_user_id) do update
    set status = 'active', revoked_at = null
  returning id into v_share_id;

  insert into public.parcel_notifications(
    parcel_id, recipient_user_id, notification_type, title, message
  )
  values (
    p_parcel_id, p_shared_with_user_id, 'parcel_shared', 'Parcel shared with you',
    'A household member shared a parcel with you. Open CVPMS to generate your personal collection code.'
  );

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    v_uid, 'parcel_shared_with_household_member', 'parcel_share', v_share_id::text,
    jsonb_build_object('parcel_id', p_parcel_id, 'delegate_user_id', p_shared_with_user_id)
  );

  return query select v_share_id, null::text, null::timestamptz;
end;
$function$;

revoke all on function public.resident_share_parcel(uuid, uuid) from public, anon;
grant execute on function public.resident_share_parcel(uuid, uuid) to authenticated;
