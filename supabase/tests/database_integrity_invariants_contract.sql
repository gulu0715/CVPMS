-- CVPMS database integrity invariants from the confirmed product rules.
-- Run only against the disposable local Supabase database.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(9);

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


select extensions.ok(
  not exists (
    select 1
    from (values
      ('public','profiles'),
      ('public','residential_units'),
      ('public','unit_memberships'),
      ('public','visitor_pre_approvals'),
      ('public','visitor_passes'),
      ('public','visitor_records'),
      ('public','visitor_record_check_ins'),
      ('public','visitor_record_check_outs'),
      ('public','parcels'),
      ('public','parcel_receivers'),
      ('public','parcel_recipients'),
      ('public','parcel_collection_credentials'),
      ('public','parcel_collections'),
      ('public','parcel_collection_collectors'),
      ('public','parcel_collection_verifiers'),
      ('public','parcel_notifications'),
      ('public','parcel_shares'),
      ('public','parcel_share_owners'),
      ('public','parcel_share_recipients'),
      ('public','user_notifications'),
      ('public','audit_logs')
    ) as expected(schema_name, table_name)
    left join pg_namespace n on n.nspname = expected.schema_name
    left join pg_class c on c.relnamespace = n.oid and c.relname = expected.table_name
    where c.oid is null or not c.relrowsecurity
  ),
  'RLS is enabled on every one of the 21 exposed public CVPMS entity tables'
);

select extensions.ok(
  (select count(*) = 2
   from pg_class c
   join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'app_private'
     and c.relname in ('registration_access_keys','unit_access_key_rate_limits')
     and c.relrowsecurity)
  and not has_table_privilege('anon','app_private.registration_access_keys','SELECT')
  and not has_table_privilege('authenticated','app_private.registration_access_keys','SELECT')
  and not has_table_privilege('anon','app_private.unit_access_key_rate_limits','SELECT')
  and not has_table_privilege('authenticated','app_private.unit_access_key_rate_limits','SELECT'),
  'Both private security tables have RLS and are not directly readable by client roles'
);

select * from extensions.finish();
rollback;
