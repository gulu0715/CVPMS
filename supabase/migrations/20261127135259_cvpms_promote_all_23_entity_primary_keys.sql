-- CVPMS 23-entity normalization — promote every target identifier to a real PK.
-- Existing legacy API identifiers remain UNIQUE compatibility keys until the
-- Android/RPC migration is complete. No hosted database is touched by this file.

begin;

-- A foreign key may reference a UNIQUE key, not only a PRIMARY KEY. Preserve
-- every inbound FK definition, temporarily detach it from the old PK, promote
-- the target identifier, then restore the original FK exactly.
do $$
begin
  if exists (
    select 1
    from pg_constraint
    where contype = 'f'
      and confrelid = 'public.user_notifications'::regclass
  ) then
    raise exception
      'PK promotion stopped: an inbound FK references UserNotifications. Migrate that dependency explicitly before renaming its legacy id column.';
  end if;
end
$$;

create temporary table cvpms_pk_fk_restore on commit drop as
select
  conrelid as table_oid,
  conname as constraint_name,
  pg_get_constraintdef(oid, true) as constraint_definition
from pg_constraint
where contype = 'f'
  and confrelid = any (array[
    'public.profiles'::regclass::oid,
    'public.residential_units'::regclass::oid,
    'public.unit_memberships'::regclass::oid,
    'public.visitor_pre_approvals'::regclass::oid,
    'public.visitor_passes'::regclass::oid,
    'public.visitor_records'::regclass::oid,
    'public.parcels'::regclass::oid,
    'public.parcel_collection_credentials'::regclass::oid,
    'public.parcel_collections'::regclass::oid,
    'public.parcel_notifications'::regclass::oid,
    'public.parcel_shares'::regclass::oid,
    'public.user_notifications'::regclass::oid,
    'public.audit_logs'::regclass::oid,
    'app_private.registration_access_keys'::regclass::oid,
    'app_private.unit_access_key_rate_limits'::regclass::oid
  ]);

do $$
declare
  v_fk record;
begin
  for v_fk in
    select table_oid, constraint_name
    from pg_temp.cvpms_pk_fk_restore
    order by table_oid::regclass::text, constraint_name
  loop
    execute format(
      'alter table %s drop constraint %I',
      v_fk.table_oid::regclass,
      v_fk.constraint_name
    );
  end loop;
end
$$;

-- Remove the old PK constraints only after every inbound FK has been safely
-- captured. The original identifier values are retained below as UNIQUE keys.
do $$
declare
  v_pk record;
begin
  for v_pk in
    select conrelid, conname
    from pg_constraint
    where contype = 'p'
      and conrelid = any (array[
        'public.profiles'::regclass::oid,
        'public.residential_units'::regclass::oid,
        'public.unit_memberships'::regclass::oid,
        'public.visitor_pre_approvals'::regclass::oid,
        'public.visitor_passes'::regclass::oid,
        'public.visitor_records'::regclass::oid,
        'public.parcels'::regclass::oid,
        'public.parcel_collection_credentials'::regclass::oid,
        'public.parcel_collections'::regclass::oid,
        'public.parcel_notifications'::regclass::oid,
        'public.parcel_shares'::regclass::oid,
        'public.user_notifications'::regclass::oid,
        'public.audit_logs'::regclass::oid,
        'app_private.registration_access_keys'::regclass::oid,
        'app_private.unit_access_key_rate_limits'::regclass::oid
      ])
  loop
    execute format(
      'alter table %s drop constraint %I',
      v_pk.conrelid::regclass,
      v_pk.conname
    );
  end loop;
end
$$;

-- UserNotifications is the one genuine legacy-name collision:
-- old id = notification row ID, old recipient_user_id = Auth user ID.
-- The target model requires user_notifications_id = row PK and id = Auth FK.
alter table public.user_notifications
  drop column user_notifications_id;
alter table public.user_notifications
  rename column id to user_notifications_id;
alter table public.user_notifications
  add column id uuid;

update public.user_notifications
set id = recipient_user_id;

alter table public.user_notifications
  alter column id set not null;

alter table public.user_notifications
  add constraint user_notifications_id_auth_fkey
  foreign key (id) references auth.users(id) on delete cascade;

-- Keep the old direct-API/RPC field while it is still used by historical SQL.
-- It is a compatibility alias only; id is now the target Auth FK.
create or replace function app_private.sync_user_notifications_identity()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if tg_op = 'INSERT' then
    if new.id is null then
      new.id := new.recipient_user_id;
    elsif new.recipient_user_id is null then
      new.recipient_user_id := new.id;
    elsif new.id is distinct from new.recipient_user_id then
      raise exception 'UserNotifications id and recipient_user_id must identify the same Auth user';
    end if;
  else
    if new.id is distinct from old.id
       and new.recipient_user_id is not distinct from old.recipient_user_id then
      new.recipient_user_id := new.id;
    elsif new.recipient_user_id is distinct from old.recipient_user_id
       and new.id is not distinct from old.id then
      new.id := new.recipient_user_id;
    elsif new.id is distinct from new.recipient_user_id then
      raise exception 'UserNotifications id and recipient_user_id must identify the same Auth user';
    end if;
  end if;

  if new.id is null or new.recipient_user_id is null then
    raise exception 'UserNotifications requires an Auth user';
  end if;

  return new;
end;
$function$;

drop trigger if exists trg_sync_user_notifications_identity on public.user_notifications;
create trigger trg_sync_user_notifications_identity
before insert or update of id, recipient_user_id
on public.user_notifications
for each row
execute function app_private.sync_user_notifications_identity();

revoke all on function app_private.sync_user_notifications_identity()
  from public, anon, authenticated, service_role;

-- Target PKs are stored/generated columns. PostgreSQL permits stored generated
-- columns to be indexed; enforce NOT NULL before promoting each unique index.
alter table public.profiles
  alter column profiles_id set not null;
alter table public.residential_units
  alter column residential_units_id set not null;
alter table public.unit_memberships
  alter column unit_memberships_id set not null;
alter table public.visitor_pre_approvals
  alter column visitor_pre_approvals_id set not null;
alter table public.visitor_passes
  alter column visitor_passes_id set not null;
alter table public.visitor_records
  alter column visitor_records_id set not null;
alter table public.parcels
  alter column parcels_id set not null;
alter table public.parcel_collection_credentials
  alter column parcel_collection_credentials_id set not null;
alter table public.parcel_collections
  alter column parcel_collections_id set not null;
alter table public.parcel_notifications
  alter column parcel_notifications_id set not null;
alter table public.parcel_shares
  alter column parcel_shares_id set not null;
alter table public.audit_logs
  alter column audit_logs_id set not null;
alter table app_private.registration_access_keys
  alter column registration_access_keys_id set not null;
alter table app_private.unit_access_key_rate_limits
  alter column unit_access_key_rate_limits_id set not null;

-- Preserve the former PK values as alternate UNIQUE keys so the legacy API and
-- old FK columns remain functional during the transition.
create unique index if not exists uq_profiles_legacy_id
  on public.profiles(id);
create unique index if not exists uq_residential_units_legacy_id
  on public.residential_units(id);
create unique index if not exists uq_unit_memberships_legacy_id
  on public.unit_memberships(id);
create unique index if not exists uq_visitor_pre_approvals_legacy_id
  on public.visitor_pre_approvals(id);
create unique index if not exists uq_visitor_passes_legacy_id
  on public.visitor_passes(id);
create unique index if not exists uq_visitor_records_legacy_id
  on public.visitor_records(id);
create unique index if not exists uq_parcels_legacy_id
  on public.parcels(id);
create unique index if not exists uq_parcel_collection_credentials_legacy_id
  on public.parcel_collection_credentials(id);
create unique index if not exists uq_parcel_collections_legacy_id
  on public.parcel_collections(id);
create unique index if not exists uq_parcel_notifications_legacy_id
  on public.parcel_notifications(id);
create unique index if not exists uq_parcel_shares_legacy_id
  on public.parcel_shares(id);
create unique index if not exists uq_audit_logs_legacy_id
  on public.audit_logs(id);
create unique index if not exists uq_registration_access_keys_legacy_id
  on app_private.registration_access_keys(id);

-- The old limiter used ip_fingerprint as its conflict target. Keep an explicit
-- UNIQUE key so its existing ON CONFLICT (ip_fingerprint) RPC remains valid.
create unique index if not exists uq_unit_access_key_rate_limits_ip_fingerprint
  on app_private.unit_access_key_rate_limits(ip_fingerprint);

-- Promote all 15 existing entities. The 8 new relationship entities already
-- have their own target-named PRIMARY KEYs from Phase 1.
alter table public.profiles
  add constraint profiles_pkey primary key using index uq_profiles_profiles_id;
alter table public.residential_units
  add constraint residential_units_pkey primary key using index uq_residential_units_target_id;
alter table public.unit_memberships
  add constraint unit_memberships_pkey primary key using index uq_unit_memberships_target_id;
alter table public.visitor_pre_approvals
  add constraint visitor_pre_approvals_pkey primary key using index uq_visitor_pre_approvals_target_id;
alter table public.visitor_passes
  add constraint visitor_passes_pkey primary key using index uq_visitor_passes_target_id;
alter table public.visitor_records
  add constraint visitor_records_pkey primary key using index uq_visitor_records_target_id;
alter table public.parcels
  add constraint parcels_pkey primary key using index uq_parcels_target_id;
alter table public.parcel_collection_credentials
  add constraint parcel_collection_credentials_pkey primary key using index uq_parcel_collection_credentials_target_id;
alter table public.parcel_collections
  add constraint parcel_collections_pkey primary key using index uq_parcel_collections_target_id;
alter table public.parcel_notifications
  add constraint parcel_notifications_pkey primary key using index uq_parcel_notifications_target_id;
alter table public.parcel_shares
  add constraint parcel_shares_pkey primary key using index uq_parcel_shares_target_id;
alter table public.user_notifications
  add constraint user_notifications_pkey primary key (user_notifications_id);
alter table public.audit_logs
  add constraint audit_logs_pkey primary key using index uq_audit_logs_target_id;
alter table app_private.registration_access_keys
  add constraint registration_access_keys_pkey primary key using index uq_registration_access_keys_target_id;
alter table app_private.unit_access_key_rate_limits
  add constraint unit_access_key_rate_limits_pkey primary key using index uq_unit_access_key_rate_limits_target_id;

-- The target UserNotifications.id field is the canonical Auth FK. Keep the old
-- recipient_user_id write path synced until the SQL RPC/API transition is done.
drop policy if exists user_notifications_read_own on public.user_notifications;
create policy user_notifications_read_own
  on public.user_notifications for select to authenticated
  using (
    id = (select auth.uid())
    and (select app_private.is_active_resident())
  );

drop policy if exists user_notifications_update_own on public.user_notifications;
create policy user_notifications_update_own
  on public.user_notifications for update to authenticated
  using (
    id = (select auth.uid())
    and (select app_private.is_active_resident())
  )
  with check (
    id = (select auth.uid())
    and (select app_private.is_active_resident())
  );

-- Restore every captured FK with its original action/deferrability/validation.
do $$
declare
  v_fk record;
begin
  for v_fk in
    select table_oid, constraint_name, constraint_definition
    from pg_temp.cvpms_pk_fk_restore
    order by table_oid::regclass::text, constraint_name
  loop
    execute format(
      'alter table %s add constraint %I %s',
      v_fk.table_oid::regclass,
      v_fk.constraint_name,
      v_fk.constraint_definition
    );
  end loop;
end
$$;

comment on column public.profiles.profiles_id is
  'Canonical CVPMS Profiles primary key. profiles.id remains the separate Auth UUID foreign key and a UNIQUE compatibility key.';
comment on column public.user_notifications.user_notifications_id is
  'Canonical UserNotifications row primary key. The id column is the Auth UUID foreign key.';
comment on column public.user_notifications.id is
  'Canonical Auth UUID foreign key to auth.users(id). recipient_user_id is retained temporarily as a synchronized compatibility alias.';
comment on column app_private.unit_access_key_rate_limits.unit_access_key_rate_limits_id is
  'Canonical UnitAccessKeyRateLimits primary key. ip_fingerprint remains UNIQUE for the existing rate-limit upsert contract.';

notify pgrst, 'reload schema';

commit;
