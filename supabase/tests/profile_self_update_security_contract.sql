-- Profile self-service access contract.
-- Authenticated users may update only their own full_name/phone while active.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(4);

select extensions.ok(
  position('id = (select auth.uid())' in lower((select qual from pg_policies
    where schemaname='public' and tablename='profiles' and policyname='profiles_update_self'))) > 0
  and position('account_status' in lower((select qual from pg_policies
    where schemaname='public' and tablename='profiles' and policyname='profiles_update_self'))) > 0
  and position('id = (select auth.uid())' in lower((select with_check from pg_policies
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

select set_config('cvpms.profile_access.admin_auth_id',
  (select id::text from auth.users where lower(email)='admin@cvpms.test'), true);
select set_config('cvpms.profile_access.active_auth_id',
  (select id::text from auth.users where lower(email)='alicia.tan@cvpms.test'), true);
select set_config('cvpms.profile_access.suspended_auth_id',
  (select id::text from auth.users where lower(email)='chloe.ng@cvpms.test'), true);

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
