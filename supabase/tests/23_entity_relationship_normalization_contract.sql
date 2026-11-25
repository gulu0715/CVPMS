-- CVPMS 23-entity Phase 1 relationship normalization contract.
-- Run only against the isolated local Supabase database after all migrations
-- and the local demo fixture seed.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(22);

select extensions.has_column('public','profiles','profiles_id',
  'Profiles has its target surrogate identifier');

select extensions.ok(
  (select count(*) = 0 from public.profiles where profiles_id is null)
  and exists (
    select 1 from pg_indexes
    where schemaname='public'
      and tablename='profiles'
      and indexname='uq_profiles_profiles_id'
      and indexdef ilike '%unique%'
  ),
  'Profiles target identifier is non-null and unique'
);

select extensions.has_table('public','visitor_record_check_ins',
  'VisitorRecordCheckIns exists');
select extensions.has_table('public','visitor_record_check_outs',
  'VisitorRecordCheckOuts exists');
select extensions.has_table('public','parcel_receivers',
  'ParcelReceivers exists');
select extensions.has_table('public','parcel_recipients',
  'ParcelRecipients exists');
select extensions.has_table('public','parcel_collection_collectors',
  'ParcelCollectionCollectors exists');
select extensions.has_table('public','parcel_collection_verifiers',
  'ParcelCollectionVerifiers exists');
select extensions.has_table('public','parcel_share_owners',
  'ParcelShareOwners exists');
select extensions.has_table('public','parcel_share_recipients',
  'ParcelShareRecipients exists');

select extensions.ok(
  (select count(*) from public.visitor_record_check_ins)
    = (select count(*) from public.visitor_records),
  'Every VisitorRecord has exactly one normalized check-in row'
);

select extensions.ok(
  (select count(*) from public.visitor_record_check_outs)
    = (select count(*) from public.visitor_records where checked_out_by is not null),
  'Only checked-out VisitorRecords have one normalized check-out row'
);

select extensions.ok(
  (select count(*) from public.parcel_receivers)
    = (select count(*) from public.parcels),
  'Every Parcel has exactly one normalized receiver'
);

select extensions.ok(
  (select count(*) from public.parcel_recipients)
    = (select count(*) from public.parcels where recipient_user_id is not null),
  'Only assigned Parcels have a normalized Owner relationship'
);

select extensions.ok(
  (select count(*) from public.parcel_collection_collectors)
    = (select count(*) from public.parcel_collections),
  'Every successful collection has one actual collector'
);

select extensions.ok(
  (select count(*) from public.parcel_collection_verifiers)
    = (select count(*) from public.parcel_collections),
  'Every successful collection has one staff verifier'
);

select extensions.ok(
  (select count(*) from public.parcel_share_owners)
    = (select count(*) from public.parcel_shares)
  and (select count(*) from public.parcel_share_recipients)
    = (select count(*) from public.parcel_shares),
  'Every individual share grant has exactly one Owner snapshot and one Delegate'
);

select extensions.ok(
  not exists (
    select 1
    from (values
      ('visitor_record_check_ins'::text),
      ('visitor_record_check_outs'),
      ('parcel_receivers'),
      ('parcel_recipients'),
      ('parcel_collection_collectors'),
      ('parcel_collection_verifiers'),
      ('parcel_share_owners'),
      ('parcel_share_recipients')
    ) as t(table_name)
    join pg_class c on c.oid = format('public.%I', t.table_name)::regclass
    where not c.relrowsecurity
  ),
  'RLS is enabled on all eight new public relationship tables'
);

select extensions.ok(
  not has_table_privilege('anon','public.visitor_record_check_ins','SELECT')
  and not has_table_privilege('authenticated','public.visitor_record_check_ins','SELECT')
  and not has_table_privilege('anon','public.parcel_recipients','SELECT')
  and not has_table_privilege('authenticated','public.parcel_recipients','SELECT')
  and not has_table_privilege('service_role','public.parcel_recipients','SELECT'),
  'New relationship entities are not directly readable by client or service roles'
);

select extensions.ok(
  (select count(*) = 4
   from pg_trigger
   where not tgisinternal
     and tgname in (
       'trg_sync_visitor_record_relationships',
       'trg_sync_parcel_relationships',
       'trg_sync_parcel_collection_relationships',
       'trg_sync_parcel_share_relationships'
     )),
  'All four legacy-to-normalized synchronization triggers exist'
);

select extensions.ok(
  exists (select 1 from pg_indexes where schemaname='public' and indexname='uq_visitor_records_target_id')
  and exists (select 1 from pg_indexes where schemaname='public' and indexname='uq_parcels_target_id')
  and exists (select 1 from pg_indexes where schemaname='public' and indexname='uq_parcel_collections_target_id')
  and exists (select 1 from pg_indexes where schemaname='public' and indexname='uq_parcel_shares_target_id'),
  'Normalized relationship FKs have unique target parent identifiers'
);

select * from extensions.finish();
rollback;
