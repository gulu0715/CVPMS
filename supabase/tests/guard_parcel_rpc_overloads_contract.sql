begin;

select extensions.plan(6);

select extensions.ok(
  to_regprocedure('public.guard_register_parcel_for_resident(uuid,uuid,text,text)') is not null,
  'four-argument Guard parcel RPC remains available for installed APKs'
);

select extensions.ok(
  to_regprocedure('public.guard_register_parcel_for_resident(uuid,uuid,text,text,text)') is not null,
  'legacy five-argument Guard parcel RPC remains available'
);

select extensions.ok(
  to_regprocedure('public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)') is not null,
  'current six-argument parcel-label Guard RPC is available'
);

select extensions.ok(
  (select proargnames[1:4] = array['p_unit_id','p_recipient_user_id','p_courier_name','p_parcel_label']::text[]
   from pg_proc
   where oid = 'public.guard_register_parcel_for_resident(uuid,uuid,text,text)'::regprocedure),
  'four-argument RPC exposes the exact named parameters used by installed Guard APKs'
);

select extensions.ok(
  (select pronargdefaults = 0 and not prosecdef
   from pg_proc
   where oid = 'public.guard_register_parcel_for_resident(uuid,uuid,text,text)'::regprocedure)
  and
  (select pronargdefaults = 0
   from pg_proc
   where oid = 'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)'::regprocedure),
  'compatibility wrapper is invoker-security and overloads have no optional parameters'
);

select extensions.ok(
  has_function_privilege('authenticated', 'public.guard_register_parcel_for_resident(uuid,uuid,text,text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.guard_register_parcel_for_resident(uuid,uuid,text,text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)', 'EXECUTE'),
  'all parcel RPC overloads are authenticated-only'
);

select * from extensions.finish();
rollback;
