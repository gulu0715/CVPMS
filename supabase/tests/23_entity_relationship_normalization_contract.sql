-- CVPMS 23-entity Phase 1 relationship normalization contract.
-- Run only against the isolated local Supabase database after all migrations
-- and the local demo fixture seed.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(21);

select extensions.has_column('public','profiles','profiles_id',
  'Profiles has its target surrogate identifier');

select extensions.ok(
  (select count(*) = 0 from public.profiles where profiles_id is null)
  and exists (
    select 1 from pg_constraint c
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
    where c.contype = 'p'
      and c.conrelid = 'public.profiles'::regclass
      and cardinality(c.conkey) = 1
      and a.attname = 'profiles_id'
  ),
  'Profiles target identifier is non-null and its actual PRIMARY KEY'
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
    = (select count(*) from public.visitor_records where status='checked_out'::public.visitor_status),
  'Only checked-out VisitorRecords have one normalized check-out row'
);

select extensions.ok(
  (select count(*) from public.parcel_receivers)
    = (select count(*) from public.parcels),
  'Every Parcel has exactly one normalized receiver'
);

select extensions.ok(
  (select count(*) from public.parcel_recipients)
    = (select count(*) from public.parcels where status in ('notified'::public.parcel_status,'collected'::public.parcel_status,'returned'::public.parcel_status)),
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
  has_table_privilege('authenticated','public.visitor_record_check_ins','SELECT')
  and has_table_privilege('authenticated','public.visitor_record_check_outs','SELECT')
  and has_table_privilege('authenticated','public.parcel_receivers','SELECT')
  and has_table_privilege('authenticated','public.parcel_recipients','SELECT')
  and has_table_privilege('authenticated','public.parcel_collection_collectors','SELECT')
  and has_table_privilege('authenticated','public.parcel_collection_verifiers','SELECT')
  and has_table_privilege('authenticated','public.parcel_share_owners','SELECT')
  and has_table_privilege('authenticated','public.parcel_share_recipients','SELECT')
  and not has_table_privilege('anon','public.visitor_record_check_ins','SELECT')
  and not has_table_privilege('anon','public.parcel_recipients','SELECT')
  and not has_table_privilege('service_role','public.parcel_recipients','SELECT')
  and (select count(*) = 8 from pg_policies
       where schemaname = 'public'
         and policyname in (
           'visitor_record_check_ins_read_parent',
           'visitor_record_check_outs_read_parent',
           'parcel_receivers_read_staff',
           'parcel_recipients_read_authorized_parent',
           'parcel_collection_collectors_read_authorized_parent',
           'parcel_collection_verifiers_read_authorized_parent',
           'parcel_share_owners_read_authorized_parent',
           'parcel_share_recipients_read_authorized_parent'
         )),
  'Authenticated reads of all eight normalized relationships are protected by parent-scoped RLS'
);

select extensions.ok(
  not exists (
    select 1 from pg_trigger
    where not tgisinternal
      and tgname in (
        'trg_sync_visitor_record_relationships',
        'trg_sync_parcel_relationships',
        'trg_sync_parcel_collection_relationships',
        'trg_sync_parcel_share_relationships'
      )
  ),
  'Legacy flattened-actor synchronization triggers are retired; child entities are authoritative'
);

select extensions.ok(
  exists (select 1 from pg_constraint where contype='p' and conrelid='public.visitor_records'::regclass
          and conkey = array[(select attnum from pg_attribute where attrelid='public.visitor_records'::regclass and attname='visitor_records_id')]::smallint[])
  and exists (select 1 from pg_constraint where contype='p' and conrelid='public.parcels'::regclass
              and conkey = array[(select attnum from pg_attribute where attrelid='public.parcels'::regclass and attname='parcels_id')]::smallint[])
  and exists (select 1 from pg_constraint where contype='p' and conrelid='public.parcel_collections'::regclass
              and conkey = array[(select attnum from pg_attribute where attrelid='public.parcel_collections'::regclass and attname='parcel_collections_id')]::smallint[])
  and exists (select 1 from pg_constraint where contype='p' and conrelid='public.parcel_shares'::regclass
              and conkey = array[(select attnum from pg_attribute where attrelid='public.parcel_shares'::regclass and attname='parcel_shares_id')]::smallint[]),
  'Normalized relationship parents use their target-named columns as actual PRIMARY KEYs'
);

select * from extensions.finish();
rollback;
