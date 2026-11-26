-- CVPMS database integrity invariants from the confirmed product rules.
-- Run only against the disposable local Supabase database.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(7);

select extensions.ok(
  exists (
    select 1 from pg_indexes
    where schemaname = 'public'
      and tablename = 'unit_memberships'
      and indexname = 'uq_unit_memberships_one_active_unit_per_profile'
      and indexdef ilike 'CREATE UNIQUE INDEX%'
      and indexdef ilike '%(profiles_id)%'
      and indexdef ilike '%WHERE is_active%'
  ),
  'A Resident can have at most one active Unit membership while inactive membership history is retained'
);

select extensions.ok(
  not exists (
    select profiles_id
    from public.unit_memberships
    where is_active
    group by profiles_id
    having count(*) > 1
  ),
  'Realistic local fixtures contain no Resident with multiple active Units'
);

select extensions.ok(
  exists (
    select 1
    from pg_constraint
    where conrelid = 'app_private.registration_access_keys'::regclass
      and conname = 'registration_access_keys_active_requires_unit'
      and contype = 'c'
      and convalidated
      and lower(pg_get_constraintdef(oid)) like '%not is_active%'
      and lower(pg_get_constraintdef(oid)) like '%residential_units_id is not null%'
  ),
  'An active Unit Access Key must reference one ResidentialUnit; inactive legacy keys may remain unbound'
);

select extensions.ok(
  not exists (
    select 1
    from app_private.registration_access_keys
    where is_active and residential_units_id is null
  ),
  'No active unbound/global Unit Access Key remains in the local database'
);

select extensions.ok(
  exists (
    select 1 from pg_indexes
    where schemaname = 'public'
      and tablename = 'visitor_passes'
      and indexname = 'uq_visitor_passes_visitor_pre_approvals_id'
      and indexdef ilike 'CREATE UNIQUE INDEX%'
  ),
  'Each VisitorPreApproval has at most one current VisitorPass row'
);

select extensions.ok(
  exists (
    select 1 from pg_indexes
    where schemaname = 'public'
      and tablename = 'parcel_collections'
      and indexname = 'uq_parcel_collections_parcels_id'
      and indexdef ilike 'CREATE UNIQUE INDEX%'
  ),
  'A Parcel can have no more than one successful ParcelCollection event'
);

select extensions.ok(
  exists (
    select 1 from pg_indexes
    where schemaname = 'public'
      and tablename = 'parcel_collection_credentials'
      and indexname = 'uq_parcel_collection_credentials_parcels_profiles'
      and indexdef ilike 'CREATE UNIQUE INDEX%'
  ),
  'A Parcel has at most one credential record per Owner or Delegate Profile'
);

select * from extensions.finish();
rollback;
