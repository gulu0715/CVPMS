-- CVPMS 23-entity 3NF refactor — Phase 1
-- Add normalized role/actor relationship entities while preserving the current
-- PostgREST/API columns. This migration is additive and is NOT a production
-- deployment. Later phases will move canonical FKs and retire compatibility
-- columns only after the Android/API contract has been migrated and tested.

begin;

-- ---------------------------------------------------------------------------
-- 1. Stable target identifiers. Existing "id" columns remain in place for the
--    current Android API and existing FK graph. Named target identifiers are
--    unique aliases in this compatibility phase.
-- ---------------------------------------------------------------------------

alter table public.profiles
  add column if not exists profiles_id uuid not null default gen_random_uuid();

create unique index if not exists uq_profiles_profiles_id
  on public.profiles (profiles_id);

alter table public.residential_units
  add column if not exists residential_units_id uuid
  generated always as (id) stored;
create unique index if not exists uq_residential_units_target_id
  on public.residential_units (residential_units_id);

alter table public.unit_memberships
  add column if not exists unit_memberships_id uuid
  generated always as (id) stored;
create unique index if not exists uq_unit_memberships_target_id
  on public.unit_memberships (unit_memberships_id);

alter table public.visitor_pre_approvals
  add column if not exists visitor_pre_approvals_id uuid
  generated always as (id) stored;
create unique index if not exists uq_visitor_pre_approvals_target_id
  on public.visitor_pre_approvals (visitor_pre_approvals_id);

alter table public.visitor_passes
  add column if not exists visitor_passes_id uuid
  generated always as (id) stored;
create unique index if not exists uq_visitor_passes_target_id
  on public.visitor_passes (visitor_passes_id);

alter table public.visitor_records
  add column if not exists visitor_records_id uuid
  generated always as (id) stored;
create unique index if not exists uq_visitor_records_target_id
  on public.visitor_records (visitor_records_id);

alter table public.parcels
  add column if not exists parcels_id uuid
  generated always as (id) stored;
create unique index if not exists uq_parcels_target_id
  on public.parcels (parcels_id);

alter table public.parcel_collection_credentials
  add column if not exists parcel_collection_credentials_id uuid
  generated always as (id) stored;
create unique index if not exists uq_parcel_collection_credentials_target_id
  on public.parcel_collection_credentials (parcel_collection_credentials_id);

alter table public.parcel_collections
  add column if not exists parcel_collections_id uuid
  generated always as (id) stored;
create unique index if not exists uq_parcel_collections_target_id
  on public.parcel_collections (parcel_collections_id);

alter table public.parcel_notifications
  add column if not exists parcel_notifications_id uuid
  generated always as (id) stored;
create unique index if not exists uq_parcel_notifications_target_id
  on public.parcel_notifications (parcel_notifications_id);

alter table public.parcel_shares
  add column if not exists parcel_shares_id uuid
  generated always as (id) stored;
create unique index if not exists uq_parcel_shares_target_id
  on public.parcel_shares (parcel_shares_id);

alter table public.user_notifications
  add column if not exists user_notifications_id uuid
  generated always as (id) stored;
create unique index if not exists uq_user_notifications_target_id
  on public.user_notifications (user_notifications_id);

alter table public.audit_logs
  add column if not exists audit_logs_id bigint
  generated always as (id) stored;
create unique index if not exists uq_audit_logs_target_id
  on public.audit_logs (audit_logs_id);

alter table app_private.registration_access_keys
  add column if not exists registration_access_keys_id uuid
  generated always as (id) stored;
create unique index if not exists uq_registration_access_keys_target_id
  on app_private.registration_access_keys (registration_access_keys_id);

-- The old limiter uses IPFingerprint as its primary key. Add the target
-- surrogate first; changing the real primary key is deliberately deferred
-- until the RPC contract has moved away from ON CONFLICT (ip_fingerprint).
alter table app_private.unit_access_key_rate_limits
  add column if not exists unit_access_key_rate_limits_id uuid
  not null default gen_random_uuid();
create unique index if not exists uq_unit_access_key_rate_limits_target_id
  on app_private.unit_access_key_rate_limits (unit_access_key_rate_limits_id);

comment on column public.profiles.profiles_id is
  'Target CVPMS profile identifier. Unique in Phase 1; profiles.id remains the legacy Auth UUID/API key until the FK migration phase.';
comment on column public.visitor_records.visitor_records_id is
  'Target entity identifier. Generated from legacy id during the API compatibility phase.';
comment on column public.parcels.parcels_id is
  'Target entity identifier. Generated from legacy id during the API compatibility phase.';
comment on column public.parcel_collections.parcel_collections_id is
  'Target entity identifier. Generated from legacy id during the API compatibility phase.';
comment on column public.parcel_shares.parcel_shares_id is
  'Target entity identifier. Generated from legacy id during the API compatibility phase.';

-- ---------------------------------------------------------------------------
-- 2. The eight normalized relationship entities from the confirmed model.
--    Each one-to-one child relationship has a UNIQUE parent FK.
-- ---------------------------------------------------------------------------

create table public.visitor_record_check_ins (
  visitor_record_check_ins_id uuid primary key default gen_random_uuid(),
  visitor_records_id uuid not null unique
    references public.visitor_records(visitor_records_id) on delete cascade,
  profiles_id uuid not null
    references public.profiles(profiles_id) on delete restrict,
  checked_in_at timestamptz not null default now()
);

create table public.visitor_record_check_outs (
  visitor_record_check_outs_id uuid primary key default gen_random_uuid(),
  visitor_records_id uuid not null unique
    references public.visitor_records(visitor_records_id) on delete cascade,
  profiles_id uuid not null
    references public.profiles(profiles_id) on delete restrict,
  checked_out_at timestamptz not null
);

create table public.parcel_receivers (
  parcel_receivers_id uuid primary key default gen_random_uuid(),
  parcels_id uuid not null unique
    references public.parcels(parcels_id) on delete cascade,
  profiles_id uuid not null
    references public.profiles(profiles_id) on delete restrict
);

create table public.parcel_recipients (
  parcel_recipients_id uuid primary key default gen_random_uuid(),
  parcels_id uuid not null unique
    references public.parcels(parcels_id) on delete cascade,
  profiles_id uuid not null
    references public.profiles(profiles_id) on delete restrict
);

create table public.parcel_collection_collectors (
  parcel_collection_collectors_id uuid primary key default gen_random_uuid(),
  parcel_collections_id uuid not null unique
    references public.parcel_collections(parcel_collections_id) on delete cascade,
  profiles_id uuid not null
    references public.profiles(profiles_id) on delete restrict
);

create table public.parcel_collection_verifiers (
  parcel_collection_verifiers_id uuid primary key default gen_random_uuid(),
  parcel_collections_id uuid not null unique
    references public.parcel_collections(parcel_collections_id) on delete cascade,
  profiles_id uuid not null
    references public.profiles(profiles_id) on delete restrict,
  verified_at timestamptz not null default now()
);

create table public.parcel_share_owners (
  parcel_share_owners_id uuid primary key default gen_random_uuid(),
  parcel_shares_id uuid not null unique
    references public.parcel_shares(parcel_shares_id) on delete cascade,
  profiles_id uuid not null
    references public.profiles(profiles_id) on delete restrict
);

create table public.parcel_share_recipients (
  parcel_share_recipients_id uuid primary key default gen_random_uuid(),
  parcel_shares_id uuid not null unique
    references public.parcel_shares(parcel_shares_id) on delete cascade,
  profiles_id uuid not null
    references public.profiles(profiles_id) on delete restrict
);

comment on table public.visitor_record_check_ins is
  'Normalized check-in actor/time for VisitorRecords. Legacy flattened columns remain as the compatibility write source in Phase 1.';
comment on table public.visitor_record_check_outs is
  'Optional normalized check-out actor/time. No row means the visitor has not checked out.';
comment on table public.parcel_receivers is
  'Normalized staff receiver relationship; one receiver per parcel.';
comment on table public.parcel_recipients is
  'Normalized current parcel Owner. No row means the parcel is staff-only and unassigned.';
comment on table public.parcel_collection_collectors is
  'Normalized actual Resident/Delegate who physically collected the parcel.';
comment on table public.parcel_collection_verifiers is
  'Normalized Guard/Admin verifier and verification timestamp.';
comment on table public.parcel_share_owners is
  'Immutable Owner snapshot for one individual parcel-share grant.';
comment on table public.parcel_share_recipients is
  'One selected Delegate per individual parcel-share grant; supports independent revocation.';

-- Index the profile side of every relationship for joins and referential checks.
create index if not exists ix_vr_check_ins_profiles_id
  on public.visitor_record_check_ins(profiles_id);
create index if not exists ix_vr_check_outs_profiles_id
  on public.visitor_record_check_outs(profiles_id);
create index if not exists ix_parcel_receivers_profiles_id
  on public.parcel_receivers(profiles_id);
create index if not exists ix_parcel_recipients_profiles_id
  on public.parcel_recipients(profiles_id);
create index if not exists ix_parcel_collectors_profiles_id
  on public.parcel_collection_collectors(profiles_id);
create index if not exists ix_parcel_verifiers_profiles_id
  on public.parcel_collection_verifiers(profiles_id);
create index if not exists ix_parcel_share_owners_profiles_id
  on public.parcel_share_owners(profiles_id);
create index if not exists ix_parcel_share_recipients_profiles_id
  on public.parcel_share_recipients(profiles_id);

-- ---------------------------------------------------------------------------
-- 3. Refuse a lossy migration. All legacy actor UUIDs must resolve to Profiles,
--    and visitor checkout actor/time values must be internally consistent.
-- ---------------------------------------------------------------------------

do $$
declare
  v_bad bigint;
begin
  select count(*) into v_bad
  from public.visitor_records vr
  left join public.profiles p on p.id = vr.checked_in_by
  where p.profiles_id is null;
  if v_bad > 0 then
    raise exception 'CVPMS 23-entity refactor stopped: % visitor check-in actor(s) do not resolve to Profiles', v_bad;
  end if;

  select count(*) into v_bad
  from public.visitor_records vr
  left join public.profiles p on p.id = vr.checked_out_by
  where vr.checked_out_by is not null and p.profiles_id is null;
  if v_bad > 0 then
    raise exception 'CVPMS 23-entity refactor stopped: % visitor check-out actor(s) do not resolve to Profiles', v_bad;
  end if;

  select count(*) into v_bad
  from public.visitor_records
  where (checked_out_by is null) <> (checked_out_at is null)
     or (checked_out_at is not null and checked_out_at < checked_in_at);
  if v_bad > 0 then
    raise exception 'CVPMS 23-entity refactor stopped: % visitor check-out row(s) have inconsistent actor/time values', v_bad;
  end if;

  select count(*) into v_bad
  from public.parcels p
  left join public.profiles receiver on receiver.id = p.received_by
  where receiver.profiles_id is null;
  if v_bad > 0 then
    raise exception 'CVPMS 23-entity refactor stopped: % parcel receiver(s) do not resolve to Profiles', v_bad;
  end if;

  select count(*) into v_bad
  from public.parcels p
  left join public.profiles recipient on recipient.id = p.recipient_user_id
  where p.recipient_user_id is not null and recipient.profiles_id is null;
  if v_bad > 0 then
    raise exception 'CVPMS 23-entity refactor stopped: % parcel recipient(s) do not resolve to Profiles', v_bad;
  end if;

  select count(*) into v_bad
  from public.parcel_collections c
  left join public.profiles collector on collector.id = c.collected_by
  left join public.profiles verifier on verifier.id = c.verified_by
  where collector.profiles_id is null or verifier.profiles_id is null;
  if v_bad > 0 then
    raise exception 'CVPMS 23-entity refactor stopped: % collection actor pair(s) do not resolve to Profiles', v_bad;
  end if;

  select count(*) into v_bad
  from public.parcel_shares s
  left join public.profiles owner_profile on owner_profile.id = s.owner_user_id_snapshot
  left join public.profiles recipient_profile on recipient_profile.id = s.shared_with_user_id
  where owner_profile.profiles_id is null
     or recipient_profile.profiles_id is null
     or s.owner_user_id_snapshot = s.shared_with_user_id;
  if v_bad > 0 then
    raise exception 'CVPMS 23-entity refactor stopped: % parcel-share party pair(s) are invalid or unresolved', v_bad;
  end if;
end
$$;

-- ---------------------------------------------------------------------------
-- 4. Backfill historical rows without changing the old API columns.
-- ---------------------------------------------------------------------------

insert into public.visitor_record_check_ins
  (visitor_records_id, profiles_id, checked_in_at)
select vr.visitor_records_id, p.profiles_id, vr.checked_in_at
from public.visitor_records vr
join public.profiles p on p.id = vr.checked_in_by
on conflict (visitor_records_id) do update
set profiles_id = excluded.profiles_id,
    checked_in_at = excluded.checked_in_at;

insert into public.visitor_record_check_outs
  (visitor_records_id, profiles_id, checked_out_at)
select vr.visitor_records_id, p.profiles_id, vr.checked_out_at
from public.visitor_records vr
join public.profiles p on p.id = vr.checked_out_by
where vr.checked_out_by is not null
on conflict (visitor_records_id) do update
set profiles_id = excluded.profiles_id,
    checked_out_at = excluded.checked_out_at;

insert into public.parcel_receivers (parcels_id, profiles_id)
select parcel.parcels_id, receiver.profiles_id
from public.parcels parcel
join public.profiles receiver on receiver.id = parcel.received_by
on conflict (parcels_id) do update
set profiles_id = excluded.profiles_id;

insert into public.parcel_recipients (parcels_id, profiles_id)
select parcel.parcels_id, recipient.profiles_id
from public.parcels parcel
join public.profiles recipient on recipient.id = parcel.recipient_user_id
where parcel.recipient_user_id is not null
on conflict (parcels_id) do update
set profiles_id = excluded.profiles_id;

insert into public.parcel_collection_collectors (parcel_collections_id, profiles_id)
select collection.parcel_collections_id, collector.profiles_id
from public.parcel_collections collection
join public.profiles collector on collector.id = collection.collected_by
on conflict (parcel_collections_id) do update
set profiles_id = excluded.profiles_id;

insert into public.parcel_collection_verifiers
  (parcel_collections_id, profiles_id, verified_at)
select collection.parcel_collections_id, verifier.profiles_id, collection.verified_at
from public.parcel_collections collection
join public.profiles verifier on verifier.id = collection.verified_by
on conflict (parcel_collections_id) do update
set profiles_id = excluded.profiles_id,
    verified_at = excluded.verified_at;

insert into public.parcel_share_owners (parcel_shares_id, profiles_id)
select share.parcel_shares_id, owner_profile.profiles_id
from public.parcel_shares share
join public.profiles owner_profile on owner_profile.id = share.owner_user_id_snapshot
on conflict (parcel_shares_id) do update
set profiles_id = excluded.profiles_id;

insert into public.parcel_share_recipients (parcel_shares_id, profiles_id)
select share.parcel_shares_id, recipient_profile.profiles_id
from public.parcel_shares share
join public.profiles recipient_profile on recipient_profile.id = share.shared_with_user_id
on conflict (parcel_shares_id) do update
set profiles_id = excluded.profiles_id;

-- Fail the migration if a backfill silently skipped any source row.
do $$
declare
  v_source bigint;
  v_target bigint;
begin
  select count(*) into v_source from public.visitor_records;
  select count(*) into v_target from public.visitor_record_check_ins;
  if v_source <> v_target then
    raise exception 'CVPMS backfill mismatch: VisitorRecordCheckIns % <> VisitorRecords %', v_target, v_source;
  end if;

  select count(*) into v_source from public.visitor_records where checked_out_by is not null;
  select count(*) into v_target from public.visitor_record_check_outs;
  if v_source <> v_target then
    raise exception 'CVPMS backfill mismatch: VisitorRecordCheckOuts % <> checked-out VisitorRecords %', v_target, v_source;
  end if;

  select count(*) into v_source from public.parcels;
  select count(*) into v_target from public.parcel_receivers;
  if v_source <> v_target then
    raise exception 'CVPMS backfill mismatch: ParcelReceivers % <> Parcels %', v_target, v_source;
  end if;

  select count(*) into v_source from public.parcels where recipient_user_id is not null;
  select count(*) into v_target from public.parcel_recipients;
  if v_source <> v_target then
    raise exception 'CVPMS backfill mismatch: ParcelRecipients % <> assigned Parcels %', v_target, v_source;
  end if;

  select count(*) into v_source from public.parcel_collections;
  select count(*) into v_target from public.parcel_collection_collectors;
  if v_source <> v_target then
    raise exception 'CVPMS backfill mismatch: ParcelCollectionCollectors % <> ParcelCollections %', v_target, v_source;
  end if;

  select count(*) into v_target from public.parcel_collection_verifiers;
  if v_source <> v_target then
    raise exception 'CVPMS backfill mismatch: ParcelCollectionVerifiers % <> ParcelCollections %', v_target, v_source;
  end if;

  select count(*) into v_source from public.parcel_shares;
  select count(*) into v_target from public.parcel_share_owners;
  if v_source <> v_target then
    raise exception 'CVPMS backfill mismatch: ParcelShareOwners % <> ParcelShares %', v_target, v_source;
  end if;

  select count(*) into v_target from public.parcel_share_recipients;
  if v_source <> v_target then
    raise exception 'CVPMS backfill mismatch: ParcelShareRecipients % <> ParcelShares %', v_target, v_source;
  end if;
end
$$;

-- ---------------------------------------------------------------------------
-- 5. Keep normalized rows synchronized while legacy APIs remain active.
--    These trigger functions are the only write path to the new child tables
--    until the RPC/API migration phase is complete.
-- ---------------------------------------------------------------------------

create or replace function app_private.sync_visitor_record_relationships()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_checkin_profiles_id uuid;
  v_checkout_profiles_id uuid;
begin
  if new.checked_in_by is null and new.checked_in_at is null
     and new.checked_out_by is null and new.checked_out_at is null then
    return new;
  end if;

  select p.profiles_id into v_checkin_profiles_id
  from public.profiles p
  where p.id = new.checked_in_by;

  if v_checkin_profiles_id is null then
    raise exception 'Visitor check-in actor does not resolve to a CVPMS Profile';
  end if;

  insert into public.visitor_record_check_ins
    (visitor_records_id, profiles_id, checked_in_at)
  values
    (new.visitor_records_id, v_checkin_profiles_id, new.checked_in_at)
  on conflict (visitor_records_id) do update
    set profiles_id = excluded.profiles_id,
        checked_in_at = excluded.checked_in_at;

  if (new.checked_out_by is null) <> (new.checked_out_at is null) then
    raise exception 'Visitor check-out actor and timestamp must either both be NULL or both be present';
  end if;

  if new.checked_out_by is null then
    delete from public.visitor_record_check_outs
    where visitor_records_id = new.visitor_records_id;
  else
    select p.profiles_id into v_checkout_profiles_id
    from public.profiles p
    where p.id = new.checked_out_by;

    if v_checkout_profiles_id is null then
      raise exception 'Visitor check-out actor does not resolve to a CVPMS Profile';
    end if;

    if new.checked_out_at < new.checked_in_at then
      raise exception 'Visitor check-out time cannot be earlier than check-in time';
    end if;

    insert into public.visitor_record_check_outs
      (visitor_records_id, profiles_id, checked_out_at)
    values
      (new.visitor_records_id, v_checkout_profiles_id, new.checked_out_at)
    on conflict (visitor_records_id) do update
      set profiles_id = excluded.profiles_id,
          checked_out_at = excluded.checked_out_at;
  end if;

  return new;
end;
$$;

create or replace function app_private.sync_parcel_relationships()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_receiver_profiles_id uuid;
  v_recipient_profiles_id uuid;
begin
  if new.received_by is null then return new; end if;

  select p.profiles_id into v_receiver_profiles_id
  from public.profiles p
  where p.id = new.received_by;

  if v_receiver_profiles_id is null then
    raise exception 'Parcel receiver does not resolve to a CVPMS Profile';
  end if;

  insert into public.parcel_receivers (parcels_id, profiles_id)
  values (new.parcels_id, v_receiver_profiles_id)
  on conflict (parcels_id) do update
    set profiles_id = excluded.profiles_id;

  if new.recipient_user_id is null then
    delete from public.parcel_recipients
    where parcels_id = new.parcels_id;
  else
    select p.profiles_id into v_recipient_profiles_id
    from public.profiles p
    where p.id = new.recipient_user_id;

    if v_recipient_profiles_id is null then
      raise exception 'Parcel recipient does not resolve to a CVPMS Profile';
    end if;

    insert into public.parcel_recipients (parcels_id, profiles_id)
    values (new.parcels_id, v_recipient_profiles_id)
    on conflict (parcels_id) do update
      set profiles_id = excluded.profiles_id;
  end if;

  return new;
end;
$$;

create or replace function app_private.sync_parcel_collection_relationships()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_collector_profiles_id uuid;
  v_verifier_profiles_id uuid;
begin
  if new.collected_by is null and new.verified_by is null and new.verified_at is null then
    return new;
  end if;

  select p.profiles_id into v_collector_profiles_id
  from public.profiles p
  where p.id = new.collected_by;

  select p.profiles_id into v_verifier_profiles_id
  from public.profiles p
  where p.id = new.verified_by;

  if v_collector_profiles_id is null or v_verifier_profiles_id is null then
    raise exception 'Parcel collection collector and verifier must resolve to CVPMS Profiles';
  end if;

  insert into public.parcel_collection_collectors (parcel_collections_id, profiles_id)
  values (new.parcel_collections_id, v_collector_profiles_id)
  on conflict (parcel_collections_id) do update
    set profiles_id = excluded.profiles_id;

  insert into public.parcel_collection_verifiers
    (parcel_collections_id, profiles_id, verified_at)
  values (new.parcel_collections_id, v_verifier_profiles_id, new.verified_at)
  on conflict (parcel_collections_id) do update
    set profiles_id = excluded.profiles_id,
        verified_at = excluded.verified_at;

  return new;
end;
$$;

create or replace function app_private.sync_parcel_share_relationships()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner_profiles_id uuid;
  v_recipient_profiles_id uuid;
begin
  if new.owner_user_id_snapshot is null and new.shared_with_user_id is null then
    return new;
  end if;

  select p.profiles_id into v_owner_profiles_id
  from public.profiles p
  where p.id = new.owner_user_id_snapshot;

  select p.profiles_id into v_recipient_profiles_id
  from public.profiles p
  where p.id = new.shared_with_user_id;

  if v_owner_profiles_id is null
     or v_recipient_profiles_id is null
     or v_owner_profiles_id = v_recipient_profiles_id then
    raise exception 'Parcel share owner and recipient must be two distinct CVPMS Profiles';
  end if;

  insert into public.parcel_share_owners (parcel_shares_id, profiles_id)
  values (new.parcel_shares_id, v_owner_profiles_id)
  on conflict (parcel_shares_id) do update
    set profiles_id = excluded.profiles_id;

  insert into public.parcel_share_recipients (parcel_shares_id, profiles_id)
  values (new.parcel_shares_id, v_recipient_profiles_id)
  on conflict (parcel_shares_id) do update
    set profiles_id = excluded.profiles_id;

  return new;
end;
$$;

drop trigger if exists trg_sync_visitor_record_relationships on public.visitor_records;
create trigger trg_sync_visitor_record_relationships
after insert or update of checked_in_by, checked_in_at, checked_out_by, checked_out_at
on public.visitor_records
for each row execute function app_private.sync_visitor_record_relationships();

drop trigger if exists trg_sync_parcel_relationships on public.parcels;
create trigger trg_sync_parcel_relationships
after insert or update of received_by, recipient_user_id
on public.parcels
for each row execute function app_private.sync_parcel_relationships();

drop trigger if exists trg_sync_parcel_collection_relationships on public.parcel_collections;
create trigger trg_sync_parcel_collection_relationships
after insert or update of collected_by, verified_by, verified_at
on public.parcel_collections
for each row execute function app_private.sync_parcel_collection_relationships();

drop trigger if exists trg_sync_parcel_share_relationships on public.parcel_shares;
create trigger trg_sync_parcel_share_relationships
after insert or update of owner_user_id_snapshot, shared_with_user_id
on public.parcel_shares
for each row execute function app_private.sync_parcel_share_relationships();

-- Trigger functions are not public RPC endpoints.
revoke all on function app_private.sync_visitor_record_relationships() from public, anon, authenticated;
revoke all on function app_private.sync_parcel_relationships() from public, anon, authenticated;
revoke all on function app_private.sync_parcel_collection_relationships() from public, anon, authenticated;
revoke all on function app_private.sync_parcel_share_relationships() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6. Expose relationship rows only through parent-record authorization.
--    The app can read normalized children, but cannot write them directly.
-- ---------------------------------------------------------------------------

-- Parcel access is derived from the canonical split Owner/Delegate relations.
-- Auth user UUIDs remain Profiles.id; normalized child FKs use Profiles.profiles_id.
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
              on membership.user_id = delegate_profile.id
             and membership.unit_id = parcel.unit_id
             and membership.is_active
            where share_row.parcel_id = parcel.id
              and share_row.revoked_at is null
          )
        )
    );
$function$;

revoke all on function app_private.can_access_parcel(uuid, uuid)
  from public, anon, authenticated, service_role;

alter table public.visitor_record_check_ins enable row level security;
alter table public.visitor_record_check_outs enable row level security;
alter table public.parcel_receivers enable row level security;
alter table public.parcel_recipients enable row level security;
alter table public.parcel_collection_collectors enable row level security;
alter table public.parcel_collection_verifiers enable row level security;
alter table public.parcel_share_owners enable row level security;
alter table public.parcel_share_recipients enable row level security;

revoke all on table
  public.visitor_record_check_ins,
  public.visitor_record_check_outs,
  public.parcel_receivers,
  public.parcel_recipients,
  public.parcel_collection_collectors,
  public.parcel_collection_verifiers,
  public.parcel_share_owners,
  public.parcel_share_recipients
from public, anon, service_role;

grant select on table
  public.visitor_record_check_ins,
  public.visitor_record_check_outs,
  public.parcel_receivers,
  public.parcel_recipients,
  public.parcel_collection_collectors,
  public.parcel_collection_verifiers,
  public.parcel_share_owners,
  public.parcel_share_recipients
to authenticated;

drop policy if exists visitor_record_check_ins_read_parent on public.visitor_record_check_ins;
create policy visitor_record_check_ins_read_parent
on public.visitor_record_check_ins for select to authenticated
using (
  exists (
    select 1 from public.visitor_records vr
    where vr.visitor_records_id = visitor_record_check_ins.visitor_records_id
  )
);

drop policy if exists visitor_record_check_outs_read_parent on public.visitor_record_check_outs;
create policy visitor_record_check_outs_read_parent
on public.visitor_record_check_outs for select to authenticated
using (
  exists (
    select 1 from public.visitor_records vr
    where vr.visitor_records_id = visitor_record_check_outs.visitor_records_id
  )
);

drop policy if exists parcel_receivers_read_staff on public.parcel_receivers;
create policy parcel_receivers_read_staff
on public.parcel_receivers for select to authenticated
using (
  (select app_private.is_guard()) or (select app_private.is_admin())
);

drop policy if exists parcel_recipients_read_authorized_parent on public.parcel_recipients;
create policy parcel_recipients_read_authorized_parent
on public.parcel_recipients for select to authenticated
using (
  exists (
    select 1 from public.parcels p
    where p.parcels_id = parcel_recipients.parcels_id
  )
);

drop policy if exists parcel_collection_collectors_read_authorized_parent on public.parcel_collection_collectors;
create policy parcel_collection_collectors_read_authorized_parent
on public.parcel_collection_collectors for select to authenticated
using (
  exists (
    select 1
    from public.parcel_collections c
    where c.parcel_collections_id = parcel_collection_collectors.parcel_collections_id
  )
);

drop policy if exists parcel_collection_verifiers_read_authorized_parent on public.parcel_collection_verifiers;
create policy parcel_collection_verifiers_read_authorized_parent
on public.parcel_collection_verifiers for select to authenticated
using (
  exists (
    select 1
    from public.parcel_collections c
    where c.parcel_collections_id = parcel_collection_verifiers.parcel_collections_id
  )
);

drop policy if exists parcel_share_owners_read_authorized_parent on public.parcel_share_owners;
create policy parcel_share_owners_read_authorized_parent
on public.parcel_share_owners for select to authenticated
using (
  exists (
    select 1 from public.parcel_shares s
    where s.parcel_shares_id = parcel_share_owners.parcel_shares_id
  )
);

drop policy if exists parcel_share_recipients_read_authorized_parent on public.parcel_share_recipients;
create policy parcel_share_recipients_read_authorized_parent
on public.parcel_share_recipients for select to authenticated
using (
  exists (
    select 1 from public.parcel_shares s
    where s.parcel_shares_id = parcel_share_recipients.parcel_shares_id
  )
);

notify pgrst, 'reload schema';

commit;
