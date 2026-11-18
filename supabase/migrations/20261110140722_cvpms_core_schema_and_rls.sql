-- CVPMS recovered core schema snapshot for deterministic local reconstruction.
--
-- The original SQL text for historical versions 20261110140722 through
-- 20261110141101 was executed against hosted Supabase but was not committed
-- to any Git branch. This file reconstructs the cumulative post-core schema
-- from read-only catalog metadata and pg_get_functiondef() output.
--
-- IMPORTANT:
--   * This migration is the source-of-truth baseline for fresh local CI only.
--   * It contains schema and routine definitions, never production row data.
--   * The hosted project already records this version as applied. Do not
--     re-apply or deploy this snapshot to the hosted project.
--   * Historical versions 2-8 are represented by explicit no-op marker files;
--     their cumulative schema effects are included here so local replay starts
--     from the same post-core schema that hosted migrations had reached.

create extension if not exists pgcrypto with schema extensions;

create schema if not exists app_private;
grant usage on schema public to anon, authenticated, service_role;
grant usage on schema app_private to authenticated, service_role;
grant usage on schema extensions to anon, authenticated, service_role;

-- Domain enums recorded in the hosted Postgres catalog.
create type public.account_status as enum ('pending', 'active', 'rejected', 'suspended');
create type public.app_role as enum ('admin', 'guard', 'resident');
create type public.invitation_status as enum ('pending', 'accepted', 'revoked', 'expired');
create type public.membership_role as enum ('primary', 'member');
create type public.parcel_status as enum ('received', 'notified', 'collected', 'returned');
create type public.preapproval_status as enum ('pending', 'approved', 'rejected', 'cancelled', 'expired');
create type public.visitor_status as enum ('checked_in', 'checked_out');

-- Auth-linked account profile.
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  phone text,
  app_role public.app_role not null default 'resident',
  account_status public.account_status not null default 'pending',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.residential_units (
  id uuid primary key default gen_random_uuid(),
  block_name text not null,
  unit_number text not null,
  floor_label text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint residential_units_block_name_unit_number_key unique (block_name, unit_number)
);

create table public.unit_memberships (
  id uuid primary key default gen_random_uuid(),
  unit_id uuid not null references public.residential_units(id) on delete restrict,
  user_id uuid not null references public.profiles(id) on delete cascade,
  membership_role public.membership_role not null default 'member',
  is_active boolean not null default true,
  joined_at timestamptz not null default now(),
  constraint unit_memberships_unit_id_user_id_key unique (unit_id, user_id)
);

create table public.household_invitations (
  id uuid primary key default gen_random_uuid(),
  unit_id uuid not null references public.residential_units(id) on delete cascade,
  invited_by uuid not null references public.profiles(id) on delete restrict,
  invitee_email text not null,
  token_hash text not null,
  status public.invitation_status not null default 'pending',
  expires_at timestamptz not null,
  accepted_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  constraint household_invitations_token_hash_key unique (token_hash)
);

create table public.visitor_pre_approvals (
  id uuid primary key default gen_random_uuid(),
  unit_id uuid not null references public.residential_units(id) on delete restrict,
  created_by uuid not null references public.profiles(id) on delete restrict,
  visitor_name text not null,
  visitor_phone text,
  visitor_vehicle_no text,
  expected_at timestamptz not null,
  expires_at timestamptz not null,
  status public.preapproval_status not null default 'pending',
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint visitor_pre_approvals_check check (expires_at > (expected_at - interval '1 day'))
);

create table public.visitor_passes (
  id uuid primary key default gen_random_uuid(),
  preapproval_id uuid not null unique references public.visitor_pre_approvals(id) on delete cascade,
  token_hash text not null unique,
  expires_at timestamptz not null,
  used_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.visitor_records (
  id uuid primary key default gen_random_uuid(),
  preapproval_id uuid references public.visitor_pre_approvals(id) on delete set null,
  unit_id uuid references public.residential_units(id) on delete set null,
  visitor_name text not null,
  visitor_phone text,
  visitor_vehicle_no text,
  entry_method text not null check (entry_method = any (array['qr'::text, 'walk_in'::text])),
  checked_in_by uuid not null references public.profiles(id) on delete restrict,
  checked_in_at timestamptz not null default now(),
  checked_out_by uuid references public.profiles(id) on delete set null,
  checked_out_at timestamptz,
  status public.visitor_status not null default 'checked_in',
  notes text,
  constraint visitor_records_check check (checked_out_at is null or checked_out_at >= checked_in_at)
);

create table public.parcels (
  id uuid primary key default gen_random_uuid(),
  unit_id uuid not null references public.residential_units(id) on delete restrict,
  received_by uuid not null references public.profiles(id) on delete restrict,
  recipient_name text not null,
  courier_name text,
  tracking_reference text,
  description text,
  status public.parcel_status not null default 'received',
  received_at timestamptz not null default now(),
  notified_at timestamptz,
  collected_at timestamptz,
  collected_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Legacy one-OTP-per-parcel store. New source migrations add the per-owner /
-- per-delegate credential model without deleting this historical structure.
create table public.parcel_credentials (
  parcel_id uuid primary key references public.parcels(id) on delete cascade,
  otp_hash text not null,
  expires_at timestamptz not null,
  failed_attempts integer not null default 0 check (failed_attempts >= 0 and failed_attempts <= 5),
  locked_until timestamptz,
  used_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.parcel_notifications (
  id uuid primary key default gen_random_uuid(),
  parcel_id uuid not null references public.parcels(id) on delete cascade,
  recipient_user_id uuid not null references public.profiles(id) on delete cascade,
  notification_type text not null default 'parcel_received',
  title text not null,
  message text not null,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.parcel_collections (
  id uuid primary key default gen_random_uuid(),
  parcel_id uuid not null unique references public.parcels(id) on delete restrict,
  collected_by uuid not null references public.profiles(id) on delete restrict,
  verified_by uuid not null references public.profiles(id) on delete restrict,
  verified_at timestamptz not null default now()
);

create table public.audit_logs (
  id bigint generated by default as identity primary key,
  actor_id uuid references public.profiles(id) on delete set null,
  action text not null,
  entity_type text not null,
  entity_id text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

-- The original private schema begins with key storage in migration 12.
-- The helper functions below are intentionally kept in app_private.
create or replace function app_private.current_role()
returns public.app_role
language sql
stable
security definer
set search_path = ''
as $function$
  select p.app_role
  from public.profiles p
  where p.id = (select auth.uid())
    and p.account_status = 'active'
$function$;

create or replace function app_private.is_active_resident()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select coalesce(app_private.current_role() = 'resident'::public.app_role, false)
$function$;

create or replace function app_private.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select coalesce(app_private.current_role() = 'admin'::public.app_role, false)
$function$;

create or replace function app_private.is_guard()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select coalesce(app_private.current_role() = 'guard'::public.app_role, false)
$function$;

create or replace function app_private.is_unit_member(p_unit_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1
    from public.unit_memberships m
    where m.unit_id = p_unit_id
      and m.user_id = (select auth.uid())
      and m.is_active
  )
$function$;

create or replace function app_private.is_unit_primary(p_unit_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1
    from public.unit_memberships m
    where m.unit_id = p_unit_id
      and m.user_id = (select auth.uid())
      and m.is_active
      and m.membership_role = 'primary'
  )
$function$;

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  new.updated_at = now();
  return new;
end;
$function$;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  insert into public.profiles(id, full_name, phone, app_role, account_status)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', ''),
    coalesce(new.phone, new.raw_user_meta_data ->> 'phone'),
    'resident',
    'pending'
  );
  return new;
end;
$function$;

create or replace function public.admin_set_user_access(
  p_user_id uuid,
  p_role public.app_role,
  p_status public.account_status
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  update public.profiles
  set app_role = p_role, account_status = p_status, updated_at = now()
  where id = p_user_id;

  if not found then
    raise exception 'profile_not_found';
  end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    (select auth.uid()), 'user_access_updated', 'profile', p_user_id::text,
    jsonb_build_object('role', p_role, 'status', p_status)
  );
end;
$function$;

create or replace function public.admin_create_unit(
  p_block_name text,
  p_unit_number text,
  p_floor_label text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_id uuid;
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  insert into public.residential_units(block_name, unit_number, floor_label)
  values (trim(p_block_name), trim(p_unit_number), nullif(trim(p_floor_label), ''))
  returning id into v_id;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'unit_created', 'residential_unit', v_id::text);

  return v_id;
end;
$function$;

create or replace function public.admin_update_unit(
  p_unit_id uuid,
  p_block_name text,
  p_unit_number text,
  p_floor_label text,
  p_is_active boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  update public.residential_units
  set block_name = trim(p_block_name),
      unit_number = trim(p_unit_number),
      floor_label = nullif(trim(p_floor_label), ''),
      is_active = p_is_active,
      updated_at = now()
  where id = p_unit_id;

  if not found then
    raise exception 'unit_not_found';
  end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    (select auth.uid()), 'unit_updated', 'residential_unit', p_unit_id::text,
    jsonb_build_object('is_active', p_is_active)
  );
end;
$function$;

create or replace function public.admin_assign_primary_resident(p_unit_id uuid, p_user_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_membership uuid;
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  if not exists (
    select 1 from public.profiles
    where id = p_user_id and app_role = 'resident' and account_status = 'active'
  ) then
    raise exception 'active_resident_required';
  end if;

  if exists (
    select 1 from public.unit_memberships
    where unit_id = p_unit_id and membership_role = 'primary' and is_active
  ) then
    raise exception 'unit_already_has_primary_resident';
  end if;

  insert into public.unit_memberships(unit_id, user_id, membership_role, is_active)
  values (p_unit_id, p_user_id, 'primary', true)
  returning id into v_membership;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    (select auth.uid()), 'primary_resident_assigned', 'unit_membership', v_membership::text,
    jsonb_build_object('unit_id', p_unit_id, 'user_id', p_user_id)
  );
  return v_membership;
end;
$function$;

create or replace function public.admin_change_primary_resident(p_unit_id uuid, p_new_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  if not exists (
    select 1 from public.profiles
    where id = p_new_user_id and app_role = 'resident' and account_status = 'active'
  ) then
    raise exception 'active_resident_required';
  end if;

  update public.unit_memberships
  set membership_role = 'member'
  where unit_id = p_unit_id and membership_role = 'primary' and is_active;

  insert into public.unit_memberships(unit_id, user_id, membership_role, is_active)
  values (p_unit_id, p_new_user_id, 'primary', true)
  on conflict (unit_id, user_id)
  do update set membership_role = 'primary', is_active = true;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    (select auth.uid()), 'primary_resident_changed', 'residential_unit', p_unit_id::text,
    jsonb_build_object('new_primary_user_id', p_new_user_id)
  );
end;
$function$;

create or replace function public.resident_accept_household_invitation(p_token text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_inv public.household_invitations%rowtype;
  v_email text;
  v_uid uuid := (select auth.uid());
  v_status public.account_status;
  v_role public.app_role;
begin
  if v_uid is null then
    raise exception 'authentication_required';
  end if;

  select lower(u.email), p.account_status, p.app_role
  into v_email, v_status, v_role
  from auth.users u
  join public.profiles p on p.id = u.id
  where u.id = v_uid;

  if v_role <> 'resident' or v_status not in ('pending', 'active') then
    raise exception 'resident_account_required';
  end if;

  select * into v_inv
  from public.household_invitations
  where token_hash = encode(extensions.digest(p_token, 'sha256'), 'hex')
  for update;

  if not found or v_inv.status <> 'pending' or v_inv.expires_at <= now() then
    raise exception 'invitation_invalid_or_expired';
  end if;
  if v_inv.invitee_email <> v_email then
    raise exception 'invitation_email_mismatch';
  end if;

  insert into public.unit_memberships(unit_id, user_id, membership_role)
  values (v_inv.unit_id, v_uid, 'member')
  on conflict (unit_id, user_id)
  do update set is_active = true, membership_role = 'member';

  update public.household_invitations
  set status = 'accepted', accepted_by = v_uid
  where id = v_inv.id;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values (v_uid, 'household_invitation_accepted', 'household_invitation', v_inv.id::text);

  return v_inv.unit_id;
end;
$function$;

create or replace function public.resident_invite_household_member(
  p_unit_id uuid,
  p_invitee_email text,
  p_valid_days integer default 7
)
returns table(invitation_id uuid, invitation_token text, expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_token text;
  v_id uuid;
  v_exp timestamptz;
begin
  if not (select app_private.is_active_resident())
     or not (select app_private.is_unit_primary(p_unit_id)) then
    raise exception 'primary_resident_required';
  end if;
  if p_valid_days < 1 or p_valid_days > 14 then
    raise exception 'invalid_validity';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_exp := now() + make_interval(days => p_valid_days);

  insert into public.household_invitations(unit_id, invited_by, invitee_email, token_hash, expires_at)
  values (
    p_unit_id, (select auth.uid()), lower(trim(p_invitee_email)),
    encode(extensions.digest(v_token, 'sha256'), 'hex'), v_exp
  )
  returning id into v_id;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'household_invitation_created', 'household_invitation', v_id::text);

  return query select v_id, v_token, v_exp;
end;
$function$;

create or replace function public.resident_revoke_household_invitation(p_invitation_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;

  update public.household_invitations i
  set status = 'revoked'
  where i.id = p_invitation_id
    and i.invited_by = (select auth.uid())
    and i.status = 'pending'
    and exists (
      select 1 from public.unit_memberships m
      where m.unit_id = i.unit_id
        and m.user_id = (select auth.uid())
        and m.is_active
        and m.membership_role = 'primary'
    );

  if not found then
    raise exception 'invitation_not_found_or_not_revokeable';
  end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values (
    (select auth.uid()), 'household_invitation_revoked',
    'household_invitation', p_invitation_id::text
  );
end;
$function$;

create or replace function public.resident_revoke_household_member(p_unit_id uuid, p_member_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not (select app_private.is_active_resident())
     or not (select app_private.is_unit_primary(p_unit_id)) then
    raise exception 'primary_resident_required';
  end if;

  update public.unit_memberships
  set is_active = false
  where unit_id = p_unit_id
    and user_id = p_member_user_id
    and membership_role = 'member'
    and is_active;

  if not found then
    raise exception 'household_member_not_found';
  end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    (select auth.uid()), 'household_member_revoked', 'unit_membership', p_unit_id::text,
    jsonb_build_object('member_user_id', p_member_user_id)
  );
end;
$function$;

create or replace function public.resident_get_household_overview()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := (select auth.uid());
  v_email text;
  v_role public.app_role;
  v_status public.account_status;
  v_result jsonb;
begin
  if v_uid is null then
    raise exception 'authentication_required';
  end if;

  select lower(u.email), p.app_role, p.account_status
  into v_email, v_role, v_status
  from auth.users u
  join public.profiles p on p.id = u.id
  where u.id = v_uid;

  if v_role <> 'resident' or v_status not in ('pending', 'active') then
    raise exception 'resident_account_required';
  end if;

  select jsonb_build_object(
    'can_manage_members',
      exists (
        select 1 from public.unit_memberships m
        where m.user_id = v_uid and m.is_active and m.membership_role = 'primary'
      ),
    'can_accept_household_invitation',
      exists (
        select 1 from public.household_invitations i
        where lower(i.invitee_email) = v_email
          and i.status = 'pending' and i.expires_at > now()
      ),
    'units',
      coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', u.id,
          'unit_code', u.block_name || ' / ' || u.unit_number,
          'status', case when u.is_active then 'ACTIVE' else 'INACTIVE' end
        ) order by u.block_name, u.unit_number)
        from public.unit_memberships m
        join public.residential_units u on u.id = m.unit_id
        where m.user_id = v_uid and m.is_active
      ), '[]'::jsonb),
    'members',
      coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', p.id,
          'display_name', p.full_name,
          'role', upper(m.membership_role::text),
          'unit_id', m.unit_id,
          'unit_code', u.block_name || ' / ' || u.unit_number
        ) order by (m.membership_role = 'primary') desc, p.full_name)
        from public.unit_memberships m
        join public.profiles p on p.id = m.user_id
        join public.residential_units u on u.id = m.unit_id
        where m.is_active
          and m.unit_id in (
            select mine.unit_id from public.unit_memberships mine
            where mine.user_id = v_uid and mine.is_active
          )
      ), '[]'::jsonb),
    'invitations',
      coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', i.id,
          'invitee_email', i.invitee_email,
          'status', upper(i.status::text),
          'expires_at', i.expires_at,
          'unit_id', i.unit_id,
          'unit_code', u.block_name || ' / ' || u.unit_number
        ) order by i.created_at desc)
        from public.household_invitations i
        join public.residential_units u on u.id = i.unit_id
        where (
          (i.invited_by = v_uid and exists (
            select 1 from public.unit_memberships own
            where own.unit_id = i.unit_id
              and own.user_id = v_uid
              and own.is_active
              and own.membership_role = 'primary'
          ))
          or (lower(i.invitee_email) = v_email and i.status = 'pending' and i.expires_at > now())
        )
      ), '[]'::jsonb)
  ) into v_result;

  return v_result;
end;
$function$;

create or replace function public.resident_create_visitor_preapproval(
  p_unit_id uuid,
  p_visitor_name text,
  p_visitor_phone text,
  p_vehicle_no text,
  p_expected_at timestamptz,
  p_expires_at timestamptz,
  p_notes text default null
)
returns table(preapproval_id uuid, qr_token text, qr_expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_id uuid;
  v_token text;
begin
  if not (select app_private.is_active_resident())
     or not (select app_private.is_unit_member(p_unit_id)) then
    raise exception 'unit_membership_required';
  end if;
  if p_expires_at <= now() or p_expires_at <= p_expected_at then
    raise exception 'invalid_expiry';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');

  insert into public.visitor_pre_approvals(
    unit_id, created_by, visitor_name, visitor_phone, visitor_vehicle_no,
    expected_at, expires_at, status, notes
  )
  values (
    p_unit_id, (select auth.uid()), trim(p_visitor_name),
    nullif(trim(p_visitor_phone), ''), nullif(trim(p_vehicle_no), ''),
    p_expected_at, p_expires_at, 'approved', p_notes
  )
  returning id into v_id;

  insert into public.visitor_passes(preapproval_id, token_hash, expires_at)
  values (v_id, encode(extensions.digest(v_token, 'sha256'), 'hex'), p_expires_at);

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'visitor_preapproval_created', 'visitor_preapproval', v_id::text);

  return query select v_id, v_token, p_expires_at;
end;
$function$;

create or replace function public.resident_cancel_visitor_preapproval(p_preapproval_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  update public.visitor_pre_approvals
  set status = 'cancelled', updated_at = now()
  where id = p_preapproval_id
    and created_by = (select auth.uid())
    and status = 'approved';

  if not found then
    raise exception 'preapproval_not_found_or_not_cancellable';
  end if;

  update public.visitor_passes
  set used_at = coalesce(used_at, now())
  where preapproval_id = p_preapproval_id;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values (
    (select auth.uid()), 'visitor_preapproval_cancelled',
    'visitor_preapproval', p_preapproval_id::text
  );
end;
$function$;

create or replace function public.guard_validate_visitor_qr(p_qr_token text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_pass public.visitor_passes%rowtype;
  v_pre public.visitor_pre_approvals%rowtype;
  v_record uuid;
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;

  select * into v_pass
  from public.visitor_passes
  where token_hash = encode(extensions.digest(p_qr_token, 'sha256'), 'hex')
  for update;

  if not found or v_pass.used_at is not null or v_pass.expires_at <= now() then
    raise exception 'qr_invalid_expired_or_used';
  end if;

  select * into v_pre
  from public.visitor_pre_approvals
  where id = v_pass.preapproval_id;

  if v_pre.status <> 'approved' then
    raise exception 'preapproval_not_approved';
  end if;

  update public.visitor_passes set used_at = now() where id = v_pass.id;

  insert into public.visitor_records(
    preapproval_id, unit_id, visitor_name, visitor_phone, visitor_vehicle_no,
    entry_method, checked_in_by
  )
  values (
    v_pre.id, v_pre.unit_id, v_pre.visitor_name, v_pre.visitor_phone,
    v_pre.visitor_vehicle_no, 'qr', (select auth.uid())
  )
  returning id into v_record;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'visitor_qr_validated', 'visitor_record', v_record::text);

  return v_record;
end;
$function$;

create or replace function public.guard_register_walk_in(
  p_unit_id uuid,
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

  insert into public.visitor_records(
    unit_id, visitor_name, visitor_phone, visitor_vehicle_no,
    entry_method, checked_in_by, notes
  )
  values (
    p_unit_id, trim(p_visitor_name), nullif(trim(p_visitor_phone), ''),
    nullif(trim(p_vehicle_no), ''), 'walk_in', (select auth.uid()), p_notes
  )
  returning id into v_id;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'visitor_walk_in_registered', 'visitor_record', v_id::text);
  return v_id;
end;
$function$;

create or replace function public.guard_check_out_visitor(p_record_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;

  update public.visitor_records
  set status = 'checked_out', checked_out_at = now(), checked_out_by = (select auth.uid())
  where id = p_record_id and status = 'checked_in';

  if not found then
    raise exception 'visitor_not_checked_in_or_not_found';
  end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'visitor_checked_out', 'visitor_record', p_record_id::text);
end;
$function$;

create or replace function public.guard_register_parcel(
  p_unit_id uuid,
  p_recipient_name text,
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
  v_otp text;
  v_exp timestamptz;
  v_member record;
  v_rand bytea;
  v_num bigint;
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;
  if not exists (
    select 1 from public.residential_units where id = p_unit_id and is_active
  ) then
    raise exception 'unit_not_found_or_inactive';
  end if;
  if nullif(trim(p_recipient_name), '') is null then
    raise exception 'recipient_name_required';
  end if;

  v_rand := extensions.gen_random_bytes(4);
  v_num := get_byte(v_rand, 0)::bigint * 16777216
         + get_byte(v_rand, 1)::bigint * 65536
         + get_byte(v_rand, 2)::bigint * 256
         + get_byte(v_rand, 3)::bigint;
  v_otp := lpad((100000 + (v_num % 900000))::text, 6, '0');
  v_exp := now() + interval '7 days';

  insert into public.parcels(
    unit_id, received_by, recipient_name, courier_name,
    tracking_reference, description, status
  )
  values (
    p_unit_id, (select auth.uid()), trim(p_recipient_name),
    nullif(trim(p_courier_name), ''), nullif(trim(p_tracking_reference), ''),
    nullif(trim(p_description), ''), 'notified'
  )
  returning id into v_id;

  insert into public.parcel_credentials(parcel_id, otp_hash, expires_at)
  values (v_id, extensions.crypt(v_otp, extensions.gen_salt('bf')), v_exp);

  for v_member in
    select user_id from public.unit_memberships
    where unit_id = p_unit_id and is_active
  loop
    insert into public.parcel_notifications(parcel_id, recipient_user_id, title, message)
    values (
      v_id, v_member.user_id, 'Parcel received',
      'A parcel for your unit has arrived. Use the collection OTP provided by security to collect it.'
    );
  end loop;

  update public.parcels set notified_at = now() where id = v_id;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'parcel_registered', 'parcel', v_id::text);

  return query select v_id, v_otp, v_exp;
end;
$function$;

create or replace function public.guard_verify_parcel_otp(p_parcel_id uuid, p_otp text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_cred public.parcel_credentials%rowtype;
  v_parcel public.parcels%rowtype;
  v_collection uuid;
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;

  select * into v_cred
  from public.parcel_credentials
  where parcel_id = p_parcel_id
  for update;
  if not found then
    raise exception 'credential_not_found';
  end if;
  if v_cred.used_at is not null then
    raise exception 'otp_already_used';
  end if;
  if v_cred.expires_at <= now() then
    raise exception 'otp_expired';
  end if;
  if v_cred.locked_until is not null and v_cred.locked_until > now() then
    raise exception 'otp_temporarily_locked';
  end if;

  -- A lockout is a cool-down, not a permanent lock: allow a fresh five attempts
  -- once the 15-minute lock period has elapsed.
  if v_cred.locked_until is not null and v_cred.locked_until <= now() then
    update public.parcel_credentials
    set failed_attempts = 0, locked_until = null
    where parcel_id = p_parcel_id;
    v_cred.failed_attempts := 0;
    v_cred.locked_until := null;
  end if;

  if extensions.crypt(p_otp, v_cred.otp_hash) <> v_cred.otp_hash then
    update public.parcel_credentials
    set failed_attempts = least(failed_attempts + 1, 5),
        locked_until = case when failed_attempts + 1 >= 5 then now() + interval '15 minutes' else null end
    where parcel_id = p_parcel_id;
    return null;
  end if;

  select * into v_parcel
  from public.parcels
  where id = p_parcel_id
  for update;
  if v_parcel.status = 'collected' then
    raise exception 'parcel_already_collected';
  end if;

  update public.parcel_credentials set used_at = now() where parcel_id = p_parcel_id;
  update public.parcels
  set status = 'collected', collected_at = now(),
      collected_by = (select auth.uid()), updated_at = now()
  where id = p_parcel_id;

  insert into public.parcel_collections(parcel_id, collected_by, verified_by)
  values (p_parcel_id, (select auth.uid()), (select auth.uid()))
  returning id into v_collection;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'parcel_collected', 'parcel', p_parcel_id::text);

  return v_collection;
end;
$function$;

-- Indices recovered from pg_indexes on the hosted schema.
create index idx_audit_actor on public.audit_logs(actor_id);
create index idx_audit_created on public.audit_logs(created_at desc);
create index idx_household_accepted_by on public.household_invitations(accepted_by);
create index idx_household_invited_by on public.household_invitations(invited_by);
create index idx_household_unit on public.household_invitations(unit_id);
create index idx_collections_collected_by on public.parcel_collections(collected_by);
create index idx_collections_verified_by on public.parcel_collections(verified_by);
create index idx_notifications_parcel on public.parcel_notifications(parcel_id);
create index idx_notifications_user_date on public.parcel_notifications(recipient_user_id, created_at desc);
create index idx_parcels_collected_by on public.parcels(collected_by);
create index idx_parcels_received_by on public.parcels(received_by);
create index idx_parcels_unit_status on public.parcels(unit_id, status, received_at desc);
create index idx_memberships_unit on public.unit_memberships(unit_id, is_active);
create index idx_memberships_user on public.unit_memberships(user_id, is_active);
create unique index uq_one_active_primary_per_unit
  on public.unit_memberships(unit_id)
  where membership_role = 'primary' and is_active;
create index idx_preapprovals_created_by on public.visitor_pre_approvals(created_by);
create index idx_preapprovals_unit_date on public.visitor_pre_approvals(unit_id, expected_at);
create index idx_visitors_checked_in_by on public.visitor_records(checked_in_by);
create index idx_visitors_checked_out_by on public.visitor_records(checked_out_by);
create index idx_visitors_preapproval on public.visitor_records(preapproval_id);
create index idx_visitors_unit_status on public.visitor_records(unit_id, status, checked_in_at desc);

-- Updated-at and Auth profile triggers.
create trigger trg_profiles_updated_at before update on public.profiles
for each row execute function public.set_updated_at();
create trigger trg_units_updated_at before update on public.residential_units
for each row execute function public.set_updated_at();
create trigger trg_preapprovals_updated_at before update on public.visitor_pre_approvals
for each row execute function public.set_updated_at();
create trigger trg_parcels_updated_at before update on public.parcels
for each row execute function public.set_updated_at();
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

-- Baseline permissions: app data is read through RLS; business writes go through RPC.
alter table public.profiles enable row level security;
alter table public.residential_units enable row level security;
alter table public.unit_memberships enable row level security;
alter table public.household_invitations enable row level security;
alter table public.visitor_pre_approvals enable row level security;
alter table public.visitor_passes enable row level security;
alter table public.visitor_records enable row level security;
alter table public.parcels enable row level security;
alter table public.parcel_credentials enable row level security;
alter table public.parcel_notifications enable row level security;
alter table public.parcel_collections enable row level security;
alter table public.audit_logs enable row level security;

create policy profiles_read_self_or_admin on public.profiles
for select to authenticated
using (id = (select auth.uid()) or (select app_private.is_admin()));

create policy profiles_update_self on public.profiles
for update to authenticated
using (id = (select auth.uid()))
with check (id = (select auth.uid()));

create policy units_read_member_or_staff on public.residential_units
for select to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or (select app_private.is_unit_member(id))
);

create policy memberships_read_related on public.unit_memberships
for select to authenticated
using (
  user_id = (select auth.uid())
  or (select app_private.is_admin())
  or (select app_private.is_guard())
  or (select app_private.is_unit_member(unit_id))
);

create policy invitations_read_related on public.household_invitations
for select to authenticated
using (
  invited_by = (select auth.uid())
  or accepted_by = (select auth.uid())
  or (select app_private.is_admin())
);

create policy preapprovals_read_related on public.visitor_pre_approvals
for select to authenticated
using (
  created_by = (select auth.uid())
  or (select app_private.is_admin())
  or (select app_private.is_guard())
  or (select app_private.is_unit_member(unit_id))
);

create policy passes_read_staff_or_owner on public.visitor_passes
for select to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or exists (
    select 1 from public.visitor_pre_approvals v
    where v.id = visitor_passes.preapproval_id
      and v.created_by = (select auth.uid())
  )
);

create policy visitor_records_read_staff_or_unit on public.visitor_records
for select to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or (unit_id is not null and (select app_private.is_unit_member(unit_id)))
);

create policy parcels_read_staff_or_unit on public.parcels
for select to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or (select app_private.is_unit_member(unit_id))
);

create policy parcel_credentials_deny_direct_access on public.parcel_credentials
for all to authenticated
using (false)
with check (false);

create policy notifications_read_own on public.parcel_notifications
for select to authenticated
using (
  recipient_user_id = (select auth.uid())
  or (select app_private.is_admin())
);

create policy notifications_update_own on public.parcel_notifications
for update to authenticated
using (recipient_user_id = (select auth.uid()))
with check (recipient_user_id = (select auth.uid()));

create policy collections_read_staff_or_unit on public.parcel_collections
for select to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or exists (
    select 1 from public.parcels p
    where p.id = parcel_collections.parcel_id
      and (select app_private.is_unit_member(p.unit_id))
  )
);

create policy audit_logs_read_admin on public.audit_logs
for select to authenticated
using ((select app_private.is_admin()));

-- Only the authenticated application can read public rows; writes use SECURITY
-- DEFINER RPCs, whose function privileges are granted below.
grant select on all tables in schema public to authenticated;
grant update (full_name, phone) on public.profiles to authenticated;
grant update (read_at) on public.parcel_notifications to authenticated;
grant all privileges on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to service_role;

grant execute on function app_private.current_role() to authenticated;
grant execute on function app_private.is_active_resident() to authenticated;
grant execute on function app_private.is_admin() to authenticated;
grant execute on function app_private.is_guard() to authenticated;
grant execute on function app_private.is_unit_member(uuid) to authenticated;
grant execute on function app_private.is_unit_primary(uuid) to authenticated;

revoke all on function public.handle_new_user() from public, anon, authenticated;
grant execute on function public.set_updated_at() to authenticated, service_role;

revoke all on function public.admin_set_user_access(uuid, public.app_role, public.account_status) from public, anon;
grant execute on function public.admin_set_user_access(uuid, public.app_role, public.account_status) to authenticated;
revoke all on function public.admin_create_unit(text, text, text) from public, anon;
grant execute on function public.admin_create_unit(text, text, text) to authenticated;
revoke all on function public.admin_update_unit(uuid, text, text, text, boolean) from public, anon;
grant execute on function public.admin_update_unit(uuid, text, text, text, boolean) to authenticated;
revoke all on function public.admin_assign_primary_resident(uuid, uuid) from public, anon;
grant execute on function public.admin_assign_primary_resident(uuid, uuid) to authenticated;
revoke all on function public.admin_change_primary_resident(uuid, uuid) from public, anon;
grant execute on function public.admin_change_primary_resident(uuid, uuid) to authenticated;

revoke all on function public.resident_accept_household_invitation(text) from public, anon;
grant execute on function public.resident_accept_household_invitation(text) to authenticated;
revoke all on function public.resident_invite_household_member(uuid, text, integer) from public, anon;
grant execute on function public.resident_invite_household_member(uuid, text, integer) to authenticated;
revoke all on function public.resident_revoke_household_invitation(uuid) from public, anon;
grant execute on function public.resident_revoke_household_invitation(uuid) to authenticated;
revoke all on function public.resident_revoke_household_member(uuid, uuid) from public, anon;
grant execute on function public.resident_revoke_household_member(uuid, uuid) to authenticated;
revoke all on function public.resident_get_household_overview() from public, anon;
grant execute on function public.resident_get_household_overview() to authenticated;

revoke all on function public.resident_create_visitor_preapproval(uuid, text, text, text, timestamptz, timestamptz, text) from public, anon;
grant execute on function public.resident_create_visitor_preapproval(uuid, text, text, text, timestamptz, timestamptz, text) to authenticated;
revoke all on function public.resident_cancel_visitor_preapproval(uuid) from public, anon;
grant execute on function public.resident_cancel_visitor_preapproval(uuid) to authenticated;
revoke all on function public.guard_validate_visitor_qr(text) from public, anon;
grant execute on function public.guard_validate_visitor_qr(text) to authenticated;
revoke all on function public.guard_register_walk_in(uuid, text, text, text, text) from public, anon;
grant execute on function public.guard_register_walk_in(uuid, text, text, text, text) to authenticated;
revoke all on function public.guard_check_out_visitor(uuid) from public, anon;
grant execute on function public.guard_check_out_visitor(uuid) to authenticated;
revoke all on function public.guard_register_parcel(uuid, text, text, text, text) from public, anon;
grant execute on function public.guard_register_parcel(uuid, text, text, text, text) to authenticated;
revoke all on function public.guard_verify_parcel_otp(uuid, text) from public, anon;
grant execute on function public.guard_verify_parcel_otp(uuid, text) to authenticated;
