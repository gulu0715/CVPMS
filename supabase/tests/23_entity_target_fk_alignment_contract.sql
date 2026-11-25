-- CVPMS 23-entity target FK-alignment contract.
-- Run only on the isolated local Supabase database after all source migrations.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(18);

select extensions.has_column('public','unit_memberships','residential_units_id',
  'UnitMemberships exposes the target ResidentialUnits FK name');
select extensions.has_column('public','unit_memberships','profiles_id',
  'UnitMemberships exposes the target Profiles FK name');
select extensions.has_column('public','visitor_pre_approvals','residential_units_id',
  'VisitorPreApprovals exposes the target ResidentialUnits FK name');
select extensions.has_column('public','visitor_pre_approvals','profiles_id',
  'VisitorPreApprovals exposes the target Profiles FK name');
select extensions.has_column('public','visitor_passes','visitor_pre_approvals_id',
  'VisitorPasses exposes the target VisitorPreApprovals FK name');
select extensions.has_column('public','visitor_records','visitor_pre_approvals_id',
  'VisitorRecords exposes the target optional VisitorPreApprovals FK name');
select extensions.has_column('public','visitor_records','residential_units_id',
  'VisitorRecords exposes the target optional ResidentialUnits FK name');
select extensions.has_column('public','parcels','residential_units_id',
  'Parcels exposes the target ResidentialUnits FK name');
select extensions.has_column('public','parcel_collection_credentials','parcels_id',
  'ParcelCollectionCredentials exposes the target Parcels FK name');
select extensions.has_column('public','parcel_collection_credentials','profiles_id',
  'ParcelCollectionCredentials exposes the target Profiles FK name');
select extensions.has_column('public','parcel_collections','parcels_id',
  'ParcelCollections exposes the target Parcels FK name');
select extensions.has_column('public','parcel_notifications','parcels_id',
  'ParcelNotifications exposes the target Parcels FK name');
select extensions.has_column('public','parcel_notifications','profiles_id',
  'ParcelNotifications exposes the target Profiles FK name');
select extensions.has_column('public','parcel_shares','parcels_id',
  'ParcelShares exposes the target Parcels FK name');
select extensions.has_column('public','audit_logs','profiles_id',
  'AuditLogs exposes the target Profiles FK name');
select extensions.has_column('app_private','registration_access_keys','residential_units_id',
  'RegistrationAccessKeys exposes the target optional ResidentialUnits FK name');

select extensions.ok(
  (select count(*) = 16
   from pg_constraint
   where contype = 'f'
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
     )),
  'Every required legacy-entity target FK alias is backed by a real FK constraint'
);

select extensions.ok(
  not exists (
    select 1 from public.unit_memberships m
    join public.residential_units u on u.id = m.unit_id
    join public.profiles p on p.id = m.user_id
    where m.residential_units_id is distinct from u.residential_units_id
       or m.profiles_id is distinct from p.profiles_id
  )
  and not exists (
    select 1 from public.visitor_pre_approvals v
    join public.residential_units u on u.id = v.unit_id
    join public.profiles p on p.id = v.created_by
    where v.residential_units_id is distinct from u.residential_units_id
       or v.profiles_id is distinct from p.profiles_id
  )
  and not exists (
    select 1 from public.visitor_passes v
    join public.visitor_pre_approvals p on p.id = v.preapproval_id
    where v.visitor_pre_approvals_id is distinct from p.visitor_pre_approvals_id
  )
  and not exists (
    select 1 from public.parcels p
    join public.residential_units u on u.id = p.unit_id
    where p.residential_units_id is distinct from u.residential_units_id
  ),
  'Membership, pre-approval, pass and parcel target FK values mirror the legacy IDs'
);

select extensions.ok(
  not exists (
    select 1 from public.parcel_collection_credentials c
    join public.parcels p on p.id = c.parcel_id
    join public.profiles pr on pr.id = c.authorized_user_id
    where c.parcels_id is distinct from p.parcels_id
       or c.profiles_id is distinct from pr.profiles_id
  )
  and not exists (
    select 1 from public.parcel_collections c
    join public.parcels p on p.id = c.parcel_id
    where c.parcels_id is distinct from p.parcels_id
  )
  and not exists (
    select 1 from public.parcel_notifications n
    join public.parcels p on p.id = n.parcel_id
    join public.profiles pr on pr.id = n.recipient_user_id
    where n.parcels_id is distinct from p.parcels_id
       or n.profiles_id is distinct from pr.profiles_id
  )
  and not exists (
    select 1 from public.parcel_shares s
    join public.parcels p on p.id = s.parcel_id
    where s.parcels_id is distinct from p.parcels_id
  ),
  'Credential, collection, notification and share target FK values mirror the legacy IDs'
);

select extensions.ok(
  not exists (
    select 1 from public.audit_logs a
    left join public.profiles p on p.id = a.actor_id
    where (a.actor_id is null and a.profiles_id is not null)
       or (a.actor_id is not null and a.profiles_id is distinct from p.profiles_id)
  ),
  'AuditLogs target actor FK mirrors Profiles when the legacy actor exists'
);

select extensions.ok(
  not exists (
    select 1 from app_private.registration_access_keys k
    left join public.residential_units u on u.id = k.unit_id
    where (k.unit_id is null and k.residential_units_id is not null)
       or (k.unit_id is not null and k.residential_units_id is distinct from u.residential_units_id)
  ),
  'RegistrationAccessKeys target Unit FK mirrors existing optional Unit binding'
);

select extensions.ok(
  (select count(*) = 11 from pg_trigger
   where not tgisinternal
     and tgname in (
       'trg_unit_memberships_sync_target_fks',
       'trg_visitor_pre_approvals_sync_target_fks',
       'trg_visitor_passes_sync_target_fks',
       'trg_visitor_records_sync_target_fks',
       'trg_parcels_sync_target_fks',
       'trg_parcel_collection_credentials_sync_target_fks',
       'trg_parcel_collections_sync_target_fks',
       'trg_parcel_notifications_sync_target_fks',
       'trg_parcel_shares_sync_target_fks',
       'trg_audit_logs_sync_target_fks',
       'trg_registration_access_keys_sync_target_fks'
     )),
  'All legacy-to-target FK synchronization triggers exist'
);

select * from extensions.finish();
rollback;
