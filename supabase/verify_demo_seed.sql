-- Local demo fixture assertions. Run only after supabase/test_seed.sql.
do $$
declare
  v_units integer;
  v_active_keys integer;
  v_share_count integer;
  v_demo_owner_parcel uuid;
  v_unassigned_parcel uuid;
  v_collection_parcel uuid;
begin
  -- Both Android RPC payload generations must resolve to an exact, secured signature.
  if to_regprocedure('public.resident_create_visitor_preapproval(uuid,text,text,timestamptz,timestamptz,text)') is null then
    raise exception 'Six-argument visitor pre-approval compatibility RPC is missing';
  end if;
  if to_regprocedure('public.resident_create_visitor_preapproval(uuid,text,text,text,timestamptz,timestamptz,text)') is null then
    raise exception 'Seven-argument visitor pre-approval RPC is missing';
  end if;
  if (select prosecdef from pg_proc
      where oid = to_regprocedure('public.resident_create_visitor_preapproval(uuid,text,text,timestamptz,timestamptz,text)')) then
    raise exception 'Six-argument compatibility RPC must remain SECURITY INVOKER';
  end if;
  if has_function_privilege('anon',
      'public.resident_create_visitor_preapproval(uuid,text,text,timestamptz,timestamptz,text)', 'EXECUTE') then
    raise exception 'Anonymous role must not execute visitor pre-approval compatibility RPC';
  end if;
  if not has_function_privilege('authenticated',
      'public.resident_create_visitor_preapproval(uuid,text,text,timestamptz,timestamptz,text)', 'EXECUTE') then
    raise exception 'Authenticated role must execute visitor pre-approval compatibility RPC';
  end if;

  select count(*) into v_units from public.residential_units
  where block_name like 'MAPLE RESIDENCES - BLOCK %';
  if v_units <> 24 then raise exception 'Expected exactly 24 demo Units (no duplicates); found %', v_units; end if;

  select count(*) into v_active_keys
  from app_private.registration_access_keys k
  join public.residential_units u on u.id=k.unit_id
  where u.block_name like 'MAPLE RESIDENCES - BLOCK %' and k.is_active and k.key_value is not null;
  if v_active_keys <> 24 then raise exception 'Expected exactly 24 revealable active demo Unit Keys; found %', v_active_keys; end if;

  if (select count(*) from public.profiles p join auth.users u on u.id=p.id
      where u.email like '%@cvpms.test' and p.app_role='resident' and p.account_status='active') <> 7 then
    raise exception 'Expected seven active demo Resident accounts';
  end if;
  if not exists(select 1 from public.profiles p join auth.users u on u.id=p.id where u.email='admin@cvpms.test' and p.app_role='admin' and p.account_status='active') then
    raise exception 'Active demo Admin is missing';
  end if;
  if not exists(select 1 from public.profiles p join auth.users u on u.id=p.id where u.email='guard@cvpms.test' and p.app_role='guard' and p.account_status='active') then
    raise exception 'Active demo Guard is missing';
  end if;
  if (select count(distinct u.id)
      from auth.users u
      join public.profiles p on p.id=u.id
      join public.unit_memberships m on m.user_id=u.id and m.is_active
      where u.email in (
        'alicia.tan@cvpms.test','brandon.lim@cvpms.test','chloe.ng@cvpms.test',
        'darren.wong@cvpms.test','evelyn.goh@cvpms.test','farid.aziz@cvpms.test',
        'grace.chan@cvpms.test'
      )
        and p.app_role='resident' and p.account_status='active') <> 7 then
    raise exception 'Expected exactly one active Unit membership for each demo Resident';
  end if;

  select id into v_demo_owner_parcel from public.parcels
  where description='[CVPMS_DEMO_SEED_V2] Alicia owner parcel with Brandon delegate';
  if v_demo_owner_parcel is null then raise exception 'Alicia parcel fixture is missing'; end if;

  select count(*) into v_share_count from public.parcel_shares
  where parcel_id=v_demo_owner_parcel and owner_user_id_snapshot=(select id from auth.users where email='alicia.tan@cvpms.test')
    and shared_with_user_id=(select id from auth.users where email='brandon.lim@cvpms.test')
    and revoked_at is null;
  if v_share_count <> 1 then raise exception 'Alicia-to-Brandon active share fixture is missing'; end if;

  if (select count(*) from public.parcel_collection_credentials
      where parcel_id=v_demo_owner_parcel
        and authorized_user_id in (
          (select id from auth.users where email='alicia.tan@cvpms.test'),
          (select id from auth.users where email='brandon.lim@cvpms.test')
        )
        and used_at is null and revoked_at is null) <> 2 then
    raise exception 'Owner and Delegate collection credentials are not both seeded';
  end if;

  select id into v_unassigned_parcel from public.parcels
  where description='[CVPMS_DEMO_SEED_V2] Staff-only unassigned parcel';
  if exists(select 1 from public.parcel_notifications where parcel_id=v_unassigned_parcel)
     or exists(select 1 from public.parcel_collection_credentials where parcel_id=v_unassigned_parcel) then
    raise exception 'Unassigned parcel must not have Resident notifications or OTP credentials';
  end if;

  select id into v_collection_parcel from public.parcels
  where description='[CVPMS_DEMO_SEED_V2] Completed collection by Chloe Ng';
  if not exists(
    select 1 from public.parcel_collections
    where parcel_id=v_collection_parcel
      and collected_by=(select id from auth.users where email='chloe.ng@cvpms.test')
      and verified_by=(select id from auth.users where email='guard@cvpms.test')
  ) then
    raise exception 'Completed collection must link Chloe as collector and Daniel as Guard verifier';
  end if;
end
$$;
