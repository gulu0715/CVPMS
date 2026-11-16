-- Run only after the unified source migrations have been applied to an isolated test database.
-- This test is read-only and intentionally fails fast when any security invariant is missing.
do $contract$
declare
  v_rls boolean;
  v_function_def text;
begin
  if to_regclass('public.parcels') is null
     or to_regclass('public.parcel_collections') is null
     or to_regclass('public.parcel_shares') is null
     or to_regclass('public.parcel_collection_credentials') is null then
    raise exception 'CVPMS privacy tables are missing; apply the foundation migration first';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='parcels' and column_name='recipient_user_id'
  ) then
    raise exception 'parcels.recipient_user_id is required';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema='app_private' and table_name='registration_access_keys' and column_name='unit_id'
  ) then
    raise exception 'registration_access_keys.unit_id is required';
  end if;

  select c.relrowsecurity into v_rls
  from pg_class c where c.oid='public.parcels'::regclass;
  if not coalesce(v_rls,false) then raise exception 'RLS must be enabled on parcels'; end if;

  select c.relrowsecurity into v_rls
  from pg_class c where c.oid='public.parcel_collections'::regclass;
  if not coalesce(v_rls,false) then raise exception 'RLS must be enabled on parcel_collections'; end if;

  select c.relrowsecurity into v_rls
  from pg_class c where c.oid='public.parcel_shares'::regclass;
  if not coalesce(v_rls,false) then raise exception 'RLS must be enabled on parcel_shares'; end if;

  select c.relrowsecurity into v_rls
  from pg_class c where c.oid='public.parcel_collection_credentials'::regclass;
  if not coalesce(v_rls,false) then raise exception 'RLS must be enabled on parcel_collection_credentials'; end if;

  select c.relrowsecurity into v_rls
  from pg_class c where c.oid='public.parcel_notifications'::regclass;
  if not coalesce(v_rls,false) then raise exception 'RLS must be enabled on parcel_notifications'; end if;

  if not exists (
    select 1 from pg_policies
    where schemaname='public'
      and tablename='parcel_notifications'
      and policyname='notifications_read_own'
      and cmd='SELECT'
      and qual ilike '%auth.uid%'
      and qual not ilike '%is_admin%'
  ) then
    raise exception 'Parcel notifications must be recipient-only';
  end if;

  if has_table_privilege('authenticated','public.parcel_collection_credentials','SELECT') then
    raise exception 'Android authenticated clients must not SELECT collection credentials';
  end if;

  if has_table_privilege('authenticated','public.parcel_notifications','UPDATE') then
    raise exception 'Authenticated clients must not have unrestricted notification UPDATE';
  end if;
  if not has_column_privilege('authenticated','public.parcel_notifications','read_at','UPDATE') then
    raise exception 'Authenticated users must be able to mark their own notifications as read';
  end if;
  if has_table_privilege('authenticated','public.parcel_notifications','INSERT')
     or has_table_privilege('authenticated','public.parcel_notifications','DELETE') then
    raise exception 'Authenticated users must not create or delete notification rows';
  end if;

  if has_function_privilege('anon','public.resolve_unit_access_key(text)','EXECUTE')
     or has_function_privilege('authenticated','public.resolve_unit_access_key(text)','EXECUTE') then
    raise exception 'Unit Access Key resolver must not be directly callable by anon/authenticated';
  end if;
  if not has_function_privilege('service_role','public.resolve_unit_access_key(text)','EXECUTE') then
    raise exception 'service_role must be able to resolve Unit Access Keys';
  end if;

  if has_function_privilege('authenticated','public.resident_assign_unit_after_registration(uuid,uuid)','EXECUTE') then
    raise exception 'Resident clients must not call membership assignment directly';
  end if;
  if not has_function_privilege('service_role','public.resident_assign_unit_after_registration(uuid,uuid)','EXECUTE') then
    raise exception 'service_role must be able to assign a registration membership';
  end if;

  if has_function_privilege('authenticated','public.admin_approve_resident_to_unit(uuid,uuid)','EXECUTE') then
    raise exception 'legacy Resident Admin approval RPC must be retired';
  end if;

  if has_function_privilege('authenticated','public.admin_assign_primary_resident(uuid,uuid)','EXECUTE')
     or has_function_privilege('authenticated','public.admin_change_primary_resident(uuid,uuid)','EXECUTE') then
    raise exception 'legacy Primary Resident hierarchy RPCs must be retired';
  end if;
  if has_function_privilege('authenticated','public.resident_invite_household_member(uuid,text,integer)','EXECUTE') then
    raise exception 'legacy household invitation RPC must be retired';
  end if;

  if to_regprocedure('public.admin_create_unit_with_generated_key(text,text,text)') is null
     or to_regprocedure('public.admin_rotate_unit_access_key(uuid)') is null
     or to_regprocedure('public.admin_revoke_unit_access_key(uuid)') is null then
    raise exception 'Admin Unit Access Key lifecycle RPCs are missing';
  end if;

  if to_regprocedure('public.guard_register_parcel_for_resident(uuid,uuid,text,text,text)') is null
     or to_regprocedure('public.resident_share_parcel(uuid,uuid)') is null
     or to_regprocedure('public.resident_revoke_parcel_share(uuid)') is null
     or to_regprocedure('public.resident_generate_parcel_collection_otp(uuid)') is null
     or to_regprocedure('public.guard_assign_parcel_owner(uuid,uuid)') is null
     or to_regprocedure('public.resident_list_parcel_shares(uuid)') is null then
    raise exception 'Owner/Delegate parcel privacy RPCs are missing';
  end if;

  select pg_get_functiondef('public.guard_register_parcel_for_resident(uuid,uuid,text,text,text)'::regprocedure)
    into v_function_def;
  if position('return query select v_id, null::text, null::timestamptz' in v_function_def) = 0 then
    raise exception 'Guard parcel intake must not return Owner OTP plaintext';
  end if;

  select pg_get_functiondef('public.resident_share_parcel(uuid,uuid)'::regprocedure)
    into v_function_def;
  if position('return query select v_share_id, null::text, null::timestamptz' in v_function_def) = 0 then
    raise exception 'Owner share operation must not return Delegate OTP plaintext';
  end if;

  select pg_get_functiondef('public.resident_generate_parcel_collection_otp(uuid)'::regprocedure)
    into v_function_def;
  if position('15 minutes' in v_function_def) = 0 then
    raise exception 'Parcel OTP must use the configured short expiry';
  end if;
  if position('v_owner is null' in v_function_def) = 0 then
    raise exception 'Unassigned parcels must never receive a Resident OTP';
  end if;

  if exists (
    select 1 from pg_indexes
    where schemaname='public' and indexname='unit_memberships_one_active_primary_per_unit'
  ) then
    raise exception 'Primary-member uniqueness index must be removed';
  end if;

  raise notice 'CVPMS unified registration/privacy contract checks passed';
end;
$contract$;
