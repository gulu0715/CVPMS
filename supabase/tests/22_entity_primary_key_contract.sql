-- CVPMS 22-entity true-primary-key contract.
-- Runs only in the isolated local Supabase CI database.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(16);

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
      ('app_private.registration_access_keys'::regclass, 'registration_access_keys_id')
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
  'All 22 CVPMS entities use the exact target identifier as a real single-column PRIMARY KEY'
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
  to_regclass('app_private.unit_access_key_rate_limits') is null
  and exists (
    select 1 from pg_indexes
    where schemaname = 'public'
      and tablename = 'audit_logs'
      and indexname = 'idx_audit_logs_unit_access_key_attempts'
  )
  and exists (
    select 1 from pg_indexes
    where schemaname = 'public'
      and tablename = 'audit_logs'
      and indexname = 'idx_audit_logs_unit_access_key_attempts_expiry'
  )
  and position('interval ''1 day''' in lower(pg_get_functiondef(
    'public.consume_unit_access_key_attempt(text,integer,integer)'::regprocedure
  ))) > 0
  and position('pg_advisory_xact_lock' in lower(pg_get_functiondef(
    'public.consume_unit_access_key_attempt(text,integer,integer)'::regprocedure
  ))) > 0
  and position('public.audit_logs' in lower(pg_get_functiondef(
    'public.consume_unit_access_key_attempt(text,integer,integer)'::regprocedure
  ))) > 0,
  'The standalone rate-limit table is retired; the trusted limiter records attempts in AuditLogs with transaction serialization'
);

select extensions.ok(
  not exists (
    select 1
    from information_schema.columns
    where (table_schema,table_name,column_name) in (
      ('public','residential_units','id'),
      ('public','unit_memberships','id'),
      ('public','visitor_pre_approvals','id'),
      ('public','visitor_passes','id'),
      ('public','visitor_records','id'),
      ('public','parcels','id'),
      ('public','parcel_collection_credentials','id'),
      ('public','parcel_collections','id'),
      ('public','parcel_notifications','id'),
      ('public','parcel_shares','id'),
      ('public','audit_logs','id'),
      ('app_private','registration_access_keys','id')
    )
  ),
  'Former row-ID aliases are removed; only Profiles.id and UserNotifications.id remain as Auth UUID fields'
);

select extensions.ok(
  (select count(*)=11
   from information_schema.columns
   where (table_schema,table_name,column_name) in (
     ('public','profiles','profiles_id'),
     ('public','residential_units','residential_units_id'),
     ('public','unit_memberships','unit_memberships_id'),
     ('public','visitor_pre_approvals','visitor_pre_approvals_id'),
     ('public','visitor_passes','visitor_passes_id'),
     ('public','visitor_records','visitor_records_id'),
     ('public','parcels','parcels_id'),
     ('public','parcel_collection_credentials','parcel_collection_credentials_id'),
     ('public','parcel_collections','parcel_collections_id'),
     ('public','parcel_notifications','parcel_notifications_id'),
     ('public','parcel_shares','parcel_shares_id')
   )
   and is_generated='NEVER'
   and generation_expression is null
   and column_default is not null)
  and exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='audit_logs'
      and column_name='audit_logs_id' and is_identity='YES'
  )
  and exists (
    select 1 from information_schema.columns
    where table_schema='app_private' and table_name='registration_access_keys'
      and column_name='registration_access_keys_id'
      and is_generated='NEVER' and generation_expression is null and column_default is not null
  ),
  'Target identifiers are independent generated/default values; AuditLogs uses a target bigint identity'
);

select extensions.ok(
  not exists (
    select 1 from information_schema.columns
    where (table_schema,table_name,column_name) in (
      ('public','unit_memberships','unit_id'),
      ('public','unit_memberships','user_id'),
      ('public','visitor_pre_approvals','unit_id'),
      ('public','visitor_pre_approvals','created_by'),
      ('public','visitor_passes','preapproval_id'),
      ('public','visitor_records','preapproval_id'),
      ('public','visitor_records','unit_id'),
      ('public','visitor_records','checked_in_by'),
      ('public','visitor_records','checked_in_at'),
      ('public','visitor_records','checked_out_by'),
      ('public','visitor_records','checked_out_at'),
      ('public','parcels','unit_id'),
      ('public','parcels','received_by'),
      ('public','parcels','recipient_user_id'),
      ('public','parcel_collection_credentials','parcel_id'),
      ('public','parcel_collection_credentials','authorized_user_id'),
      ('public','parcel_collections','parcel_id'),
      ('public','parcel_collections','collected_by'),
      ('public','parcel_collections','verified_by'),
      ('public','parcel_collections','verified_at'),
      ('public','parcel_notifications','parcel_id'),
      ('public','parcel_notifications','recipient_user_id'),
      ('public','parcel_shares','parcel_id'),
      ('public','parcel_shares','owner_user_id_snapshot'),
      ('public','parcel_shares','shared_with_user_id'),
      ('public','audit_logs','actor_id'),
      ('app_private','registration_access_keys','unit_id')
    )
  ),
  'No flattened relationship or actor fields remain in the physical CVPMS schema'
);

select extensions.ok(
  (select count(*)=16
   from pg_constraint fk
   where fk.contype='f' and fk.convalidated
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
     and exists (
       select 1 from pg_constraint pk
       where pk.contype='p' and pk.conrelid=fk.confrelid and pk.conkey=fk.confkey
     )),
  'All target relationship FKs point to actual parent PRIMARY KEYs'
);


select set_config('request.jwt.claim.role', 'service_role', true);

select extensions.is(
  public.consume_unit_access_key_attempt(repeat('a', 64), 3, 900),
  true,
  'The first Unit Access Key attempt is allowed'
);
select extensions.is(
  public.consume_unit_access_key_attempt(repeat('a', 64), 3, 900),
  true,
  'The second Unit Access Key attempt is allowed'
);
select extensions.is(
  public.consume_unit_access_key_attempt(repeat('a', 64), 3, 900),
  true,
  'The third Unit Access Key attempt reaches but does not exceed the limit'
);
select extensions.is(
  public.consume_unit_access_key_attempt(repeat('a', 64), 3, 900),
  false,
  'The fourth Unit Access Key attempt is blocked at the configured limit'
);
update public.audit_logs
set metadata = jsonb_set(
  metadata,
  '{window_started_at}',
  to_jsonb((pg_catalog.clock_timestamp() - interval '16 minutes')::text)
)
where action = 'unit_access_key_attempt'
  and entity_type = 'registration_rate_limit'
  and entity_id = repeat('a', 64);

select extensions.is(
  public.consume_unit_access_key_attempt(repeat('a', 64), 3, 900),
  true,
  'The fixed rate-limit window resets 15 minutes after its start even when its last allowed request was recent'
);
select extensions.is(
  public.consume_unit_access_key_attempt(repeat('b', 64), 3, 900),
  true,
  'A different IP fingerprint has an independent rate-limit window'
);

insert into public.audit_logs (
  profiles_id, action, entity_type, entity_id, metadata, created_at
)
values (
  null,
  'unit_access_key_attempt',
  'registration_rate_limit',
  repeat('c', 64),
  jsonb_build_object(
    'window_started_at', (pg_catalog.clock_timestamp() - interval '2 days')::text,
    'max_attempts', 3,
    'window_seconds', 900
  ),
  pg_catalog.clock_timestamp() - interval '2 days'
);

select extensions.is(
  public.consume_unit_access_key_attempt(repeat('c', 64), 3, 900),
  true,
  'A fingerprint whose previous rate-limit record is older than 24 hours can attempt again'
);
select extensions.is(
  (select count(*)::integer
   from public.audit_logs
   where action = 'unit_access_key_attempt'
     and entity_type = 'registration_rate_limit'
     and entity_id = repeat('c', 64)),
  1,
  'Expired rate-limit audit rows are pruned and replaced by one current attempt record'
);

select * from extensions.finish();
rollback;
