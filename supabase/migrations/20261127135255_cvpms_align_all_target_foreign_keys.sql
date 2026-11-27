-- CVPMS 23-entity target foreign-key alignment — compatibility phase
-- All public entity names/columns use the repository's existing lowercase
-- snake_case convention. This migration adds the missing target FK names as
-- constrained aliases and keeps them synchronized from the current API fields.
-- It does not promote new PKs or drop old columns.

begin;

-- FK columns corresponding to the confirmed 23-entity model.
alter table public.unit_memberships
  add column if not exists residential_units_id uuid,
  add column if not exists profiles_id uuid;

alter table public.visitor_pre_approvals
  add column if not exists residential_units_id uuid,
  add column if not exists profiles_id uuid;

alter table public.visitor_passes
  add column if not exists visitor_pre_approvals_id uuid;

alter table public.visitor_records
  add column if not exists visitor_pre_approvals_id uuid,
  add column if not exists residential_units_id uuid;

alter table public.parcels
  add column if not exists residential_units_id uuid;

alter table public.parcel_collection_credentials
  add column if not exists parcels_id uuid,
  add column if not exists profiles_id uuid;

alter table public.parcel_collections
  add column if not exists parcels_id uuid;

alter table public.parcel_notifications
  add column if not exists parcels_id uuid,
  add column if not exists profiles_id uuid;

alter table public.parcel_shares
  add column if not exists parcels_id uuid;

alter table public.audit_logs
  add column if not exists profiles_id uuid;

alter table app_private.registration_access_keys
  add column if not exists residential_units_id uuid;

-- Populate the named FKs from the current, already-constrained API columns.
update public.unit_memberships m
set residential_units_id = u.residential_units_id,
    profiles_id = p.profiles_id
from public.residential_units u, public.profiles p
where u.id = m.unit_id and p.id = m.user_id;

update public.visitor_pre_approvals v
set residential_units_id = u.residential_units_id,
    profiles_id = p.profiles_id
from public.residential_units u, public.profiles p
where u.id = v.unit_id and p.id = v.created_by;

update public.visitor_passes v
set visitor_pre_approvals_id = p.visitor_pre_approvals_id
from public.visitor_pre_approvals p
where p.id = v.preapproval_id;

update public.visitor_records v
set visitor_pre_approvals_id = p.visitor_pre_approvals_id
from public.visitor_pre_approvals p
where v.preapproval_id = p.id;

update public.visitor_records v
set residential_units_id = u.residential_units_id
from public.residential_units u
where v.unit_id = u.id;

update public.parcels p
set residential_units_id = u.residential_units_id
from public.residential_units u
where p.unit_id = u.id;

update public.parcel_collection_credentials c
set parcels_id = p.parcels_id,
    profiles_id = pr.profiles_id
from public.parcels p, public.profiles pr
where p.id = c.parcel_id and pr.id = c.authorized_user_id;

update public.parcel_collections c
set parcels_id = p.parcels_id
from public.parcels p
where p.id = c.parcel_id;

update public.parcel_notifications n
set parcels_id = p.parcels_id,
    profiles_id = pr.profiles_id
from public.parcels p, public.profiles pr
where p.id = n.parcel_id and pr.id = n.recipient_user_id;

update public.parcel_shares s
set parcels_id = p.parcels_id
from public.parcels p
where p.id = s.parcel_id;

update public.audit_logs a
set profiles_id = p.profiles_id
from public.profiles p
where p.id = a.actor_id;

update app_private.registration_access_keys k
set residential_units_id = u.residential_units_id
from public.residential_units u
where u.id = k.unit_id;

-- Abort if a required legacy relationship could not be mapped.
do $$
declare
  v_bad bigint;
begin
  select count(*) into v_bad from public.unit_memberships
  where residential_units_id is null or profiles_id is null;
  if v_bad > 0 then
    raise exception 'Target FK alignment stopped: % UnitMembership relationship(s) were not mapped', v_bad;
  end if;

  select count(*) into v_bad from public.visitor_pre_approvals
  where residential_units_id is null or profiles_id is null;
  if v_bad > 0 then
    raise exception 'Target FK alignment stopped: % VisitorPreApproval relationship(s) were not mapped', v_bad;
  end if;

  select count(*) into v_bad from public.visitor_passes
  where visitor_pre_approvals_id is null;
  if v_bad > 0 then
    raise exception 'Target FK alignment stopped: % VisitorPass relationship(s) were not mapped', v_bad;
  end if;

  select count(*) into v_bad from public.parcels
  where residential_units_id is null;
  if v_bad > 0 then
    raise exception 'Target FK alignment stopped: % Parcel-to-Unit relationship(s) were not mapped', v_bad;
  end if;

  select count(*) into v_bad from public.parcel_collection_credentials
  where parcels_id is null or profiles_id is null;
  if v_bad > 0 then
    raise exception 'Target FK alignment stopped: % ParcelCollectionCredential relationship(s) were not mapped', v_bad;
  end if;

  select count(*) into v_bad from public.parcel_collections
  where parcels_id is null;
  if v_bad > 0 then
    raise exception 'Target FK alignment stopped: % ParcelCollection relationship(s) were not mapped', v_bad;
  end if;

  select count(*) into v_bad from public.parcel_notifications
  where parcels_id is null or profiles_id is null;
  if v_bad > 0 then
    raise exception 'Target FK alignment stopped: % ParcelNotification relationship(s) were not mapped', v_bad;
  end if;

  select count(*) into v_bad from public.parcel_shares
  where parcels_id is null;
  if v_bad > 0 then
    raise exception 'Target FK alignment stopped: % ParcelShare relationship(s) were not mapped', v_bad;
  end if;
end
$$;

alter table public.unit_memberships
  alter column residential_units_id set not null,
  alter column profiles_id set not null;

alter table public.visitor_pre_approvals
  alter column residential_units_id set not null,
  alter column profiles_id set not null;

alter table public.visitor_passes
  alter column visitor_pre_approvals_id set not null;

alter table public.parcels
  alter column residential_units_id set not null;

alter table public.parcel_collection_credentials
  alter column parcels_id set not null,
  alter column profiles_id set not null;

alter table public.parcel_collections
  alter column parcels_id set not null;

alter table public.parcel_notifications
  alter column parcels_id set not null,
  alter column profiles_id set not null;

alter table public.parcel_shares
  alter column parcels_id set not null;

-- Add exact target relationship constraints. Alias FKs are deliberately
-- separate from legacy FKs so both contracts can be verified during transition.
alter table public.unit_memberships
  add constraint unit_memberships_residential_units_id_fkey
    foreign key (residential_units_id)
    references public.residential_units(residential_units_id) on delete restrict,
  add constraint unit_memberships_profiles_id_fkey
    foreign key (profiles_id)
    references public.profiles(profiles_id) on delete cascade;

alter table public.visitor_pre_approvals
  add constraint visitor_pre_approvals_residential_units_id_fkey
    foreign key (residential_units_id)
    references public.residential_units(residential_units_id) on delete restrict,
  add constraint visitor_pre_approvals_profiles_id_fkey
    foreign key (profiles_id)
    references public.profiles(profiles_id) on delete restrict;

alter table public.visitor_passes
  add constraint visitor_passes_visitor_pre_approvals_id_fkey
    foreign key (visitor_pre_approvals_id)
    references public.visitor_pre_approvals(visitor_pre_approvals_id) on delete cascade;

alter table public.visitor_records
  add constraint visitor_records_visitor_pre_approvals_id_fkey
    foreign key (visitor_pre_approvals_id)
    references public.visitor_pre_approvals(visitor_pre_approvals_id) on delete set null,
  add constraint visitor_records_residential_units_id_fkey
    foreign key (residential_units_id)
    references public.residential_units(residential_units_id) on delete set null;

alter table public.parcels
  add constraint parcels_residential_units_id_fkey
    foreign key (residential_units_id)
    references public.residential_units(residential_units_id) on delete restrict;

alter table public.parcel_collection_credentials
  add constraint parcel_collection_credentials_parcels_id_fkey
    foreign key (parcels_id)
    references public.parcels(parcels_id) on delete cascade,
  add constraint parcel_collection_credentials_profiles_id_fkey
    foreign key (profiles_id)
    references public.profiles(profiles_id) on delete cascade;

alter table public.parcel_collections
  add constraint parcel_collections_parcels_id_fkey
    foreign key (parcels_id)
    references public.parcels(parcels_id) on delete restrict;

alter table public.parcel_notifications
  add constraint parcel_notifications_parcels_id_fkey
    foreign key (parcels_id)
    references public.parcels(parcels_id) on delete cascade,
  add constraint parcel_notifications_profiles_id_fkey
    foreign key (profiles_id)
    references public.profiles(profiles_id) on delete cascade;

alter table public.parcel_shares
  add constraint parcel_shares_parcels_id_fkey
    foreign key (parcels_id)
    references public.parcels(parcels_id) on delete cascade;

alter table public.audit_logs
  add constraint audit_logs_profiles_id_fkey
    foreign key (profiles_id)
    references public.profiles(profiles_id) on delete set null;

alter table app_private.registration_access_keys
  add constraint registration_access_keys_residential_units_id_fkey
    foreign key (residential_units_id)
    references public.residential_units(residential_units_id) on delete set null;

create index if not exists ix_unit_memberships_profiles_id
  on public.unit_memberships(profiles_id);
create index if not exists ix_unit_memberships_residential_units_id
  on public.unit_memberships(residential_units_id);
create index if not exists ix_visitor_pre_approvals_profiles_id
  on public.visitor_pre_approvals(profiles_id);
create index if not exists ix_visitor_pre_approvals_residential_units_id
  on public.visitor_pre_approvals(residential_units_id);
create index if not exists ix_visitor_records_residential_units_id
  on public.visitor_records(residential_units_id);
create index if not exists ix_parcels_residential_units_id
  on public.parcels(residential_units_id);
create index if not exists ix_parcel_collection_credentials_profiles_id
  on public.parcel_collection_credentials(profiles_id);
create index if not exists ix_parcel_notifications_profiles_id
  on public.parcel_notifications(profiles_id);
create index if not exists ix_registration_access_keys_residential_units_id
  on app_private.registration_access_keys(residential_units_id);

-- Sync helpers. The existing API columns remain the compatibility write source
-- until Phase 2 changes all RPCs, RLS policies and Android contracts.
create or replace function app_private.sync_unit_memberships_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  select u.residential_units_id into new.residential_units_id
  from public.residential_units u where u.id = new.unit_id;
  select p.profiles_id into new.profiles_id
  from public.profiles p where p.id = new.user_id;
  if new.residential_units_id is null or new.profiles_id is null then
    raise exception 'UnitMembership target relationships could not be resolved';
  end if;
  return new;
end;
$$;

create or replace function app_private.sync_visitor_pre_approvals_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  select u.residential_units_id into new.residential_units_id
  from public.residential_units u where u.id = new.unit_id;
  select p.profiles_id into new.profiles_id
  from public.profiles p where p.id = new.created_by;
  if new.residential_units_id is null or new.profiles_id is null then
    raise exception 'VisitorPreApproval target relationships could not be resolved';
  end if;
  return new;
end;
$$;

create or replace function app_private.sync_visitor_passes_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  select v.visitor_pre_approvals_id into new.visitor_pre_approvals_id
  from public.visitor_pre_approvals v where v.id = new.preapproval_id;
  if new.visitor_pre_approvals_id is null then
    raise exception 'VisitorPass parent VisitorPreApproval could not be resolved';
  end if;
  return new;
end;
$$;

create or replace function app_private.sync_visitor_records_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  new.visitor_pre_approvals_id := null;
  new.residential_units_id := null;
  if new.preapproval_id is not null then
    select v.visitor_pre_approvals_id into new.visitor_pre_approvals_id
    from public.visitor_pre_approvals v where v.id = new.preapproval_id;
    if new.visitor_pre_approvals_id is null then
      raise exception 'VisitorRecord pre-approval could not be resolved';
    end if;
  end if;
  if new.unit_id is not null then
    select u.residential_units_id into new.residential_units_id
    from public.residential_units u where u.id = new.unit_id;
    if new.residential_units_id is null then
      raise exception 'VisitorRecord ResidentialUnit could not be resolved';
    end if;
  end if;
  return new;
end;
$$;

create or replace function app_private.sync_parcels_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  select u.residential_units_id into new.residential_units_id
  from public.residential_units u where u.id = new.unit_id;
  if new.residential_units_id is null then
    raise exception 'Parcel ResidentialUnit could not be resolved';
  end if;
  return new;
end;
$$;

create or replace function app_private.sync_parcel_collection_credentials_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  select p.parcels_id into new.parcels_id
  from public.parcels p where p.id = new.parcel_id;
  select pr.profiles_id into new.profiles_id
  from public.profiles pr where pr.id = new.authorized_user_id;
  if new.parcels_id is null or new.profiles_id is null then
    raise exception 'ParcelCollectionCredential target relationships could not be resolved';
  end if;
  return new;
end;
$$;

create or replace function app_private.sync_parcel_collections_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  select p.parcels_id into new.parcels_id
  from public.parcels p where p.id = new.parcel_id;
  if new.parcels_id is null then
    raise exception 'ParcelCollection parent Parcel could not be resolved';
  end if;
  return new;
end;
$$;

create or replace function app_private.sync_parcel_notifications_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  select p.parcels_id into new.parcels_id
  from public.parcels p where p.id = new.parcel_id;
  select pr.profiles_id into new.profiles_id
  from public.profiles pr where pr.id = new.recipient_user_id;
  if new.parcels_id is null or new.profiles_id is null then
    raise exception 'ParcelNotification target relationships could not be resolved';
  end if;
  return new;
end;
$$;

create or replace function app_private.sync_parcel_shares_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  select p.parcels_id into new.parcels_id
  from public.parcels p where p.id = new.parcel_id;
  if new.parcels_id is null then
    raise exception 'ParcelShare parent Parcel could not be resolved';
  end if;
  return new;
end;
$$;

create or replace function app_private.sync_audit_logs_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  new.profiles_id := null;
  if new.actor_id is not null then
    select p.profiles_id into new.profiles_id
    from public.profiles p where p.id = new.actor_id;
    if new.profiles_id is null then
      raise exception 'AuditLog actor Profile could not be resolved';
    end if;
  end if;
  return new;
end;
$$;

create or replace function app_private.sync_registration_access_keys_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  new.residential_units_id := null;
  if new.unit_id is not null then
    select u.residential_units_id into new.residential_units_id
    from public.residential_units u where u.id = new.unit_id;
    if new.residential_units_id is null then
      raise exception 'RegistrationAccessKey ResidentialUnit could not be resolved';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_unit_memberships_sync_target_fks on public.unit_memberships;
create trigger trg_unit_memberships_sync_target_fks
before insert or update of unit_id, user_id
on public.unit_memberships
for each row execute function app_private.sync_unit_memberships_target_fks();

drop trigger if exists trg_visitor_pre_approvals_sync_target_fks on public.visitor_pre_approvals;
create trigger trg_visitor_pre_approvals_sync_target_fks
before insert or update of unit_id, created_by
on public.visitor_pre_approvals
for each row execute function app_private.sync_visitor_pre_approvals_target_fks();

drop trigger if exists trg_visitor_passes_sync_target_fks on public.visitor_passes;
create trigger trg_visitor_passes_sync_target_fks
before insert or update of preapproval_id
on public.visitor_passes
for each row execute function app_private.sync_visitor_passes_target_fks();

drop trigger if exists trg_visitor_records_sync_target_fks on public.visitor_records;
create trigger trg_visitor_records_sync_target_fks
before insert or update of preapproval_id, unit_id
on public.visitor_records
for each row execute function app_private.sync_visitor_records_target_fks();

drop trigger if exists trg_parcels_sync_target_fks on public.parcels;
create trigger trg_parcels_sync_target_fks
before insert or update of unit_id
on public.parcels
for each row execute function app_private.sync_parcels_target_fks();

drop trigger if exists trg_parcel_collection_credentials_sync_target_fks on public.parcel_collection_credentials;
create trigger trg_parcel_collection_credentials_sync_target_fks
before insert or update of parcel_id, authorized_user_id
on public.parcel_collection_credentials
for each row execute function app_private.sync_parcel_collection_credentials_target_fks();

drop trigger if exists trg_parcel_collections_sync_target_fks on public.parcel_collections;
create trigger trg_parcel_collections_sync_target_fks
before insert or update of parcel_id
on public.parcel_collections
for each row execute function app_private.sync_parcel_collections_target_fks();

drop trigger if exists trg_parcel_notifications_sync_target_fks on public.parcel_notifications;
create trigger trg_parcel_notifications_sync_target_fks
before insert or update of parcel_id, recipient_user_id
on public.parcel_notifications
for each row execute function app_private.sync_parcel_notifications_target_fks();

drop trigger if exists trg_parcel_shares_sync_target_fks on public.parcel_shares;
create trigger trg_parcel_shares_sync_target_fks
before insert or update of parcel_id
on public.parcel_shares
for each row execute function app_private.sync_parcel_shares_target_fks();

drop trigger if exists trg_audit_logs_sync_target_fks on public.audit_logs;
create trigger trg_audit_logs_sync_target_fks
before insert or update of actor_id
on public.audit_logs
for each row execute function app_private.sync_audit_logs_target_fks();

drop trigger if exists trg_registration_access_keys_sync_target_fks on app_private.registration_access_keys;
create trigger trg_registration_access_keys_sync_target_fks
before insert or update of unit_id
on app_private.registration_access_keys
for each row execute function app_private.sync_registration_access_keys_target_fks();

revoke all on function app_private.sync_unit_memberships_target_fks() from public, anon, authenticated;
revoke all on function app_private.sync_visitor_pre_approvals_target_fks() from public, anon, authenticated;
revoke all on function app_private.sync_visitor_passes_target_fks() from public, anon, authenticated;
revoke all on function app_private.sync_visitor_records_target_fks() from public, anon, authenticated;
revoke all on function app_private.sync_parcels_target_fks() from public, anon, authenticated;
revoke all on function app_private.sync_parcel_collection_credentials_target_fks() from public, anon, authenticated;
revoke all on function app_private.sync_parcel_collections_target_fks() from public, anon, authenticated;
revoke all on function app_private.sync_parcel_notifications_target_fks() from public, anon, authenticated;
revoke all on function app_private.sync_parcel_shares_target_fks() from public, anon, authenticated;
revoke all on function app_private.sync_audit_logs_target_fks() from public, anon, authenticated;
revoke all on function app_private.sync_registration_access_keys_target_fks() from public, anon, authenticated;

comment on column public.audit_logs.profiles_id is
  'Normalized actor FK. Nullable to preserve audit history after a user/profile has been deleted; legacy actor_id has ON DELETE SET NULL.';
comment on column app_private.registration_access_keys.residential_units_id is
  'Normalized ResidentialUnit FK. Nullable for retained legacy/unbound keys; newly generated active Unit keys are Unit-bound.';


-- Target-first FK bridge. During the transition, old fixtures/registration SQL may
-- still send legacy FK columns. New application RPCs may send target FK columns.
-- These BEFORE INSERT triggers preserve a supplied target FK when legacy columns
-- are NULL; the compatibility triggers are removed after the remaining old RPCs
-- and seed scripts are migrated.
create or replace function app_private.sync_unit_memberships_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $target_fks$
begin
  if new.unit_id is not null then
    select u.residential_units_id into new.residential_units_id from public.residential_units u where u.id = new.unit_id;
  end if;
  if new.user_id is not null then
    select p.profiles_id into new.profiles_id from public.profiles p where p.id = new.user_id;
  end if;
  if new.residential_units_id is null or new.profiles_id is null then raise exception 'UnitMembership target relationships could not be resolved'; end if;
  return new;
end;
$target_fks$;

create or replace function app_private.sync_visitor_pre_approvals_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $target_fks$
begin
  if new.unit_id is not null then
    select u.residential_units_id into new.residential_units_id from public.residential_units u where u.id = new.unit_id;
  end if;
  if new.created_by is not null then
    select p.profiles_id into new.profiles_id from public.profiles p where p.id = new.created_by;
  end if;
  if new.residential_units_id is null or new.profiles_id is null then raise exception 'VisitorPreApproval target relationships could not be resolved'; end if;
  return new;
end;
$target_fks$;

create or replace function app_private.sync_visitor_passes_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $target_fks$
begin
  if new.preapproval_id is not null then
    select v.visitor_pre_approvals_id into new.visitor_pre_approvals_id from public.visitor_pre_approvals v where v.id = new.preapproval_id;
  end if;
  if new.visitor_pre_approvals_id is null then raise exception 'VisitorPass parent VisitorPreApproval could not be resolved'; end if;
  return new;
end;
$target_fks$;

create or replace function app_private.sync_visitor_records_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $target_fks$
begin
  if new.preapproval_id is not null then
    select v.visitor_pre_approvals_id into new.visitor_pre_approvals_id from public.visitor_pre_approvals v where v.id = new.preapproval_id;
    if new.visitor_pre_approvals_id is null then raise exception 'VisitorRecord pre-approval could not be resolved'; end if;
  end if;
  if new.unit_id is not null then
    select u.residential_units_id into new.residential_units_id from public.residential_units u where u.id = new.unit_id;
    if new.residential_units_id is null then raise exception 'VisitorRecord ResidentialUnit could not be resolved'; end if;
  end if;
  return new;
end;
$target_fks$;

create or replace function app_private.sync_parcels_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $target_fks$
begin
  if new.unit_id is not null then
    select u.residential_units_id into new.residential_units_id from public.residential_units u where u.id = new.unit_id;
  end if;
  if new.residential_units_id is null then raise exception 'Parcel ResidentialUnit could not be resolved'; end if;
  return new;
end;
$target_fks$;

create or replace function app_private.sync_parcel_collection_credentials_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $target_fks$
begin
  if new.parcel_id is not null then
    select p.parcels_id into new.parcels_id from public.parcels p where p.id = new.parcel_id;
  end if;
  if new.authorized_user_id is not null then
    select pr.profiles_id into new.profiles_id from public.profiles pr where pr.id = new.authorized_user_id;
  end if;
  if new.parcels_id is null or new.profiles_id is null then raise exception 'ParcelCollectionCredential target relationships could not be resolved'; end if;
  return new;
end;
$target_fks$;

create or replace function app_private.sync_parcel_collections_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $target_fks$
begin
  if new.parcel_id is not null then
    select p.parcels_id into new.parcels_id from public.parcels p where p.id = new.parcel_id;
  end if;
  if new.parcels_id is null then raise exception 'ParcelCollection parent Parcel could not be resolved'; end if;
  return new;
end;
$target_fks$;

create or replace function app_private.sync_parcel_notifications_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $target_fks$
begin
  if new.parcel_id is not null then
    select p.parcels_id into new.parcels_id from public.parcels p where p.id = new.parcel_id;
  end if;
  if new.recipient_user_id is not null then
    select pr.profiles_id into new.profiles_id from public.profiles pr where pr.id = new.recipient_user_id;
  end if;
  if new.parcels_id is null or new.profiles_id is null then raise exception 'ParcelNotification target relationships could not be resolved'; end if;
  return new;
end;
$target_fks$;

create or replace function app_private.sync_parcel_shares_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $target_fks$
begin
  if new.parcel_id is not null then
    select p.parcels_id into new.parcels_id from public.parcels p where p.id = new.parcel_id;
  end if;
  if new.parcels_id is null then raise exception 'ParcelShare parent Parcel could not be resolved'; end if;
  return new;
end;
$target_fks$;

create or replace function app_private.sync_audit_logs_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $target_fks$
begin
  if new.actor_id is not null then
    select p.profiles_id into new.profiles_id from public.profiles p where p.id = new.actor_id;
    if new.profiles_id is null then raise exception 'AuditLog actor Profile could not be resolved'; end if;
  end if;
  return new;
end;
$target_fks$;

create or replace function app_private.sync_registration_access_keys_target_fks()
returns trigger language plpgsql security definer set search_path = ''
as $target_fks$
begin
  if new.unit_id is not null then
    select u.residential_units_id into new.residential_units_id from public.residential_units u where u.id = new.unit_id;
    if new.residential_units_id is null then raise exception 'RegistrationAccessKey ResidentialUnit could not be resolved'; end if;
  end if;
  return new;
end;
$target_fks$;

commit;
