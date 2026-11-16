-- CVPMS unified registration and Unit Access Key rules.
-- Source-only migration: do not apply to the hosted database without a separate deployment approval.
-- This migration intentionally removes the Primary/Member hierarchy while retaining the
-- legacy enum column as a compatibility field. Every active membership is stored as 'member'.

-- Existing rows become equal memberships. No member receives extra privileges by join order.
update public.unit_memberships
set membership_role = 'member'::public.membership_role
where membership_role <> 'member'::public.membership_role;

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
revoke execute on function public.admin_create_unit(text, text, text, text) from public, anon, authenticated;
revoke execute on function public.admin_create_unit(text, text, text) from public, anon, authenticated;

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
  p_max_attempts integer default 20,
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
  v_limit integer := greatest(1, least(coalesce(p_max_attempts, 20), 100));
begin
  if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'service_role_required';
  end if;
  if nullif(trim(p_ip_fingerprint), '') is null then
    raise exception 'ip_fingerprint_required';
  end if;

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
  update public.parcel_shares
     set status = 'revoked', revoked_at = now()
   where status = 'active'
     and (owner_user_id = p_user_id or shared_with_user_id = p_user_id);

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
