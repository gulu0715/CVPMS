-- Confirmed CVPMS household privacy foundation.
-- Additive only: legacy invitation and parcel credential data are retained.
-- Do not apply until the matching registration/parcel Edge Functions are deployed.

alter table app_private.registration_access_keys
  add column if not exists unit_id uuid references public.residential_units(id) on delete restrict;

create unique index if not exists registration_access_keys_one_active_per_unit
  on app_private.registration_access_keys(unit_id)
  where is_active and unit_id is not null;

-- Legacy global development keys are not valid in the Unit-bound model.
update app_private.registration_access_keys
set is_active = false
where is_active and unit_id is null;

-- Bcrypt hashes are salted, so duplicate plaintext keys are checked in the
-- privileged create function rather than by a unique index over key_hash.

create unique index if not exists unit_memberships_one_active_primary_per_unit
  on public.unit_memberships(unit_id)
  where is_active and membership_role = 'primary';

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

-- Existing parcels remain unassigned until a staff member explicitly maps them
-- to a real Resident. They must not become visible to all Unit members.
alter table public.parcels
  add column if not exists recipient_user_id uuid references public.profiles(id) on delete restrict;

create index if not exists parcels_recipient_user_id_idx
  on public.parcels(recipient_user_id, received_at desc);

create table if not exists public.parcel_shares (
  id uuid primary key default gen_random_uuid(),
  parcel_id uuid not null references public.parcels(id) on delete cascade,
  owner_user_id uuid not null references public.profiles(id) on delete cascade,
  shared_with_user_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'active' check (status in ('active','revoked')),
  created_at timestamptz not null default now(),
  revoked_at timestamptz,
  constraint parcel_shares_not_self check (owner_user_id <> shared_with_user_id),
  constraint parcel_shares_unique_grantee unique(parcel_id, shared_with_user_id)
);

create index if not exists parcel_shares_active_grantee_idx
  on public.parcel_shares(shared_with_user_id, parcel_id)
  where status = 'active';

create table if not exists public.parcel_collection_credentials (
  id uuid primary key default gen_random_uuid(),
  parcel_id uuid not null references public.parcels(id) on delete cascade,
  authorized_user_id uuid not null references public.profiles(id) on delete cascade,
  credential_type text not null check (credential_type in ('owner','delegate')),
  otp_hash text not null,
  expires_at timestamptz not null,
  failed_attempts integer not null default 0 check (failed_attempts between 0 and 5),
  locked_until timestamptz,
  used_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references public.profiles(id) on delete set null,
  constraint parcel_collection_credentials_unique_user unique(parcel_id, authorized_user_id)
);

create index if not exists parcel_collection_credentials_active_idx
  on public.parcel_collection_credentials(parcel_id, authorized_user_id)
  where used_at is null and revoked_at is null;

alter table public.parcel_shares enable row level security;
alter table public.parcel_collection_credentials enable row level security;

drop policy if exists parcels_read_staff_or_unit on public.parcels;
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
      select 1 from public.unit_memberships m
      where m.user_id = (select auth.uid())
        and m.unit_id = parcels.unit_id
        and m.is_active
    )
  )
  or (
    (select app_private.is_active_resident())
    and exists (
      select 1
      from public.parcel_shares s
      join public.unit_memberships m
        on m.user_id = s.shared_with_user_id
       and m.unit_id = parcels.unit_id
       and m.is_active
      where s.parcel_id = parcels.id
        and s.shared_with_user_id = (select auth.uid())
        and s.status = 'active'
    )
  )
);

drop policy if exists collections_read_staff_or_unit on public.parcel_collections;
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
    where p.id = parcel_collections.parcel_id
      and (select app_private.is_active_resident())
      and exists (
        select 1 from public.unit_memberships m
        where m.user_id = (select auth.uid())
          and m.unit_id = p.unit_id
          and m.is_active
      )
      and (
        p.recipient_user_id = (select auth.uid())
        or exists (
          select 1 from public.parcel_shares s
          where s.parcel_id = p.id
            and s.shared_with_user_id = (select auth.uid())
            and s.status = 'active'
        )
      )
  )
);

drop policy if exists parcel_shares_read_related on public.parcel_shares;
create policy parcel_shares_read_related
on public.parcel_shares
for select
to authenticated
using (
  owner_user_id = (select auth.uid())
  or shared_with_user_id = (select auth.uid())
  or (select app_private.is_admin())
);

drop policy if exists parcel_shares_owner_insert on public.parcel_shares;
create policy parcel_shares_owner_insert
on public.parcel_shares
for insert
to authenticated
with check (
  owner_user_id = (select auth.uid())
  and exists (
    select 1 from public.parcels p
    join public.unit_memberships owner_membership
      on owner_membership.unit_id = p.unit_id
     and owner_membership.user_id = p.recipient_user_id
     and owner_membership.is_active
    join public.unit_memberships grantee_membership
      on grantee_membership.unit_id = p.unit_id
     and grantee_membership.user_id = parcel_shares.shared_with_user_id
     and grantee_membership.is_active
    where p.id = parcel_shares.parcel_id
      and p.recipient_user_id = (select auth.uid())
  )
);

drop policy if exists parcel_shares_owner_update on public.parcel_shares;
create policy parcel_shares_owner_update
on public.parcel_shares
for update
to authenticated
using (owner_user_id = (select auth.uid()))
with check (owner_user_id = (select auth.uid()));

-- Credentials are never directly readable or writable through PostgREST.
drop policy if exists parcel_collection_credentials_deny_direct_access on public.parcel_collection_credentials;
create policy parcel_collection_credentials_deny_direct_access
on public.parcel_collection_credentials
for all
to authenticated
using (false)
with check (false);

revoke all on public.parcel_collection_credentials from anon, authenticated;
grant select on public.parcel_shares to authenticated;
revoke insert, update, delete on public.parcel_shares from anon, authenticated;
drop policy if exists parcel_shares_owner_insert on public.parcel_shares;
drop policy if exists parcel_shares_owner_update on public.parcel_shares;

comment on column public.parcels.recipient_user_id is
  'Resident owner of this parcel. NULL means staff-only/unassigned; never infer owner from Unit membership.';
comment on table public.parcel_shares is
  'Per-parcel, revocable visibility and delegated collection authorization.';
comment on table public.parcel_collection_credentials is
  'Independent hashed one-time collection OTP per authorized Resident (owner or delegate).';


create or replace function public.resident_assign_unit_after_registration(
  p_user_id uuid,
  p_unit_id uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_role text;
  v_existing_role text;
begin
  if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'service_role_required';
  end if;

  perform 1 from public.residential_units
   where id = p_unit_id and is_active
   for update;
  if not found then raise exception 'unit_not_found_or_inactive'; end if;

  if not exists (
    select 1 from public.profiles
    where id = p_user_id and app_role = 'resident' and account_status = 'active'
  ) then
    raise exception 'active_resident_required';
  end if;

  select membership_role::text into v_existing_role
  from public.unit_memberships
  where unit_id = p_unit_id and user_id = p_user_id and is_active
  limit 1;
  if v_existing_role is not null then return v_existing_role; end if;

  if exists (
    select 1 from public.unit_memberships
    where unit_id = p_unit_id and is_active and membership_role = 'primary'
  ) then
    v_role := 'member';
  else
    v_role := 'primary';
  end if;

  insert into public.unit_memberships(unit_id,user_id,membership_role,is_active)
  values(p_unit_id,p_user_id,v_role::public.membership_role,true);

  return v_role;
end;
$function$;

revoke all on function public.resident_assign_unit_after_registration(uuid,uuid) from public, anon, authenticated;
grant execute on function public.resident_assign_unit_after_registration(uuid,uuid) to service_role;

create or replace function public.admin_create_unit(
  p_block_name text,
  p_unit_number text,
  p_floor_label text,
  p_unit_access_key text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_id uuid;
  v_key text := lower(trim(coalesce(p_unit_access_key,'')));
begin
  if not (select app_private.is_admin()) then raise exception 'admin_required'; end if;
  if nullif(trim(p_block_name),'') is null
     or nullif(trim(p_unit_number),'') is null
     or nullif(trim(p_floor_label),'') is null then
    raise exception 'unit_details_required';
  end if;
  if length(v_key) < 12 then raise exception 'unit_access_key_must_be_at_least_12_characters'; end if;

  -- Serialize duplicate-plaintext checks because bcrypt hashes are salted.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_key, 0));

  if exists (
    select 1 from app_private.registration_access_keys k
    where k.is_active and extensions.crypt(v_key,k.key_hash)=k.key_hash
  ) then raise exception 'unit_access_key_already_in_use'; end if;

  insert into public.residential_units(block_name,unit_number,floor_label)
  values(trim(p_block_name),trim(p_unit_number),trim(p_floor_label))
  returning id into v_id;

  insert into app_private.registration_access_keys(unit_id,key_hash,label,is_active)
  values(v_id,extensions.crypt(v_key,extensions.gen_salt('bf')),
         trim(p_block_name)||' / '||trim(p_floor_label)||' / '||trim(p_unit_number),true);

  insert into public.audit_logs(actor_id,action,entity_type,entity_id)
  values((select auth.uid()),'unit_created_with_access_key','residential_unit',v_id::text);

  return v_id;
end;
$function$;

revoke all on function public.admin_create_unit(text,text,text,text) from public, anon;
grant execute on function public.admin_create_unit(text,text,text,text) to authenticated;
-- Prevent new clients from using the obsolete Unit-without-Key operation.
revoke execute on function public.admin_create_unit(text,text,text) from authenticated;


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
  v_role text;
  v_old_unit record;
begin
  if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'service_role_required';
  end if;
  if not exists (
    select 1 from public.profiles
    where id=p_user_id and app_role='resident' and account_status='active'
  ) then raise exception 'active_resident_required'; end if;

  -- Serialize concurrent Unit changes for this account.
  perform 1 from public.profiles where id=p_user_id for update;

  -- Re-entering the same Unit is a no-op; do not rotate Primary status or revoke shares.
  select membership_role::text into v_role
  from public.unit_memberships
  where user_id=p_user_id and unit_id=p_unit_id and is_active
  limit 1;
  if v_role is not null then return v_role; end if;

  -- Lock all old and target Unit rows in a stable order to serialize membership
  -- promotion with new registrations and other Unit changes.
  perform 1
  from public.residential_units u
  where u.id = p_unit_id
     or u.id in (
       select m.unit_id from public.unit_memberships m
       where m.user_id=p_user_id and m.is_active
     )
  order by u.id
  for update;

  if not exists(select 1 from public.residential_units where id=p_unit_id and is_active) then
    raise exception 'unit_not_found_or_inactive';
  end if;

  -- Remove access grants tied to the previous household before moving membership.
  update public.parcel_shares s
     set status='revoked', revoked_at=now()
   where s.status='active'
     and (s.owner_user_id=p_user_id or s.shared_with_user_id=p_user_id);

  update public.parcel_collection_credentials
     set revoked_at=now()
   where authorized_user_id=p_user_id
     and revoked_at is null and used_at is null;

  -- If this Resident owned parcels, revoke every delegate credential attached
  -- to those old-household parcels as well.
  update public.parcel_collection_credentials c
     set revoked_at=now()
    from public.parcels p
   where p.id=c.parcel_id
     and p.recipient_user_id=p_user_id
     and c.authorized_user_id<>p_user_id
     and c.revoked_at is null and c.used_at is null;

  -- Record each previous Unit so its next-longest-standing active Resident can
  -- become Primary if the departing Resident was the last Primary.
  for v_old_unit in
    select distinct unit_id
    from public.unit_memberships
    where user_id=p_user_id and is_active
  loop
    update public.unit_memberships
       set is_active=false
     where user_id=p_user_id and unit_id=v_old_unit.unit_id and is_active;

    if not exists (
      select 1 from public.unit_memberships
      where unit_id=v_old_unit.unit_id and is_active and membership_role='primary'
    ) then
      update public.unit_memberships
         set membership_role='primary'
       where id = (
         select id from public.unit_memberships
         where unit_id=v_old_unit.unit_id and is_active
         order by joined_at asc, id asc
         limit 1
       );
    end if;
  end loop;

  if exists (
    select 1 from public.unit_memberships
    where unit_id=p_unit_id and is_active and membership_role='primary'
  ) then v_role := 'member'; else v_role := 'primary'; end if;

  insert into public.unit_memberships(unit_id,user_id,membership_role,is_active)
  values(p_unit_id,p_user_id,v_role::public.membership_role)
  on conflict(unit_id,user_id) do update
    set membership_role=excluded.membership_role,is_active=true;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id)
  values(p_user_id,'resident_unit_changed','residential_unit',p_unit_id::text);

  return v_role;
end;
$function$;

revoke all on function public.resident_change_unit_after_key(uuid,uuid) from public, anon, authenticated;
grant execute on function public.resident_change_unit_after_key(uuid,uuid) to service_role;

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
  v_otp text;
  v_exp timestamptz := now() + interval '7 days';
  v_name text;
  v_rand bytea;
  v_num bigint;
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;
  if not exists(select 1 from public.residential_units where id=p_unit_id and is_active) then
    raise exception 'unit_not_found_or_inactive';
  end if;

  select p.full_name into v_name
  from public.profiles p
  join public.unit_memberships m on m.user_id=p.id
  where p.id=p_recipient_user_id
    and p.app_role='resident'
    and p.account_status='active'
    and m.unit_id=p_unit_id and m.is_active
  limit 1;
  if v_name is null then raise exception 'recipient_not_active_member_of_unit'; end if;

  v_rand := extensions.gen_random_bytes(4);
  v_num := get_byte(v_rand,0)::bigint*16777216
         + get_byte(v_rand,1)::bigint*65536
         + get_byte(v_rand,2)::bigint*256
         + get_byte(v_rand,3)::bigint;
  v_otp := lpad((100000 + (v_num % 900000))::text,6,'0');

  insert into public.parcels(
    unit_id,received_by,recipient_name,recipient_user_id,courier_name,
    tracking_reference,description,status
  ) values (
    p_unit_id,(select auth.uid()),v_name,p_recipient_user_id,
    nullif(trim(p_courier_name),''),nullif(trim(p_tracking_reference),''),
    nullif(trim(p_description),''),'notified'
  ) returning id into v_id;

  insert into public.parcel_collection_credentials(
    parcel_id,authorized_user_id,credential_type,otp_hash,expires_at,created_by
  ) values (
    v_id,p_recipient_user_id,'owner',
    extensions.crypt(v_otp,extensions.gen_salt('bf')),v_exp,(select auth.uid())
  );

  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  values(v_id,p_recipient_user_id,'parcel_received','Parcel received',
    'A parcel addressed to you has arrived. Contact security for your collection code.');

  update public.parcels set notified_at=now() where id=v_id;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id)
  values((select auth.uid()),'parcel_registered_for_resident','parcel',v_id::text);

  return query select v_id,v_otp,v_exp;
end;
$function$;

revoke all on function public.guard_register_parcel_for_resident(uuid,uuid,text,text,text) from public, anon;
grant execute on function public.guard_register_parcel_for_resident(uuid,uuid,text,text,text) to authenticated;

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
  v_otp text;
  v_exp timestamptz := now() + interval '7 days';
  v_rand bytea;
  v_num bigint;
begin
  if v_uid is null or not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;
  if v_uid = p_shared_with_user_id then raise exception 'cannot_share_with_self'; end if;

  select unit_id into v_unit_id
  from public.parcels
  where id=p_parcel_id and recipient_user_id=v_uid and status <> 'collected'
  for update;
  if not found then raise exception 'parcel_owner_required_or_already_collected'; end if;

  if not exists (
    select 1 from public.unit_memberships m
    where m.unit_id=v_unit_id and m.user_id=v_uid and m.is_active
  ) then raise exception 'parcel_owner_not_active_member_of_unit'; end if;

  if not exists(
    select 1 from public.unit_memberships m
    join public.profiles p on p.id=m.user_id
    where m.unit_id=v_unit_id and m.user_id=p_shared_with_user_id
      and m.is_active and p.app_role='resident' and p.account_status='active'
  ) then raise exception 'delegate_must_be_active_member_of_same_unit'; end if;

  insert into public.parcel_shares(parcel_id,owner_user_id,shared_with_user_id,status,revoked_at)
  values(p_parcel_id,v_uid,p_shared_with_user_id,'active',null)
  on conflict(parcel_id,shared_with_user_id) do update
    set status='active',revoked_at=null
  returning id into v_share_id;

  v_rand := extensions.gen_random_bytes(4);
  v_num := get_byte(v_rand,0)::bigint*16777216
         + get_byte(v_rand,1)::bigint*65536
         + get_byte(v_rand,2)::bigint*256
         + get_byte(v_rand,3)::bigint;
  v_otp := lpad((100000 + (v_num % 900000))::text,6,'0');

  insert into public.parcel_collection_credentials(
    parcel_id,authorized_user_id,credential_type,otp_hash,expires_at,
    failed_attempts,locked_until,used_at,revoked_at,created_by
  ) values (
    p_parcel_id,p_shared_with_user_id,'delegate',
    extensions.crypt(v_otp,extensions.gen_salt('bf')),v_exp,0,null,null,null,v_uid
  )
  on conflict(parcel_id,authorized_user_id) do update
    set credential_type='delegate',
        otp_hash=excluded.otp_hash,
        expires_at=excluded.expires_at,
        failed_attempts=0,locked_until=null,used_at=null,revoked_at=null,
        created_by=v_uid;

  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  values(p_parcel_id,p_shared_with_user_id,'parcel_shared','Parcel shared with you',
    'A household member shared a parcel with you. Contact the owner for your one-time collection code.');

  insert into public.audit_logs(actor_id,action,entity_type,entity_id)
  values(v_uid,'parcel_shared_with_household_member','parcel_share',v_share_id::text);

  return query select v_share_id,v_otp,v_exp;
end;
$function$;

revoke all on function public.resident_share_parcel(uuid,uuid) from public, anon;
grant execute on function public.resident_share_parcel(uuid,uuid) to authenticated;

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
  update public.parcel_shares
     set status='revoked',revoked_at=now()
   where id=p_share_id and owner_user_id=v_uid and status='active'
   returning parcel_id,shared_with_user_id into v_parcel_id,v_delegate;
  if v_parcel_id is null then raise exception 'active_share_not_found'; end if;

  update public.parcel_collection_credentials
     set revoked_at=now()
   where parcel_id=v_parcel_id and authorized_user_id=v_delegate
     and credential_type='delegate' and used_at is null and revoked_at is null;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id)
  values(v_uid,'parcel_share_revoked','parcel_share',p_share_id::text);
end;
$function$;

revoke all on function public.resident_revoke_parcel_share(uuid) from public, anon;
grant execute on function public.resident_revoke_parcel_share(uuid) to authenticated;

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
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;

  select * into v_parcel from public.parcels where id=p_parcel_id for update;
  if not found then raise exception 'parcel_not_found'; end if;
  if v_parcel.status='collected' then raise exception 'parcel_already_collected'; end if;

  select * into v_cred
  from public.parcel_collection_credentials
  where parcel_id=p_parcel_id and authorized_user_id=p_collector_user_id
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
    join public.unit_memberships m on m.user_id=p.id
    where p.id=p_collector_user_id
      and p.app_role='resident' and p.account_status='active'
      and m.unit_id=v_parcel.unit_id and m.is_active
  ) then raise exception 'collector_not_active_member_of_parcel_unit'; end if;

  if v_cred.credential_type='owner' and v_parcel.recipient_user_id <> p_collector_user_id then
    raise exception 'parcel_owner_mismatch';
  end if;
  if v_cred.credential_type='delegate' and not exists(
    select 1 from public.parcel_shares s
    where s.parcel_id=p_parcel_id and s.shared_with_user_id=p_collector_user_id
      and s.owner_user_id=v_parcel.recipient_user_id and s.status='active'
  ) then raise exception 'delegate_share_inactive'; end if;

  if extensions.crypt(p_otp,v_cred.otp_hash) <> v_cred.otp_hash then
    update public.parcel_collection_credentials
       set failed_attempts=least(failed_attempts+1,5),
           locked_until=case when failed_attempts+1 >= 5 then now()+interval '15 minutes' else null end
     where id=v_cred.id;
    return null;
  end if;

  update public.parcel_collection_credentials set used_at=now() where id=v_cred.id;
  update public.parcel_collection_credentials
     set revoked_at=now()
   where parcel_id=p_parcel_id and id<>v_cred.id
     and used_at is null and revoked_at is null;
  update public.parcels
     set status='collected',collected_at=now(),collected_by=p_collector_user_id,updated_at=now()
   where id=p_parcel_id;

  insert into public.parcel_collections(parcel_id,collected_by,verified_by)
  values(p_parcel_id,p_collector_user_id,(select auth.uid()))
  returning id into v_collection;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id)
  values((select auth.uid()),'parcel_collected_by_authorized_resident','parcel',p_parcel_id::text);

  return v_collection;
end;
$function$;

revoke all on function public.guard_verify_parcel_collection_otp(uuid,uuid,text) from public, anon;
grant execute on function public.guard_verify_parcel_collection_otp(uuid,uuid,text) to authenticated;

-- Tighten update so a share owner cannot rewrite the parcel/grantee relationship.
drop policy if exists parcel_shares_owner_update on public.parcel_shares;
create policy parcel_shares_owner_update
on public.parcel_shares
for update
to authenticated
using (owner_user_id = (select auth.uid()))
with check (
  owner_user_id = (select auth.uid())
  and exists (
    select 1 from public.parcels p
    join public.unit_memberships m
      on m.unit_id=p.unit_id and m.user_id=parcel_shares.shared_with_user_id and m.is_active
    where p.id=parcel_shares.parcel_id and p.recipient_user_id=(select auth.uid())
  )
);

-- The old unit-wide parcel intake/OTP RPCs must not remain as a privacy bypass.
revoke execute on function public.guard_register_parcel(uuid,text,text,text,text) from public, anon, authenticated;
revoke execute on function public.guard_verify_parcel_otp(uuid,text) from public, anon, authenticated;

create or replace function public.guard_list_unit_residents(p_unit_id uuid)
returns table(user_id uuid, full_name text, membership_role text)
language plpgsql
security definer
set search_path = ''
stable
as $function$
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;
  if not exists(select 1 from public.residential_units where id=p_unit_id and is_active) then
    raise exception 'unit_not_found_or_inactive';
  end if;
  return query
  select p.id,p.full_name,m.membership_role::text
  from public.unit_memberships m
  join public.profiles p on p.id=m.user_id
  where m.unit_id=p_unit_id and m.is_active
    and p.app_role='resident' and p.account_status='active'
  order by case when m.membership_role='primary' then 0 else 1 end,p.full_name;
end;
$function$;

revoke all on function public.guard_list_unit_residents(uuid) from public, anon;
grant execute on function public.guard_list_unit_residents(uuid) to authenticated;

-- A revoked parcel share should notify its former delegate without restoring access.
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
  update public.parcel_shares
     set status='revoked',revoked_at=now()
   where id=p_share_id and owner_user_id=v_uid and status='active'
   returning parcel_id,shared_with_user_id into v_parcel_id,v_delegate;
  if v_parcel_id is null then raise exception 'active_share_not_found'; end if;

  update public.parcel_collection_credentials
     set revoked_at=now()
   where parcel_id=v_parcel_id and authorized_user_id=v_delegate
     and credential_type='delegate' and used_at is null and revoked_at is null;

  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  values(v_parcel_id,v_delegate,'parcel_share_revoked','Parcel sharing revoked',
    'The parcel owner has revoked your access to this parcel.');

  insert into public.audit_logs(actor_id,action,entity_type,entity_id)
  values(v_uid,'parcel_share_revoked','parcel_share',p_share_id::text);
end;
$function$;

revoke all on function public.resident_revoke_parcel_share(uuid) from public, anon;
grant execute on function public.resident_revoke_parcel_share(uuid) to authenticated;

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
  if not exists(select 1 from public.parcels where id=p_parcel_id and status <> 'collected') then
    raise exception 'parcel_not_awaiting_collection';
  end if;
  return query
  select p.id,p.full_name,'owner'::text
  from public.parcels parcel
  join public.profiles p on p.id=parcel.recipient_user_id
  join public.unit_memberships m on m.user_id=p.id and m.unit_id=parcel.unit_id and m.is_active
  where parcel.id=p_parcel_id
    and parcel.recipient_user_id is not null
    and p.app_role='resident' and p.account_status='active'
  union all
  select p.id,p.full_name,'delegate'::text
  from public.parcel_shares s
  join public.parcels parcel on parcel.id=s.parcel_id
  join public.profiles p on p.id=s.shared_with_user_id
  join public.unit_memberships m on m.user_id=p.id and m.unit_id=parcel.unit_id and m.is_active
  where s.parcel_id=p_parcel_id and s.status='active'
    and p.app_role='resident' and p.account_status='active';
end;
$function$;

revoke all on function public.guard_list_parcel_collectors(uuid) from public, anon;
grant execute on function public.guard_list_parcel_collectors(uuid) to authenticated;

-- Retire invitation-token onboarding; Unit Access Key registration is the sole
-- supported household association path after this migration.
revoke execute on function public.resident_invite_household_member(uuid,text,integer) from public, anon, authenticated;
revoke execute on function public.resident_accept_household_invitation(text) from public, anon, authenticated;

-- Retire the former global-key validator. The Unit Access Key resolver is now
-- the only supported registration-key validation entry point.
revoke execute on function public.validate_resident_registration_key(uuid,text) from public, anon, authenticated;


-- Fail closed during the two-migration cutover. The following legacy entry points
-- disclose OTPs or preserve approval/invitation/Primary behavior. The unified second
-- migration recreates safe replacements and grants only the required role access.
revoke all on function public.admin_create_unit(text, text, text) from public, anon, authenticated;
revoke all on function public.admin_create_unit(text, text, text, text) from public, anon, authenticated;
revoke all on function public.guard_register_parcel_for_resident(uuid, uuid, text, text, text) from public, anon, authenticated;
revoke all on function public.guard_register_parcel(uuid, text, text, text, text) from public, anon, authenticated;
revoke all on function public.guard_verify_parcel_otp(uuid, text) from public, anon, authenticated;
revoke all on function public.resident_share_parcel(uuid, uuid) from public, anon, authenticated;
revoke all on function public.resident_revoke_parcel_share(uuid) from public, anon, authenticated;
revoke all on function public.resident_get_household_overview() from public, anon, authenticated;
revoke all on function public.admin_approve_resident_to_unit(uuid, uuid) from public, anon, authenticated;
revoke all on function public.admin_approve_existing_household_member(uuid) from public, anon, authenticated;
revoke all on function public.admin_assign_primary_resident(uuid, uuid) from public, anon, authenticated;
revoke all on function public.admin_change_primary_resident(uuid, uuid) from public, anon, authenticated;
revoke all on function public.resident_revoke_household_member(uuid, uuid) from public, anon, authenticated;
revoke all on function public.resident_invite_household_member(uuid, text, integer) from public, anon, authenticated;
revoke all on function public.resident_accept_household_invitation(text) from public, anon, authenticated;
revoke all on function public.resident_revoke_household_invitation(uuid) from public, anon, authenticated;
revoke all on function public.validate_resident_registration_key(uuid, text) from public, anon, authenticated;

-- Notifications are private inbox items from the beginning of the cutover.
drop policy if exists notifications_read_own on public.parcel_notifications;
create policy notifications_read_own
on public.parcel_notifications
for select
to authenticated
using (recipient_user_id = (select auth.uid()));

-- Authenticated users may only mark their own notification as read.
revoke update on public.parcel_notifications from public, anon, authenticated;
grant update (read_at) on public.parcel_notifications to authenticated;
