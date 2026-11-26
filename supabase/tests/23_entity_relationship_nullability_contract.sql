-- CVPMS target relationship nullability contract.
-- Required relationship fields must be NOT NULL; only the explicitly optional
-- VisitorRecord, AuditLog actor and legacy RegistrationAccessKey Unit links may be NULL.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(2);

select extensions.ok(
  not exists (
    select 1
    from (values
      ('public','profiles','id'),
      ('public','user_notifications','id'),
      ('public','unit_memberships','residential_units_id'),
      ('public','unit_memberships','profiles_id'),
      ('public','visitor_pre_approvals','residential_units_id'),
      ('public','visitor_pre_approvals','profiles_id'),
      ('public','visitor_passes','visitor_pre_approvals_id'),
      ('public','parcels','residential_units_id'),
      ('public','parcel_collection_credentials','parcels_id'),
      ('public','parcel_collection_credentials','profiles_id'),
      ('public','parcel_collections','parcels_id'),
      ('public','parcel_notifications','parcels_id'),
      ('public','parcel_notifications','profiles_id'),
      ('public','parcel_shares','parcels_id'),
      ('public','visitor_record_check_ins','visitor_records_id'),
      ('public','visitor_record_check_ins','profiles_id'),
      ('public','visitor_record_check_outs','visitor_records_id'),
      ('public','visitor_record_check_outs','profiles_id'),
      ('public','parcel_receivers','parcels_id'),
      ('public','parcel_receivers','profiles_id'),
      ('public','parcel_recipients','parcels_id'),
      ('public','parcel_recipients','profiles_id'),
      ('public','parcel_collection_collectors','parcel_collections_id'),
      ('public','parcel_collection_collectors','profiles_id'),
      ('public','parcel_collection_verifiers','parcel_collections_id'),
      ('public','parcel_collection_verifiers','profiles_id'),
      ('public','parcel_share_owners','parcel_shares_id'),
      ('public','parcel_share_owners','profiles_id'),
      ('public','parcel_share_recipients','parcel_shares_id'),
      ('public','parcel_share_recipients','profiles_id')
    ) expected(table_schema,table_name,column_name)
    left join information_schema.columns actual
      on actual.table_schema=expected.table_schema
     and actual.table_name=expected.table_name
     and actual.column_name=expected.column_name
    where actual.column_name is null or actual.is_nullable <> 'NO'
  ),
  'All required Auth identity and target relationship FKs are NOT NULL across the 23-entity model'
);

select extensions.ok(
  not exists (
    select 1
    from (values
      ('public','visitor_records','visitor_pre_approvals_id'),
      ('public','visitor_records','residential_units_id'),
      ('public','audit_logs','profiles_id'),
      ('app_private','registration_access_keys','residential_units_id')
    ) expected(table_schema,table_name,column_name)
    left join information_schema.columns actual
      on actual.table_schema=expected.table_schema
     and actual.table_name=expected.table_name
     and actual.column_name=expected.column_name
    where actual.column_name is null or actual.is_nullable <> 'YES'
  ),
  'Only the confirmed walk-in/history and optional audit/key relationships remain nullable'
);

select * from extensions.finish();
rollback;
