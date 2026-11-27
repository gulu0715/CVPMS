-- Admin account-access audit writes use the Profile PK, not Auth UUID.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(2);

select extensions.ok(
  position('profiles_id' in lower(pg_get_functiondef('public.admin_set_user_access(uuid, public.app_role, public.account_status)'::regprocedure))) > 0
  and position('actor_id' in lower(pg_get_functiondef('public.admin_set_user_access(uuid, public.app_role, public.account_status)'::regprocedure))) = 0,
  'Admin access updates write the normalized audit profile FK'
);

select extensions.ok(
  position('current_profile_id' in lower(pg_get_functiondef('public.admin_set_user_access(uuid, public.app_role, public.account_status)'::regprocedure))) > 0
  and position('where id = p_user_id' in lower(pg_get_functiondef('public.admin_set_user_access(uuid, public.app_role, public.account_status)'::regprocedure))) > 0,
  'Admin access updates resolve the actor Profile while targeting the Auth user UUID'
);

select * from extensions.finish();
rollback;
