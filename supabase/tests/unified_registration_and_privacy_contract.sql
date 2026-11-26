-- pgTAP contract checks for the CVPMS registration and privacy migrations.
-- Run against an isolated local database after all migrations have been applied.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(47);

select extensions.ok(to_regclass('public.parcels') is not null, 'parcels table exists');
select extensions.ok(to_regclass('public.parcel_collections') is not null, 'parcel_collections table exists');
select extensions.ok(to_regclass('public.parcel_shares') is not null, 'parcel_shares table exists');
select extensions.ok(to_regclass('public.parcel_collection_credentials') is not null, 'private parcel credentials table exists');

select extensions.ok(
  exists (
    select 1
    from public.parcel_recipients pr
    join public.parcels p on p.parcels_id = pr.parcels_id
    join public.profiles owner_profile on owner_profile.profiles_id = pr.profiles_id
    join auth.users auth_owner on auth_owner.id = owner_profile.id
    where p.tracking_reference = 'JTMY8361940275'
      and auth_owner.email = 'alicia.tan@cvpms.test'
  )
  and not exists (
    select 1 from public.parcel_recipients pr
    join public.parcels p on p.parcels_id = pr.parcels_id
    where p.tracking_reference = 'DHLMY6018724592'
  ),
  'assigned Parcel has a normalized Owner row and an unassigned staff parcel has no Owner row'
);
select extensions.ok(
  exists (
    select 1 from information_schema.columns
    where table_schema='app_private' and table_name='registration_access_keys' and column_name='residential_units_id'
  ),
  'Unit Access Keys are bound to a residential Unit'
);

select extensions.ok((select relrowsecurity from pg_class where oid='public.parcels'::regclass), 'RLS is enabled on parcels');
select extensions.ok((select relrowsecurity from pg_class where oid='public.parcel_collections'::regclass), 'RLS is enabled on parcel_collections');
select extensions.ok((select relrowsecurity from pg_class where oid='public.parcel_shares'::regclass), 'RLS is enabled on parcel_shares');
select extensions.ok((select relrowsecurity from pg_class where oid='public.parcel_collection_credentials'::regclass), 'RLS is enabled on parcel collection credentials');
select extensions.ok((select relrowsecurity from pg_class where oid='public.parcel_notifications'::regclass), 'RLS is enabled on parcel notifications');

select extensions.ok(
  exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='parcels'
      and policyname='parcels_read_owner_or_active_share_or_staff'
      and cmd='SELECT'
  ),
  'parcel reads use the owner-or-active-share policy'
);
select extensions.ok(
  exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='parcel_shares'
      and policyname='parcel_shares_read_related'
      and cmd='SELECT'
  ),
  'parcel share rows are limited to related users and staff'
);
select extensions.ok(
  exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='parcel_notifications'
      and policyname='notifications_read_own'
      and cmd='SELECT'
      and qual ilike '%profiles_id%'
      and qual ilike '%current_profile_id%'
      and qual not ilike '%is_admin%'
  ),
  'notifications are visible only to their named recipient'
);

select extensions.ok(
  not has_table_privilege('authenticated','public.parcel_collection_credentials','SELECT'),
  'authenticated clients cannot read OTP hashes'
);
select extensions.ok(
  not has_table_privilege('authenticated','public.parcel_notifications','UPDATE')
  and has_column_privilege('authenticated','public.parcel_notifications','read_at','UPDATE'),
  'authenticated clients can update only the read timestamp, not notification contents'
);
select extensions.ok(
  not has_table_privilege('authenticated','public.parcel_notifications','INSERT')
  and not has_table_privilege('authenticated','public.parcel_notifications','DELETE'),
  'authenticated clients cannot forge or delete notification rows'
);

select extensions.ok(
  not has_function_privilege('anon','public.resolve_unit_access_key(text)','EXECUTE'),
  'anonymous clients cannot call the Unit Access Key resolver'
);
select extensions.ok(
  not has_function_privilege('authenticated','public.resolve_unit_access_key(text)','EXECUTE'),
  'signed-in clients cannot call the Unit Access Key resolver directly'
);
select extensions.ok(
  has_function_privilege('service_role','public.resolve_unit_access_key(text)','EXECUTE'),
  'only the trusted Edge Function service role can resolve Unit Access Keys'
);

select extensions.ok(
  not has_function_privilege('authenticated','public.resident_assign_unit_after_registration(uuid,uuid)','EXECUTE'),
  'Resident clients cannot self-assign membership through the internal registration RPC'
);
select extensions.ok(
  has_function_privilege('service_role','public.resident_assign_unit_after_registration(uuid,uuid)','EXECUTE'),
  'the trusted registration Edge Function can assign an active membership'
);
select extensions.ok(
  to_regprocedure('public.admin_approve_resident_to_unit(uuid,uuid)') is null,
  'legacy Resident Admin approval RPC is physically removed'
);
select extensions.ok(
  to_regprocedure('public.admin_assign_primary_resident(uuid,uuid)') is null
  and to_regprocedure('public.admin_change_primary_resident(uuid,uuid)') is null,
  'legacy Primary Resident hierarchy RPCs are physically removed'
);
select extensions.ok(
  to_regprocedure('public.resident_invite_household_member(uuid,text,integer)') is null
  and to_regprocedure('public.resident_accept_household_invitation(text)') is null
  and to_regprocedure('public.resident_revoke_household_invitation(uuid)') is null
  and to_regprocedure('public.resident_revoke_household_member(uuid,uuid)') is null,
  'legacy household invitation and member-management RPCs are physically removed'
);

select extensions.ok(
  to_regprocedure('public.admin_create_unit_with_generated_key(text,text,text)') is not null
  and to_regprocedure('public.admin_rotate_unit_access_key(uuid)') is not null
  and to_regprocedure('public.admin_revoke_unit_access_key(uuid)') is not null,
  'Admin Unit Access Key create, rotate and revoke RPCs exist'
);
select extensions.ok(
  to_regprocedure('public.guard_register_parcel(uuid,text,text,text,text)') is null
  and to_regprocedure('public.guard_verify_parcel_otp(uuid,text)') is null,
  'legacy Guard RPCs that expose the old unit-wide OTP are physically removed'
);
select extensions.ok(
  to_regprocedure('public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)') is not null
  and to_regprocedure('public.resident_share_parcel(uuid,uuid)') is not null
  and to_regprocedure('public.resident_revoke_parcel_share(uuid)') is not null
  and to_regprocedure('public.resident_generate_parcel_collection_otp(uuid)') is not null
  and to_regprocedure('public.guard_assign_parcel_owner(uuid,uuid)') is not null
  and to_regprocedure('public.resident_list_parcel_shares(uuid)') is not null,
  'Owner, Delegate and staff parcel privacy RPCs exist'
);

select extensions.ok(
  position(
    'return query select v_parcels_id, null::text, null::timestamptz'
    in pg_get_functiondef('public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)'::regprocedure)
  ) > 0,
  'Guard parcel intake never returns the Owner OTP plaintext'
);
select extensions.ok(
  position(
    'return query select v_share_id'
    in pg_get_functiondef('public.resident_share_parcel(uuid,uuid)'::regprocedure)
  ) > 0,
  'Owner sharing never returns the Delegate OTP plaintext'
);
select extensions.ok(
  position('15 minutes' in pg_get_functiondef('public.resident_generate_parcel_collection_otp(uuid)'::regprocedure)) > 0
  and position('v_owner_profiles_id is null' in pg_get_functiondef('public.resident_generate_parcel_collection_otp(uuid)'::regprocedure)) > 0,
  'OTP expires after 15 minutes and unassigned parcels cannot generate a Resident OTP'
);
select extensions.ok(
  position('parcel.status in' in pg_get_functiondef('public.resident_generate_parcel_collection_otp(uuid)'::regprocedure)) > 0
  and position('received' in pg_get_functiondef('public.resident_generate_parcel_collection_otp(uuid)'::regprocedure)) > 0
  and position('notified' in pg_get_functiondef('public.resident_generate_parcel_collection_otp(uuid)'::regprocedure)) > 0,
  'OTP generation is limited to parcels awaiting collection, not returned or completed parcels'
);

select extensions.ok(
  not exists (
    select 1 from pg_indexes
    where schemaname='public'
      and indexname in ('unit_memberships_one_active_primary_per_unit','uq_one_active_primary_per_unit')
  ),
  'the one-Primary-per-Unit uniqueness rule is removed'
);
select extensions.ok(
  position('length(trim(p_unit_access_key)) in (16, 32)' in pg_get_functiondef('public.resolve_unit_access_key(text)'::regprocedure)) > 0
  and position('[^A-Za-z0-9]' in pg_get_functiondef('public.resolve_unit_access_key(text)'::regprocedure)) > 0
  and position('extensions.crypt(lower(trim(p_unit_access_key)), k.key_hash) = k.key_hash' in pg_get_functiondef('public.resolve_unit_access_key(text)'::regprocedure)) > 0,
  'Unit Key resolver accepts only 16- or 32-character alphanumeric keys'
);
select extensions.ok(
  not has_function_privilege('anon','public.handle_new_user()','EXECUTE')
  and not has_function_privilege('authenticated','public.handle_new_user()','EXECUTE'),
  'Auth profile trigger cannot be invoked as a public RPC'
);

select extensions.ok(
  to_regprocedure('public.admin_remove_resident_from_unit(uuid,uuid)') is not null
  and pg_get_function_result('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure) = 'jsonb',
  'Admin Resident Unit removal RPC exists and returns a structured result'
);
select extensions.ok(
  exists (
    select 1 from pg_proc p
    where p.oid = 'public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure
      and p.prosecdef
      and coalesce(array_to_string(p.proconfig, ','), '') ilike '%search_path=%'
  ),
  'Admin Resident Unit removal runs as SECURITY DEFINER with a fixed search path'
);
select extensions.ok(
  has_function_privilege('authenticated','public.admin_remove_resident_from_unit(uuid,uuid)','EXECUTE')
  and not has_function_privilege('anon','public.admin_remove_resident_from_unit(uuid,uuid)','EXECUTE'),
  'only authenticated callers can reach the Admin-checked Resident Unit removal RPC'
);
select extensions.ok(
  position('set is_active = false' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) > 0
  and position('delete from public.parcel_recipients' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) > 0
  and position('unassigned' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) > 0,
  'Resident removal disables membership and returns pending parcels to the staff-only unassigned queue'
);
select extensions.ok(
  position('revoked_at = now()' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) > 0
  and position('parcel_share_revoked' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) > 0
  and position('parcel_notifications' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) > 0,
  'Resident removal revokes active shares and notifies the other participant'
);
select extensions.ok(
  position('used_at is null' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) > 0
  and position('revoked_at = now()' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) > 0,
  'Resident removal revokes unused collection credentials while preserving used credential history'
);
select extensions.ok(
  position('admin_rotate_unit_access_key' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) > 0
  and position('registration_access_keys' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) > 0
  and position('resident_removed_from_unit' in lower(pg_get_functiondef('public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure))) > 0,
  'Resident removal rotates or revokes the Unit Key and records an audit event'
);

select extensions.ok(
  to_regprocedure('public.admin_list_unit_access_key_status()') is not null,
  'Admin Unit Access Key status RPC is present with the no-argument signature expected by PostgREST'
);
select extensions.ok(
  has_function_privilege('authenticated', 'public.admin_list_unit_access_key_status()', 'EXECUTE'),
  'authenticated role can invoke the Admin-gated Unit Access Key status RPC'
);
select extensions.ok(
  exists (
    select 1
    from pg_index i
    join pg_class idx on idx.oid = i.indexrelid
    join pg_namespace ns on ns.oid = idx.relnamespace
    where ns.nspname = 'app_private'
      and idx.relname = 'uq_registration_access_keys_one_active_per_residential_unit'
      and i.indisunique
      and pg_get_indexdef(i.indexrelid) ilike '%(residential_units_id)%'
      and pg_get_expr(i.indpred, i.indrelid) ilike '%is_active%'
      and pg_get_expr(i.indpred, i.indrelid) ilike '%residential_units_id%'
  ),
  'active Unit Access Keys are unique by the target ResidentialUnits foreign key'
);
select extensions.ok(
  not has_function_privilege('anon', 'public.admin_list_unit_access_key_status()', 'EXECUTE'),
  'anonymous role cannot invoke the Unit Access Key status RPC'
);

select extensions.ok(
  position('m.profiles_id <> v_profile_id' in lower(pg_get_functiondef('public.resident_get_household_overview()'::regprocedure))) > 0,
  'Household Members lists only other active Residents and does not repeat the current Resident'
);

select * from extensions.finish();
rollback;
