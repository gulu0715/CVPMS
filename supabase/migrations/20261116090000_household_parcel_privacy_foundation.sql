-- Confirmed CVPMS household privacy foundation.
-- Additive only: legacy invitation and parcel credential data are retained.
-- Do not apply until the matching registration/parcel Edge Functions are deployed.

alter table app_private.registration_access_keys
  add column if not exists unit_id uuid references public.residential_units(id) on delete restrict;

create unique index if not exists registration_access_keys_one_active_per_unit
  on app_private.registration_access_keys(unit_id)
  where is_active and unit_id is not null;

create unique index if not exists registration_access_keys_unique_active_hash
  on app_private.registration_access_keys(key_hash)
  where is_active;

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
    and extensions.crypt(trim(p_unit_access_key), k.key_hash) = k.key_hash
  limit 1;
$function$;

revoke all on function public.resolve_unit_access_key(text) from public;
grant execute on function public.resolve_unit_access_key(text) to anon, authenticated;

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
create policy parcels_read_owner_or_active_share_or_staff
on public.parcels
for select
to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or recipient_user_id = (select auth.uid())
  or exists (
    select 1 from public.parcel_shares s
    where s.parcel_id = parcels.id
      and s.shared_with_user_id = (select auth.uid())
      and s.status = 'active'
  )
);

drop policy if exists collections_read_staff_or_unit on public.parcel_collections;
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
grant insert, update on public.parcel_shares to authenticated;

comment on column public.parcels.recipient_user_id is
  'Resident owner of this parcel. NULL means staff-only/unassigned; never infer owner from Unit membership.';
comment on table public.parcel_shares is
  'Per-parcel, revocable visibility and delegated collection authorization.';
comment on table public.parcel_collection_credentials is
  'Independent hashed one-time collection OTP per authorized Resident (owner or delegate).';
