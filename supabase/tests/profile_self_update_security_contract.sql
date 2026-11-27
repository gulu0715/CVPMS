-- Profile self-service access contract.
-- Authenticated users may update only their own full_name/phone while active.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(9);

select extensions.ok(
  position('auth.uid' in lower((select qual from pg_policies
    where schemaname='public' and tablename='profiles' and policyname='profiles_update_self'))) > 0
  and position('account_status' in lower((select qual from pg_policies
    where schemaname='public' and tablename='profiles' and policyname='profiles_update_self'))) > 0
  and position('auth.uid' in lower((select with_check from pg_policies
    where schemaname='public' and tablename='profiles' and policyname='profiles_update_self'))) > 0
  and position('account_status' in lower((select with_check from pg_policies
    where schemaname='public' and tablename='profiles' and policyname='profiles_update_self'))) > 0,
  'Profile self-update USING and WITH CHECK require the caller Auth UUID and an active account'
);

select extensions.ok(
  has_column_privilege('authenticated', 'public.profiles', 'full_name', 'UPDATE')
  and has_column_privilege('authenticated', 'public.profiles', 'phone', 'UPDATE')
  and not has_column_privilege('authenticated', 'public.profiles', 'app_role', 'UPDATE')
  and not has_column_privilege('authenticated', 'public.profiles', 'account_status', 'UPDATE'),
  'Authenticated users can update name/phone but cannot modify their own role or account status'
);

select extensions.ok(
  position('auth.uid' in lower((select qual from pg_policies
    where schemaname='public' and tablename='profiles' and policyname='profiles_read_self_or_admin'))) > 0
  and position('app_private.is_admin' in lower((select qual from pg_policies
    where schemaname='public' and tablename='profiles' and policyname='profiles_read_self_or_admin'))) > 0,
  'Profile read policy exposes a Profile only to its owner or an Admin'
);

select extensions.ok(
  position('app_private.is_guard' in lower(pg_get_functiondef('public.guard_list_unit_residents(uuid)'::regprocedure))) > 0
  and position('app_private.is_admin' in lower(pg_get_functiondef('public.guard_list_unit_residents(uuid)'::regprocedure))) > 0
  and position('account_status' in lower(pg_get_functiondef('public.guard_list_unit_residents(uuid)'::regprocedure))) > 0
  and position('app_role' in lower(pg_get_functiondef('public.guard_list_unit_residents(uuid)'::regprocedure))) > 0
  and position('email' in lower(pg_get_function_result('public.guard_list_unit_residents(uuid)'::regprocedure))) = 0
  and position('phone' in lower(pg_get_function_result('public.guard_list_unit_residents(uuid)'::regprocedure))) = 0
  and not has_function_privilege('anon', 'public.guard_list_unit_residents(uuid)', 'EXECUTE'),
  'Guard resident lookup is staff-only, filters active Residents, and returns names without email/phone'
);

select set_config('cvpms.profile_access.admin_auth_id',
  (select id::text from auth.users where lower(email)='admin@cvpms.test'), true);
select set_config('cvpms.profile_access.guard_auth_id',
  (select id::text from auth.users where lower(email)='guard@cvpms.test'), true);
select set_config('cvpms.profile_access.active_auth_id',
  (select id::text from auth.users where lower(email)='alicia.tan@cvpms.test'), true);
select set_config('cvpms.profile_access.other_auth_id',
  (select id::text from auth.users where lower(email)='brandon.lim@cvpms.test'), true);
select set_config('cvpms.profile_access.suspended_auth_id',
  (select id::text from auth.users where lower(email)='chloe.ng@cvpms.test'), true);
select set_config('cvpms.profile_access.unit_id',
  (select residential_units_id::text from public.residential_units
   where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U1'), true);

-- Direct Profile reads are self-only for a Resident. Household names are
-- supplied separately by the authorized household read model.
select set_config('request.jwt.claim.sub', current_setting('cvpms.profile_access.active_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select
  set_config('cvpms.profile_access.resident_self_read_count',
    (select count(*)::text from public.profiles where id=auth.uid()), true),
  set_config('cvpms.profile_access.resident_other_read_count',
    (select count(*)::text from public.profiles
     where id=current_setting('cvpms.profile_access.other_auth_id')::uuid), true);

reset role;

select extensions.ok(
  current_setting('cvpms.profile_access.resident_self_read_count')='1'
  and current_setting('cvpms.profile_access.resident_other_read_count')='0',
  'Resident can read their own Profile but cannot directly read another same-Unit Resident Profile'
);

-- Guard may resolve active Resident display names through the scoped gate RPC,
-- but cannot read arbitrary Profile rows directly.
select set_config('request.jwt.claim.sub', current_setting('cvpms.profile_access.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select
  set_config('cvpms.profile_access.guard_profile_read_count',
    (select count(*)::text from public.profiles
     where id=current_setting('cvpms.profile_access.active_auth_id')::uuid), true),
  set_config('cvpms.profile_access.guard_resident_rpc_count',
    (select count(*)::text from public.guard_list_unit_residents(
      current_setting('cvpms.profile_access.unit_id')::uuid)), true);

reset role;

select extensions.ok(
  current_setting('cvpms.profile_access.guard_profile_read_count')='0'
  and current_setting('cvpms.profile_access.guard_resident_rpc_count')::integer > 0,
  'Guard cannot directly read Profiles but can list active Unit Residents through the gate RPC'
);

-- Admin retains the account-management read path.
select set_config('request.jwt.claim.sub', current_setting('cvpms.profile_access.admin_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.profile_access.admin_profile_read_count',
  (select count(*)::text from public.profiles
   where id in (
     current_setting('cvpms.profile_access.active_auth_id')::uuid,
     current_setting('cvpms.profile_access.other_auth_id')::uuid
   )), true);

reset role;

select extensions.is(
  current_setting('cvpms.profile_access.admin_profile_read_count'),
  '2',
  'Admin can read Profiles required by account management'
);

-- An active Resident can still edit their own allowed profile fields.
select set_config('request.jwt.claim.sub', current_setting('cvpms.profile_access.active_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.profile_access.active_update_count', (
  with changed as (
    update public.profiles set phone = phone where id = auth.uid()
    returning id
  )
  select count(*)::text from changed
), true);

reset role;

select extensions.is(
  current_setting('cvpms.profile_access.active_update_count'),
  '1',
  'Active Resident can update their own profile'
);

-- Suspend a second Resident through the supported Admin RPC, then reuse the
-- old authenticated identity to prove the profile RLS policy blocks the edit.
select set_config('request.jwt.claim.sub', current_setting('cvpms.profile_access.admin_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select public.admin_set_user_access(
  current_setting('cvpms.profile_access.suspended_auth_id')::uuid,
  'resident'::public.app_role,
  'suspended'::public.account_status
);

reset role;

select set_config('request.jwt.claim.sub', current_setting('cvpms.profile_access.suspended_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.profile_access.suspended_update_count', (
  with changed as (
    update public.profiles set phone = phone where id = auth.uid()
    returning id
  )
  select count(*)::text from changed
), true);

reset role;

select extensions.is(
  current_setting('cvpms.profile_access.suspended_update_count'),
  '0',
  'Suspended Resident cannot update their profile using a still-valid authenticated identity'
);

select * from extensions.finish();
rollback;
