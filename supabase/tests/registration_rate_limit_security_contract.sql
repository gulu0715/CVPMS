-- Security contract for the Unit Access Key rate limiter.
-- Run only against the isolated local Supabase database.

begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(7);

select extensions.ok(
  exists (
    select 1
    from pg_proc p
    where p.oid = 'public.consume_unit_access_key_attempt(text,integer,integer)'::regprocedure
      and p.prosecdef
      and coalesce(array_to_string(p.proconfig, ','), '') ilike '%search_path=%'
  ),
  'rate-limit RPC remains SECURITY DEFINER with a fixed search_path'
);

select extensions.ok(
  has_function_privilege('service_role', 'public.consume_unit_access_key_attempt(text,integer,integer)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.consume_unit_access_key_attempt(text,integer,integer)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.consume_unit_access_key_attempt(text,integer,integer)', 'EXECUTE'),
  'only service_role has EXECUTE permission on the rate-limit RPC'
);

select extensions.ok(
  position('request.jwt.claim.role' in pg_get_functiondef('public.consume_unit_access_key_attempt(text,integer,integer)'::regprocedure)) > 0
  and position('request.jwt.claims' in pg_get_functiondef('public.consume_unit_access_key_attempt(text,integer,integer)'::regprocedure)) > 0,
  'role guard supports both legacy and modern PostgREST JWT claim settings'
);

select extensions.ok(
  position('request.jwt.claims' in pg_get_functiondef('public.resident_assign_unit_after_registration(uuid,uuid)'::regprocedure)) > 0
  and position('request.jwt.claim.role' in pg_get_functiondef('public.resident_assign_unit_after_registration(uuid,uuid)'::regprocedure)) > 0
  and position('pg_has_role' in pg_get_functiondef('public.resident_assign_unit_after_registration(uuid,uuid)'::regprocedure)) = 0,
  'registration membership RPC accepts legacy and modern JWT claims without relying on authenticator membership'
);

select extensions.ok(
  position('request.jwt.claims' in pg_get_functiondef('public.resident_change_unit_after_key(uuid,uuid)'::regprocedure)) > 0
  and position('request.jwt.claim.role' in pg_get_functiondef('public.resident_change_unit_after_key(uuid,uuid)'::regprocedure)) > 0
  and position('pg_has_role' in pg_get_functiondef('public.resident_change_unit_after_key(uuid,uuid)'::regprocedure)) = 0,
  'Unit-change RPC accepts legacy and modern JWT claims without relying on authenticator membership'
);

select pg_catalog.set_config('request.jwt.claim.role', '', true);
select pg_catalog.set_config('request.jwt.claims', '{"role":"service_role"}', true);
select extensions.ok(
  public.consume_unit_access_key_attempt(
    replace(pg_catalog.gen_random_uuid()::text, '-', '') ||
    replace(pg_catalog.gen_random_uuid()::text, '-', ''),
    60,
    900
  ),
  'a service-role JWT represented through request.jwt.claims can consume an attempt'
);

select pg_catalog.set_config('request.jwt.claim.role', '', true);
select pg_catalog.set_config('request.jwt.claims', '{"role":"authenticated"}', true);
select extensions.throws_ok(
  $$
    select public.consume_unit_access_key_attempt(
      replace(pg_catalog.gen_random_uuid()::text, '-', '') ||
      replace(pg_catalog.gen_random_uuid()::text, '-', ''),
      60,
      900
    )
  $$,
  'P0001',
  'service_role_required',
  'an authenticated JWT remains blocked from the rate-limit RPC'
);

select * from extensions.finish();
rollback;
