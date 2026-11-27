-- CVPMS 3NF and privacy contract tests.
-- Run only against an isolated local Supabase database after all migrations.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(41);

select extensions.has_column('public','parcels','recipient_name_snapshot',
  'parcel recipient display name is explicitly a historical snapshot');
select extensions.ok(not exists (
  select 1 from information_schema.columns
  where table_schema='public' and table_name='parcels' and column_name='recipient_name'
), 'Parcels stores only the confirmed recipient_name_snapshot field');
select extensions.ok(not exists (
  select 1 from information_schema.columns
  where table_schema='public' and table_name='parcels' and column_name='collected_by'
), 'collected_by is stored only on parcel_collections');
select extensions.ok(not exists (
  select 1 from information_schema.columns
  where table_schema='public' and table_name='parcels' and column_name='collected_at'
), 'collection timestamp is stored only on parcel_collections');

select extensions.has_column('public','parcel_share_owners','profiles_id',
  'share Owner is represented by ParcelShareOwners');
select extensions.has_column('public','parcel_share_recipients','profiles_id',
  'Delegate is represented by ParcelShareRecipients');
select extensions.ok(not exists (
  select 1 from information_schema.columns
  where table_schema='public' and table_name='parcel_shares' and column_name='owner_user_id'
), 'legacy owner_user_id duplicate column is renamed');
select extensions.ok(not exists (
  select 1 from information_schema.columns
  where table_schema='public' and table_name='parcel_shares' and column_name='status'
), 'share status is not duplicated beside revoked_at');
select extensions.has_column('public','parcel_shares','revoked_at',
  'revoked_at is the canonical share lifecycle field');
select extensions.ok(
  position('for update of parcel' in lower(pg_get_functiondef('public.resident_share_parcel(uuid,uuid)'::regprocedure))) > 0
  and position('parcel_already_shared_with_delegate' in lower(pg_get_functiondef('public.resident_share_parcel(uuid,uuid)'::regprocedure))) > 0
  and position('s.revoked_at is null' in lower(pg_get_functiondef('public.resident_share_parcel(uuid,uuid)'::regprocedure))) > 0,
  'Share RPC serializes by Parcel and rejects duplicate active Owner/Delegate grants'
);

select extensions.has_column('public','parcel_collection_credentials','otp_hash',
  'collection credentials retain only a hashed OTP');
select extensions.has_column('public','parcel_collection_credentials','profiles_id',
  'each collection credential belongs to one authorized Profile');
select extensions.ok(not exists (
  select 1 from information_schema.columns
  where table_schema='public' and table_name='parcel_collection_credentials'
    and column_name in ('credential_type','created_by')
), 'credential role and creator duplicates are removed and derived from current authorization');

select extensions.has_column('public','parcel_collections','parcels_id',
  'canonical collection event references its Parcel');
select extensions.has_column('public','parcel_collection_collectors','profiles_id',
  'actual Resident collector is represented by ParcelCollectionCollectors');
select extensions.has_column('public','parcel_collection_verifiers','profiles_id',
  'verifying staff Profile is represented by ParcelCollectionVerifiers');
select extensions.has_column('public','parcel_collection_verifiers','verified_at',
  'verification timestamp is stored on ParcelCollectionVerifiers');

select extensions.ok((select relrowsecurity from pg_class where oid='public.parcels'::regclass),
  'RLS is enabled on parcels');
select extensions.ok((select relrowsecurity from pg_class where oid='public.parcel_shares'::regclass),
  'RLS is enabled on parcel_shares');
select extensions.ok((select relrowsecurity from pg_class where oid='public.parcel_collection_credentials'::regclass),
  'RLS is enabled on parcel collection credentials');
select extensions.ok((select relrowsecurity from pg_class where oid='public.parcel_notifications'::regclass),
  'RLS is enabled on parcel_notifications');

select extensions.ok(exists (
  select 1 from pg_policies
  where schemaname='public' and tablename='parcels'
    and policyname='parcels_read_owner_or_active_share_or_staff'
    and cmd='SELECT' and qual ilike '%can_access_parcel%'
), 'parcel SELECT policy uses the centralized Owner/Delegate authorization predicate');
select extensions.ok(exists (
  select 1 from pg_policies
  where schemaname='public' and tablename='parcel_collections'
    and policyname='collections_read_owner_or_active_share_or_staff'
    and cmd='SELECT' and qual ilike '%can_access_parcel%'
), 'collection history is limited to Owner, active Delegate, or staff');
select extensions.ok(exists (
  select 1 from pg_policies
  where schemaname='public' and tablename='parcel_shares'
    and policyname='parcel_shares_read_related'
    and cmd='SELECT' and qual ilike '%can_access_parcel_share%'
), 'share SELECT policy delegates party visibility to the non-recursive authorization helper');
select extensions.ok(
  position(
    'share_row.revoked_at is null'
    in pg_get_functiondef('app_private.can_access_parcel_share(uuid,uuid)'::regprocedure)
  ) > 0,
  'the private authorization helper preserves Owner history and hides revoked Delegate grants'
);
select extensions.ok(exists (
  select 1 from pg_policies
  where schemaname='public' and tablename='parcel_notifications'
    and policyname='notifications_read_own'
    and cmd='SELECT' and qual ilike '%profiles_id%'
    and qual not ilike '%is_admin%'
    and qual not ilike '%is_guard%'
), 'notification inbox is strictly private to its named recipient');
select extensions.ok(exists (
  select 1 from pg_policies
  where schemaname='public' and tablename='parcel_notifications'
    and policyname='notifications_update_own'
    and cmd='UPDATE' and qual ilike '%profiles_id%'
    and with_check ilike '%profiles_id%'
), 'a Resident can update only their own notification row');

select extensions.ok(
  not has_table_privilege('authenticated','public.parcel_collection_credentials','SELECT')
  and not has_table_privilege('authenticated','public.parcel_collection_credentials','INSERT')
  and not has_table_privilege('authenticated','public.parcel_collection_credentials','UPDATE')
  and not has_table_privilege('authenticated','public.parcel_collection_credentials','DELETE'),
  'authenticated clients have no direct access to OTP credential rows');
select extensions.ok(
  has_table_privilege('authenticated','public.parcel_shares','SELECT')
  and not has_table_privilege('authenticated','public.parcel_shares','INSERT')
  and not has_table_privilege('authenticated','public.parcel_shares','UPDATE')
  and not has_table_privilege('authenticated','public.parcel_shares','DELETE'),
  'parcel shares are readable only through RLS and writable only through checked RPCs');
select extensions.ok(
  has_table_privilege('authenticated','public.parcels','SELECT')
  and not has_table_privilege('authenticated','public.parcels','INSERT')
  and not has_table_privilege('authenticated','public.parcels','UPDATE')
  and not has_table_privilege('authenticated','public.parcels','DELETE')
  and has_table_privilege('authenticated','public.parcel_collections','SELECT')
  and not has_table_privilege('authenticated','public.parcel_collections','INSERT')
  and not has_table_privilege('authenticated','public.parcel_collections','UPDATE')
  and not has_table_privilege('authenticated','public.parcel_collections','DELETE'),
  'parcel and collection mutations are restricted to server-checked RPCs');
select extensions.ok(
  has_table_privilege('authenticated','public.parcel_notifications','SELECT')
  and not has_table_privilege('authenticated','public.parcel_notifications','UPDATE')
  and has_column_privilege('authenticated','public.parcel_notifications','read_at','UPDATE')
  and not has_table_privilege('authenticated','public.parcel_notifications','INSERT')
  and not has_table_privilege('authenticated','public.parcel_notifications','DELETE'),
  'notification clients can read their inbox and update only read_at');

select extensions.ok(exists (
  select 1 from pg_proc p
  where p.oid='app_private.can_access_parcel(uuid,uuid)'::regprocedure
    and p.prosecdef
    and coalesce(array_to_string(p.proconfig,','),'') ilike '%search_path=%'
), 'private parcel authorization helper is SECURITY DEFINER with a fixed search_path');
select extensions.ok(
  has_function_privilege('authenticated','app_private.can_access_parcel(uuid,uuid)','EXECUTE')
  and not has_function_privilege('anon','app_private.can_access_parcel(uuid,uuid)','EXECUTE'),
  'private parcel authorization helper is callable by authenticated policies but not anonymous users');

select extensions.ok(
  position('recipient_name_snapshot' in pg_get_functiondef('public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)'::regprocedure)) > 0
  and position('return query select v_parcels_id, null::text, null::timestamptz' in pg_get_functiondef('public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)'::regprocedure)) > 0,
  'Guard intake writes the historical name snapshot and never returns OTP plaintext');
select extensions.ok(
  position('parcel_share_owners' in pg_get_functiondef('public.resident_share_parcel(uuid,uuid)'::regprocedure)) > 0
  and position('parcel_share_recipients' in pg_get_functiondef('public.resident_share_parcel(uuid,uuid)'::regprocedure)) > 0,
  'parcel sharing writes immutable Owner history and uses revoked_at for active state');
select extensions.ok(
  position('credential_type' in lower(pg_get_functiondef('public.resident_generate_parcel_collection_otp(uuid)'::regprocedure))) = 0
  and position('revoked_at' in lower(pg_get_functiondef('public.resident_generate_parcel_collection_otp(uuid)'::regprocedure))) > 0,
  'OTP generation derives authorization from the current Owner/Delegate relationship');
select extensions.ok(
  position('p_collector_profiles_id' in lower(pg_get_functiondef('public.guard_verify_parcel_collection_otp(uuid,uuid,text)'::regprocedure))) > 0
  and position('parcel_collection_collectors' in lower(pg_get_functiondef('public.guard_verify_parcel_collection_otp(uuid,uuid,text)'::regprocedure))) > 0
  and position('parcel_collection_verifiers' in lower(pg_get_functiondef('public.guard_verify_parcel_collection_otp(uuid,uuid,text)'::regprocedure))) > 0,
  'OTP verification rechecks current authorization and writes collection facts only to parcel_collections');
select extensions.ok(
  position('revoked_at' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) > 0
  and position('profiles_id' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) > 0
  and position('parcel_recipients' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) > 0
  and position('recipient_name_snapshot = null' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) = 0,
  'Admin Unit removal revokes shares, returns pending parcels to staff-only queue, and preserves historical name snapshots');
select extensions.ok(
  position('case when s.revoked_at is null then ''active'' else ''revoked'' end' in lower(pg_get_functiondef('public.resident_list_parcel_shares(uuid)'::regprocedure))) > 0,
  'share management API derives its display status from revoked_at');


select extensions.ok(
  to_regprocedure('public.admin_approve_existing_household_member(uuid)') is null
  and to_regprocedure('public.admin_approve_resident_to_unit(uuid,uuid)') is null
  and to_regprocedure('public.admin_assign_primary_resident(uuid,uuid)') is null
  and to_regprocedure('public.admin_change_primary_resident(uuid,uuid)') is null
  and to_regprocedure('public.admin_create_unit(text,text,text)') is null
  and to_regprocedure('public.guard_register_parcel(uuid,text,text,text,text)') is null
  and to_regprocedure('public.guard_verify_parcel_otp(uuid,text)') is null
  and to_regprocedure('public.resident_accept_household_invitation(text)') is null
  and to_regprocedure('public.resident_invite_household_member(uuid,text,integer)') is null
  and to_regprocedure('public.resident_revoke_household_invitation(uuid)') is null
  and to_regprocedure('public.resident_revoke_household_member(uuid,uuid)') is null,
  'retired Primary, invitation, approval and unit-wide parcel OTP RPCs are physically removed'
);


select extensions.ok(
  exists (select 1 from pg_indexes where schemaname='public' and indexname='ix_parcel_shares_parcels_created_at')
  and exists (select 1 from pg_indexes where schemaname='public' and indexname='ix_parcel_share_owners_profiles_shares')
  and exists (select 1 from pg_indexes where schemaname='public' and indexname='ix_parcel_share_recipients_profiles_shares')
  and exists (select 1 from pg_indexes where schemaname='public' and indexname='ix_parcel_collection_credentials_profiles_parcels')
  and exists (select 1 from pg_indexes where schemaname='app_private' and indexname='ix_registration_access_keys_residential_units_history'),
  'target FK and normalized child indexes support Parcel history, sharing, credential and Unit-key lookups'
);

select * from extensions.finish();
rollback;
