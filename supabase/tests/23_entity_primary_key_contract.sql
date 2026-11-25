-- CVPMS 23-entity true-primary-key contract.
-- Runs only in the isolated local Supabase CI database.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(7);

select extensions.ok(
  not exists (
    select 1
    from (values
      ('public.profiles'::regclass, 'profiles_id'::text),
      ('public.residential_units'::regclass, 'residential_units_id'),
      ('public.unit_memberships'::regclass, 'unit_memberships_id'),
      ('public.visitor_pre_approvals'::regclass, 'visitor_pre_approvals_id'),
      ('public.visitor_passes'::regclass, 'visitor_passes_id'),
      ('public.visitor_records'::regclass, 'visitor_records_id'),
      ('public.visitor_record_check_ins'::regclass, 'visitor_record_check_ins_id'),
      ('public.visitor_record_check_outs'::regclass, 'visitor_record_check_outs_id'),
      ('public.parcels'::regclass, 'parcels_id'),
      ('public.parcel_receivers'::regclass, 'parcel_receivers_id'),
      ('public.parcel_recipients'::regclass, 'parcel_recipients_id'),
      ('public.parcel_collection_credentials'::regclass, 'parcel_collection_credentials_id'),
      ('public.parcel_collections'::regclass, 'parcel_collections_id'),
      ('public.parcel_collection_collectors'::regclass, 'parcel_collection_collectors_id'),
      ('public.parcel_collection_verifiers'::regclass, 'parcel_collection_verifiers_id'),
      ('public.parcel_notifications'::regclass, 'parcel_notifications_id'),
      ('public.parcel_shares'::regclass, 'parcel_shares_id'),
      ('public.parcel_share_owners'::regclass, 'parcel_share_owners_id'),
      ('public.parcel_share_recipients'::regclass, 'parcel_share_recipients_id'),
      ('public.user_notifications'::regclass, 'user_notifications_id'),
      ('public.audit_logs'::regclass, 'audit_logs_id'),
      ('app_private.registration_access_keys'::regclass, 'registration_access_keys_id'),
      ('app_private.unit_access_key_rate_limits'::regclass, 'unit_access_key_rate_limits_id')
    ) as target(table_oid, column_name)
    where not exists (
      select 1
      from pg_constraint pk
      join pg_attribute a
        on a.attrelid = pk.conrelid
       and a.attnum = pk.conkey[1]
      where pk.contype = 'p'
        and pk.conrelid = target.table_oid
        and cardinality(pk.conkey) = 1
        and a.attname = target.column_name
    )
  ),
  'All 23 CVPMS entities use the exact target identifier as a real single-column PRIMARY KEY'
);

select extensions.ok(
  exists (
    select 1
    from pg_constraint fk
    join pg_attribute source_col
      on source_col.attrelid = fk.conrelid
     and source_col.attnum = fk.conkey[1]
    join pg_attribute auth_col
      on auth_col.attrelid = fk.confrelid
     and auth_col.attnum = fk.confkey[1]
    where fk.contype = 'f'
      and fk.conrelid = 'public.profiles'::regclass
      and fk.confrelid = 'auth.users'::regclass
      and source_col.attname = 'id'
      and auth_col.attname = 'id'
  )
  and exists (
    select 1 from pg_indexes
    where schemaname = 'public'
      and tablename = 'profiles'
      and indexname = 'uq_profiles_legacy_id'
      and indexdef ilike 'CREATE UNIQUE INDEX%'
  )
  and not exists (
    select 1
    from pg_constraint pk
    join pg_attribute a
      on a.attrelid = pk.conrelid
     and a.attnum = pk.conkey[1]
    where pk.contype = 'p'
      and pk.conrelid = 'public.profiles'::regclass
      and a.attname = 'id'
  ),
  'Profiles.profiles_id is the PK while Profiles.id remains the Auth FK and a unique legacy key'
);

select extensions.ok(
  not exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'user_notifications'
      and column_name = 'recipient_user_id'
  )
  and exists (
    select 1
    from pg_constraint fk
    join pg_attribute source_col
      on source_col.attrelid = fk.conrelid
     and source_col.attnum = fk.conkey[1]
    join pg_attribute auth_col
      on auth_col.attrelid = fk.confrelid
     and auth_col.attnum = fk.confkey[1]
    where fk.contype = 'f'
      and fk.conrelid = 'public.user_notifications'::regclass
      and fk.confrelid = 'auth.users'::regclass
      and source_col.attname = 'id'
      and auth_col.attname = 'id'
  )
  and not exists (
    select 1 from pg_trigger
    where tgrelid = 'public.user_notifications'::regclass
      and tgname = 'trg_sync_user_notifications_identity'
      and not tgisinternal
  )
  and position('recipient_user_id' in lower(pg_get_functiondef(
    'app_private.notify_visitor_preapproval_created()'::regprocedure
  ))) = 0
  and position('recipient_user_id' in lower(pg_get_functiondef(
    'public.resident_regenerate_visitor_pass(uuid)'::regprocedure
  ))) = 0,
  'UserNotifications uses user_notifications_id as row PK and id as its sole Auth FK; the legacy recipient_user_id column is gone'
);

select extensions.ok(
  exists (
    select 1 from pg_indexes
    where schemaname = 'app_private'
      and tablename = 'unit_access_key_rate_limits'
      and indexname = 'uq_unit_access_key_rate_limits_ip_fingerprint'
      and indexdef ilike 'CREATE UNIQUE INDEX%'
  )
  and not exists (
    select 1
    from pg_constraint pk
    join pg_attribute a
      on a.attrelid = pk.conrelid
     and a.attnum = any(pk.conkey)
    where pk.contype = 'p'
      and pk.conrelid = 'app_private.unit_access_key_rate_limits'::regclass
      and a.attname = 'ip_fingerprint'
  ),
  'UnitAccessKeyRateLimits uses its target UUID PK and keeps ip_fingerprint UNIQUE for ON CONFLICT'
);

select extensions.ok(
  (select count(*) = 13
   from pg_indexes
   where indexdef ilike 'CREATE UNIQUE INDEX%'
     and indexname in (
       'uq_profiles_legacy_id',
       'uq_residential_units_legacy_id',
       'uq_unit_memberships_legacy_id',
       'uq_visitor_pre_approvals_legacy_id',
       'uq_visitor_passes_legacy_id',
       'uq_visitor_records_legacy_id',
       'uq_parcels_legacy_id',
       'uq_parcel_collection_credentials_legacy_id',
       'uq_parcel_collections_legacy_id',
       'uq_parcel_notifications_legacy_id',
       'uq_parcel_shares_legacy_id',
       'uq_audit_logs_legacy_id',
       'uq_registration_access_keys_legacy_id'
     )),
  'All 13 old id columns needed by the existing API/FK graph remain unique compatibility keys'
);

select extensions.ok(
  (select count(*) = 16
   from pg_constraint
   where contype = 'f'
     and convalidated
     and conname in (
       'unit_memberships_residential_units_id_fkey',
       'unit_memberships_profiles_id_fkey',
       'visitor_pre_approvals_residential_units_id_fkey',
       'visitor_pre_approvals_profiles_id_fkey',
       'visitor_passes_visitor_pre_approvals_id_fkey',
       'visitor_records_visitor_pre_approvals_id_fkey',
       'visitor_records_residential_units_id_fkey',
       'parcels_residential_units_id_fkey',
       'parcel_collection_credentials_parcels_id_fkey',
       'parcel_collection_credentials_profiles_id_fkey',
       'parcel_collections_parcels_id_fkey',
       'parcel_notifications_parcels_id_fkey',
       'parcel_notifications_profiles_id_fkey',
       'parcel_shares_parcels_id_fkey',
       'audit_logs_profiles_id_fkey',
       'registration_access_keys_residential_units_id_fkey'
     ))
  and not exists (
    select 1
    from pg_constraint fk
    where fk.contype = 'f'
      and fk.conname in (
        'unit_memberships_residential_units_id_fkey',
        'unit_memberships_profiles_id_fkey',
        'visitor_pre_approvals_residential_units_id_fkey',
        'visitor_pre_approvals_profiles_id_fkey',
        'visitor_passes_visitor_pre_approvals_id_fkey',
        'visitor_records_visitor_pre_approvals_id_fkey',
        'visitor_records_residential_units_id_fkey',
        'parcels_residential_units_id_fkey',
        'parcel_collection_credentials_parcels_id_fkey',
        'parcel_collection_credentials_profiles_id_fkey',
        'parcel_collections_parcels_id_fkey',
        'parcel_notifications_parcels_id_fkey',
        'parcel_notifications_profiles_id_fkey',
        'parcel_shares_parcels_id_fkey',
        'audit_logs_profiles_id_fkey',
        'registration_access_keys_residential_units_id_fkey'
      )
      and not exists (
        select 1
        from pg_constraint pk
        where pk.contype = 'p'
          and pk.conrelid = fk.confrelid
          and pk.conkey = fk.confkey
      )
  ),
  'All 16 target FK relationships now reference parent primary keys and remain validated'
);

select extensions.ok(
  exists (
    select 1 from pg_constraint fk
    join pg_attribute source_col
      on source_col.attrelid = fk.conrelid
     and source_col.attnum = fk.conkey[1]
    join pg_attribute parent_col
      on parent_col.attrelid = fk.confrelid
     and parent_col.attnum = fk.confkey[1]
    where fk.contype = 'f'
      and fk.conname = 'unit_memberships_user_id_fkey'
      and fk.conrelid = 'public.unit_memberships'::regclass
      and fk.confrelid = 'public.profiles'::regclass
      and source_col.attname = 'user_id'
      and parent_col.attname = 'id'
  )
  and exists (
    select 1 from pg_constraint fk
    join pg_attribute source_col
      on source_col.attrelid = fk.conrelid
     and source_col.attnum = fk.conkey[1]
    join pg_attribute parent_col
      on parent_col.attrelid = fk.confrelid
     and parent_col.attnum = fk.confkey[1]
    where fk.contype = 'f'
      and fk.conname = 'parcels_unit_id_fkey'
      and fk.conrelid = 'public.parcels'::regclass
      and fk.confrelid = 'public.residential_units'::regclass
      and source_col.attname = 'unit_id'
      and parent_col.attname = 'id'
  ),
  'Legacy FK paths remain valid against the preserved unique old identifiers'
);

select * from extensions.finish();
rollback;
