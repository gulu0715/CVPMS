-- CVPMS Android API identity field semantics.
-- Auth UUID, Profile PK and Unit FK must never share ambiguous aliases.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(3);

select extensions.ok(
  position('profiles_id uuid' in lower(pg_get_function_result('public.admin_list_accounts()'::regprocedure))) > 0
  and position('auth_user_id uuid' in lower(pg_get_function_result('public.admin_list_accounts()'::regprocedure))) > 0
  and position('p.id' in lower(pg_get_functiondef('public.admin_list_accounts()'::regprocedure))) > 0
  and position(', id uuid' in lower(pg_get_function_result('public.admin_list_accounts()'::regprocedure))) = 0,
  'Admin account read model names the Profile PK and Auth UUID separately'
);

select extensions.ok(
  position('''auth_user_id''' in lower(pg_get_functiondef('public.resident_get_household_overview()'::regprocedure))) > 0
  and position('''profiles_id''' in lower(pg_get_functiondef('public.resident_get_household_overview()'::regprocedure))) > 0
  and position('''residential_units_id''' in lower(pg_get_functiondef('public.resident_get_household_overview()'::regprocedure))) > 0
  and position('''user_id''' in lower(pg_get_functiondef('public.resident_get_household_overview()'::regprocedure))) = 0
  and position('''unit_id''' in lower(pg_get_functiondef('public.resident_get_household_overview()'::regprocedure))) = 0,
  'Household read model emits target Unit/Profile keys and an explicit Auth UUID'
);

select extensions.ok(
  position('insert into public.audit_logs(profiles_id' in lower(pg_get_functiondef('public.admin_set_user_access(uuid,public.app_role,public.account_status)'::regprocedure))) > 0
  and position('actor_id' in lower(pg_get_functiondef('public.admin_set_user_access(uuid,public.app_role,public.account_status)'::regprocedure))) = 0
  and position('app_private.current_profile_id()' in lower(pg_get_functiondef('public.admin_set_user_access(uuid,public.app_role,public.account_status)'::regprocedure))) > 0,
  'Admin account updates audit the actor through Profiles.profiles_id, never the retired actor_id column'
);

select * from extensions.finish();
rollback;
