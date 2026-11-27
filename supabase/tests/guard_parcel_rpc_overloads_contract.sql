begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(6);

select extensions.ok(
  to_regprocedure('public.guard_register_parcel_for_resident(uuid,uuid,text,text)') is null,
  'legacy four-argument parcel RPC is retired'
);
select extensions.ok(
  to_regprocedure('public.guard_register_parcel_for_resident(uuid,uuid,text,text,text)') is null,
  'legacy five-argument parcel RPC is retired'
);
select extensions.ok(
  to_regprocedure('public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)') is not null,
  'one canonical six-argument target parcel RPC exists'
);
select extensions.ok(
  (select proargnames[1:6] = array[
    'p_residential_units_id','p_recipient_profiles_id','p_courier_name',
    'p_tracking_reference','p_description','p_parcel_label'
  ]::text[]
  from pg_proc
  where oid = 'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)'::regprocedure),
  'Guard parcel RPC exposes target Unit and Profile identifiers'
);
select extensions.ok(
  (select pronargdefaults = 0 and prosecdef
   from pg_proc
   where oid = 'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)'::regprocedure),
  'canonical parcel RPC has a fixed signature and SECURITY DEFINER boundary'
);
select extensions.ok(
  has_function_privilege('authenticated','public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)','EXECUTE')
  and not has_function_privilege('anon','public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)','EXECUTE'),
  'canonical parcel RPC is authenticated-only'
);

select * from extensions.finish();
rollback;
