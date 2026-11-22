begin;

select extensions.plan(4);

select extensions.ok(
  to_regprocedure('public.guard_register_parcel_for_resident(uuid,uuid,text,text,text)') is not null,
  'legacy five-argument Guard parcel RPC remains available'
);

select extensions.ok(
  to_regprocedure('public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)') is not null,
  'parcel-label six-argument Guard parcel RPC is available'
);

select extensions.ok(
  (select pronargdefaults = 0
   from pg_proc
   where oid = 'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)'::regprocedure),
  'the six-argument overload has no optional parameters and cannot shadow the legacy call'
);

select extensions.ok(
  has_function_privilege('authenticated', 'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)', 'EXECUTE'),
  'both Guard parcel RPC signatures are authenticated-only'
);

select * from extensions.finish();
rollback;
