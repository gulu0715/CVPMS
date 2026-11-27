-- Regression contract for the normalized Visitor QR reissue RPC.
-- Ensures RETURNS TABLE output names cannot shadow unqualified table columns.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(6);

select extensions.ok(
  to_regprocedure('public.resident_regenerate_visitor_pass(uuid)') is not null,
  'Resident QR reissue RPC exists'
);

select extensions.ok(
  position(
    'vpa.visitor_pre_approvals_id = p_visitor_pre_approvals_id'
    in pg_get_functiondef('public.resident_regenerate_visitor_pass(uuid)'::regprocedure)
  ) > 0,
  'VisitorPreApprovals key comparison is qualified by its table alias'
);

select extensions.ok(
  position(
    'vpa.profiles_id = v_profile_id'
    in pg_get_functiondef('public.resident_regenerate_visitor_pass(uuid)'::regprocedure)
  ) > 0,
  'Resident ownership comparison is qualified by its table alias'
);

select extensions.ok(
  position(
    'where visitor_pre_approvals_id = p_visitor_pre_approvals_id'
    in pg_get_functiondef('public.resident_regenerate_visitor_pass(uuid)'::regprocedure)
  ) = 0
  and position(
    'and profiles_id = v_profile_id'
    in pg_get_functiondef('public.resident_regenerate_visitor_pass(uuid)'::regprocedure)
  ) = 0,
  'No ambiguous unqualified VisitorPreApprovals columns remain'
);

select extensions.ok(
  (
    select p.prosecdef
       and coalesce(array_to_string(p.proconfig, ','), '') ilike '%search_path=%'
    from pg_proc as p
    where p.oid = 'public.resident_regenerate_visitor_pass(uuid)'::regprocedure
  ),
  'Visitor QR reissue remains SECURITY DEFINER with a fixed search_path'
);

select extensions.ok(
  has_function_privilege(
    'authenticated',
    'public.resident_regenerate_visitor_pass(uuid)',
    'EXECUTE'
  )
  and not has_function_privilege(
    'anon',
    'public.resident_regenerate_visitor_pass(uuid)',
    'EXECUTE'
  ),
  'Only authenticated users retain direct EXECUTE permission'
);

select * from extensions.finish();
rollback;
