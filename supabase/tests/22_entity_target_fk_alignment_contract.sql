-- CVPMS final 22-entity target FK contract.
-- Verifies target names, validated FKs, parent primary keys, nullability,
-- and physical retirement of compatibility relationships.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(26);

select extensions.ok(
  exists (
    select 1
    from pg_policies
    where schemaname = 'public'
      and tablename = 'residential_units'
      and policyname = 'units_read_member_or_staff'
      and position('is_unit_member(residential_units_id)' in lower(coalesce(qual, ''))) > 0
  )
  and not exists (
    select 1
    from pg_policies
    where schemaname = 'public'
      and tablename = 'residential_units'
      and policyname = 'units_read_member_or_staff'
      and position('is_unit_member(id)' in lower(coalesce(qual, ''))) > 0
  ),
  'ResidentialUnits RLS resolves the target residential_units_id, never the retired generic id'
);

select extensions.has_column('public','unit_memberships','residential_units_id','UnitMemberships exposes its target ResidentialUnits FK');
select extensions.has_column('public','unit_memberships','profiles_id','UnitMemberships exposes its target Profiles FK');
select extensions.has_column('public','visitor_pre_approvals','residential_units_id','VisitorPreApprovals exposes its target ResidentialUnits FK');
select extensions.has_column('public','visitor_pre_approvals','profiles_id','VisitorPreApprovals exposes its target Profiles FK');
select extensions.has_column('public','visitor_passes','visitor_pre_approvals_id','VisitorPasses exposes its target VisitorPreApprovals FK');
select extensions.has_column('public','visitor_records','visitor_pre_approvals_id','VisitorRecords exposes its optional target VisitorPreApprovals FK');
select extensions.has_column('public','visitor_records','residential_units_id','VisitorRecords exposes its optional target ResidentialUnits FK');
select extensions.has_column('public','parcels','residential_units_id','Parcels exposes its target ResidentialUnits FK');
select extensions.has_column('public','parcel_collection_credentials','parcels_id','ParcelCollectionCredentials exposes its target Parcels FK');
select extensions.has_column('public','parcel_collection_credentials','profiles_id','ParcelCollectionCredentials exposes its target Profiles FK');
select extensions.has_column('public','parcel_collections','parcels_id','ParcelCollections exposes its target Parcels FK');
select extensions.has_column('public','parcel_notifications','parcels_id','ParcelNotifications exposes its target Parcels FK');
select extensions.has_column('public','parcel_notifications','profiles_id','ParcelNotifications exposes its target Profiles FK');
select extensions.has_column('public','parcel_shares','parcels_id','ParcelShares exposes its target Parcels FK');
select extensions.has_column('public','audit_logs','profiles_id','AuditLogs exposes its optional target Profiles FK');
select extensions.has_column('app_private','registration_access_keys','residential_units_id','RegistrationAccessKeys exposes its optional target ResidentialUnits FK');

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
  'All sixteen target FKs are validated and reference actual parent PRIMARY KEY columns'
);

select extensions.ok(
  not exists (
    select 1 from public.unit_memberships m
    left join public.residential_units u on u.residential_units_id=m.residential_units_id
    left join public.profiles p on p.profiles_id=m.profiles_id
    where u.residential_units_id is null or p.profiles_id is null
  )
  and not exists (
    select 1 from public.visitor_pre_approvals v
    left join public.residential_units u on u.residential_units_id=v.residential_units_id
    left join public.profiles p on p.profiles_id=v.profiles_id
    where u.residential_units_id is null or p.profiles_id is null
  )
  and not exists (
    select 1 from public.visitor_passes v
    left join public.visitor_pre_approvals p on p.visitor_pre_approvals_id=v.visitor_pre_approvals_id
    where p.visitor_pre_approvals_id is null
  )
  and not exists (
    select 1 from public.visitor_records v
    left join public.visitor_pre_approvals p on p.visitor_pre_approvals_id=v.visitor_pre_approvals_id
    left join public.residential_units u on u.residential_units_id=v.residential_units_id
    where (v.visitor_pre_approvals_id is not null and p.visitor_pre_approvals_id is null)
       or (v.residential_units_id is not null and u.residential_units_id is null)
  )
  and not exists (
    select 1 from public.parcels p
    left join public.residential_units u on u.residential_units_id=p.residential_units_id
    where u.residential_units_id is null
  ),
  'Membership, pre-approval, pass, visitor and parcel relationships use target FK values'
);

select extensions.ok(
  not exists (
    select 1 from public.parcel_collection_credentials c
    left join public.parcels p on p.parcels_id=c.parcels_id
    left join public.profiles pr on pr.profiles_id=c.profiles_id
    where p.parcels_id is null or pr.profiles_id is null
  )
  and not exists (
    select 1 from public.parcel_collections c
    left join public.parcels p on p.parcels_id=c.parcels_id
    where p.parcels_id is null
  )
  and not exists (
    select 1 from public.parcel_notifications n
    left join public.parcels p on p.parcels_id=n.parcels_id
    left join public.profiles pr on pr.profiles_id=n.profiles_id
    where p.parcels_id is null or pr.profiles_id is null
  )
  and not exists (
    select 1 from public.parcel_shares s
    left join public.parcels p on p.parcels_id=s.parcels_id
    where p.parcels_id is null
  ),
  'Credential, collection, notification and share relationships use target FK values'
);

select extensions.ok(
  not exists (
    select 1 from public.audit_logs a
    left join public.profiles p on p.profiles_id=a.profiles_id
    where a.profiles_id is not null and p.profiles_id is null
  )
  and not exists (
    select 1 from app_private.registration_access_keys k
    left join public.residential_units u on u.residential_units_id=k.residential_units_id
    where k.residential_units_id is not null and u.residential_units_id is null
  ),
  'AuditLogs Profile and RegistrationAccessKeys Unit relationships retain optional semantics'
);

select extensions.ok(
  not exists (
    select 1 from information_schema.columns
    where (table_schema,table_name,column_name) in (
      ('public','unit_memberships','unit_id'),('public','unit_memberships','user_id'),
      ('public','visitor_pre_approvals','unit_id'),('public','visitor_pre_approvals','created_by'),
      ('public','visitor_passes','preapproval_id'),
      ('public','visitor_records','preapproval_id'),('public','visitor_records','unit_id'),
      ('public','visitor_records','checked_in_by'),('public','visitor_records','checked_in_at'),
      ('public','visitor_records','checked_out_by'),('public','visitor_records','checked_out_at'),
      ('public','parcels','unit_id'),('public','parcels','received_by'),('public','parcels','recipient_user_id'),
      ('public','parcel_collection_credentials','parcel_id'),('public','parcel_collection_credentials','authorized_user_id'),
      ('public','parcel_collections','parcel_id'),('public','parcel_collections','collected_by'),
      ('public','parcel_collections','verified_by'),('public','parcel_collections','verified_at'),
      ('public','parcel_notifications','parcel_id'),('public','parcel_notifications','recipient_user_id'),
      ('public','parcel_shares','parcel_id'),('public','parcel_shares','owner_user_id_snapshot'),
      ('public','parcel_shares','shared_with_user_id'),('public','audit_logs','actor_id'),
      ('app_private','registration_access_keys','unit_id')
    )
  ),
  'Legacy flattened relationship and actor columns have been physically retired'
);

select extensions.ok(
  not exists (
    select 1 from pg_trigger
    where not tgisinternal
      and tgname in (
        'trg_sync_visitor_record_relationships','trg_sync_parcel_relationships',
        'trg_sync_parcel_collection_relationships','trg_sync_parcel_share_relationships',
        'trg_unit_memberships_sync_target_fks','trg_visitor_pre_approvals_sync_target_fks',
        'trg_visitor_passes_sync_target_fks','trg_visitor_records_sync_target_fks',
        'trg_parcels_sync_target_fks','trg_parcel_collection_credentials_sync_target_fks',
        'trg_parcel_collections_sync_target_fks','trg_parcel_notifications_sync_target_fks',
        'trg_parcel_shares_sync_target_fks','trg_audit_logs_sync_target_fks',
        'trg_registration_access_keys_sync_target_fks'
      )
  )
  and to_regprocedure('app_private.sync_visitor_record_relationships()') is null
  and to_regprocedure('app_private.sync_parcel_relationships()') is null
  and to_regprocedure('app_private.sync_parcel_collection_relationships()') is null
  and to_regprocedure('app_private.sync_parcel_share_relationships()') is null,
  'Legacy relationship synchronization triggers and functions are retired'
);

select extensions.diag(
  coalesce((
    select string_agg(n.nspname || '.' || p.proname, ', ' order by n.nspname,p.proname)
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname in ('public','app_private')
      and p.prosrc ~* '(^|[^a-z0-9_])(unit_id|user_id|created_by|preapproval_id|parcel_id|authorized_user_id|recipient_user_id|actor_id|received_by|checked_in_by|checked_out_by|collected_by|verified_by|owner_user_id_snapshot|shared_with_user_id)([^a-z0-9_]|$)'
  ), 'No legacy function references')
);

select extensions.ok(
  not exists (
    select 1
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname in ('public','app_private')
      and p.prosrc ~* '(^|[^a-z0-9_])(unit_id|user_id|created_by|preapproval_id|parcel_id|authorized_user_id|recipient_user_id|actor_id|received_by|checked_in_by|checked_out_by|collected_by|verified_by|owner_user_id_snapshot|shared_with_user_id)([^a-z0-9_]|$)'
  ),
  'No active RPC or trigger function body references any retired flattened relationship or actor column'
);

select extensions.ok(
  not exists (
    select 1
    from pg_policies
    where coalesce(qual,'') || ' ' || coalesce(with_check,'')
      ~* '(^|[^a-z0-9_])(unit_id|user_id|created_by|preapproval_id|parcel_id|authorized_user_id|recipient_user_id|actor_id|received_by|checked_in_by|checked_out_by|collected_by|verified_by|owner_user_id_snapshot|shared_with_user_id)([^a-z0-9_]|$)'
  ),
  'No active RLS policy expression references any retired flattened relationship or actor column'
);

select extensions.ok(
  (select count(*)=16
   from pg_constraint fk
   where fk.contype='f' and fk.convalidated
     and fk.conname in (
       'visitor_record_check_ins_visitor_records_id_fkey',
       'visitor_record_check_ins_profiles_id_fkey',
       'visitor_record_check_outs_visitor_records_id_fkey',
       'visitor_record_check_outs_profiles_id_fkey',
       'parcel_receivers_parcels_id_fkey',
       'parcel_receivers_profiles_id_fkey',
       'parcel_recipients_parcels_id_fkey',
       'parcel_recipients_profiles_id_fkey',
       'parcel_collection_collectors_parcel_collections_id_fkey',
       'parcel_collection_collectors_profiles_id_fkey',
       'parcel_collection_verifiers_parcel_collections_id_fkey',
       'parcel_collection_verifiers_profiles_id_fkey',
       'parcel_share_owners_parcel_shares_id_fkey',
       'parcel_share_owners_profiles_id_fkey',
       'parcel_share_recipients_parcel_shares_id_fkey',
       'parcel_share_recipients_profiles_id_fkey'
     )
     and exists (
       select 1 from pg_constraint pk
       where pk.contype='p' and pk.conrelid=fk.confrelid and pk.conkey=fk.confkey
     )),
  'All sixteen normalized child FKs reference actual parent/Profile PRIMARY KEY columns'
);

select * from extensions.finish();
rollback;
