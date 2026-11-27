-- Runtime RLS regression for normalized ParcelShare party relationships.
-- Exercises parent/child reads as the Owner and Delegate before and after revoke.
-- Uses only deterministic local demo identities; all generated rows are rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(10);

select set_config('cvpms.share_rls.guard_auth_id',
  (select id::text from auth.users where lower(email)='guard@cvpms.test'), true);
select set_config('cvpms.share_rls.owner_auth_id',
  (select id::text from auth.users where lower(email)='chloe.ng@cvpms.test'), true);
select set_config('cvpms.share_rls.delegate_auth_id',
  (select id::text from auth.users where lower(email)='brandon.lim@cvpms.test'), true);
select set_config('cvpms.share_rls.owner_profiles_id',
  (select p.profiles_id::text from public.profiles p join auth.users u on u.id=p.id
   where lower(u.email)='chloe.ng@cvpms.test'), true);
select set_config('cvpms.share_rls.delegate_profiles_id',
  (select p.profiles_id::text from public.profiles p join auth.users u on u.id=p.id
   where lower(u.email)='brandon.lim@cvpms.test'), true);
select set_config('cvpms.share_rls.unit_id',
  (select residential_units_id::text from public.residential_units
   where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U1'), true);

-- Guard creates a parcel for Chloe.
select set_config('request.jwt.claim.sub', current_setting('cvpms.share_rls.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.share_rls.parcel_id', received.parcels_id::text, true)
from public.guard_register_parcel_for_resident(
  current_setting('cvpms.share_rls.unit_id')::uuid,
  current_setting('cvpms.share_rls.owner_profiles_id')::uuid,
  'CI Courier',
  'CVPMS-SHARE-RLS-REGRESSION-001',
  'Parcel created for the ParcelShare RLS regression test',
  'ParcelShare RLS Regression'
) received;

reset role;

-- Chloe creates an explicit Owner -> Delegate share.
select set_config('request.jwt.claim.sub', current_setting('cvpms.share_rls.owner_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.share_rls.share_id', shared.share_id::text, true)
from public.resident_share_parcel(
  current_setting('cvpms.share_rls.parcel_id')::uuid,
  current_setting('cvpms.share_rls.delegate_profiles_id')::uuid
) shared;

select
  set_config('cvpms.share_rls.owner_parent_before_revoke',
    (select count(*)::text from public.parcel_shares
     where parcel_shares_id=current_setting('cvpms.share_rls.share_id')::uuid), true),
  set_config('cvpms.share_rls.owner_link_before_revoke',
    (select count(*)::text from public.parcel_share_owners
     where parcel_shares_id=current_setting('cvpms.share_rls.share_id')::uuid), true),
  set_config('cvpms.share_rls.delegate_link_before_revoke',
    (select count(*)::text from public.parcel_share_recipients
     where parcel_shares_id=current_setting('cvpms.share_rls.share_id')::uuid), true);

reset role;

-- Brandon can read the current share and its normalized party rows.
select set_config('request.jwt.claim.sub', current_setting('cvpms.share_rls.delegate_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select
  set_config('cvpms.share_rls.delegate_parent_before_revoke',
    (select count(*)::text from public.parcel_shares
     where parcel_shares_id=current_setting('cvpms.share_rls.share_id')::uuid), true),
  set_config('cvpms.share_rls.delegate_owner_link_before_revoke',
    (select count(*)::text from public.parcel_share_owners
     where parcel_shares_id=current_setting('cvpms.share_rls.share_id')::uuid), true),
  set_config('cvpms.share_rls.delegate_recipient_link_before_revoke',
    (select count(*)::text from public.parcel_share_recipients
     where parcel_shares_id=current_setting('cvpms.share_rls.share_id')::uuid), true);

reset role;

-- Owner revokes the grant. The Owner keeps history; the Delegate loses it.
select set_config('request.jwt.claim.sub', current_setting('cvpms.share_rls.owner_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;
select public.resident_revoke_parcel_share(
  current_setting('cvpms.share_rls.share_id')::uuid
);
reset role;

select set_config('request.jwt.claim.sub', current_setting('cvpms.share_rls.delegate_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select
  set_config('cvpms.share_rls.delegate_parent_after_revoke',
    (select count(*)::text from public.parcel_shares
     where parcel_shares_id=current_setting('cvpms.share_rls.share_id')::uuid), true),
  set_config('cvpms.share_rls.delegate_links_after_revoke',
    ((select count(*) from public.parcel_share_owners
      where parcel_shares_id=current_setting('cvpms.share_rls.share_id')::uuid)
     + (select count(*) from public.parcel_share_recipients
        where parcel_shares_id=current_setting('cvpms.share_rls.share_id')::uuid))::text, true);

reset role;

select set_config('request.jwt.claim.sub', current_setting('cvpms.share_rls.owner_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select
  set_config('cvpms.share_rls.owner_parent_after_revoke',
    (select count(*)::text from public.parcel_shares
     where parcel_shares_id=current_setting('cvpms.share_rls.share_id')::uuid), true),
  set_config('cvpms.share_rls.owner_links_after_revoke',
    ((select count(*) from public.parcel_share_owners
      where parcel_shares_id=current_setting('cvpms.share_rls.share_id')::uuid)
     + (select count(*) from public.parcel_share_recipients
        where parcel_shares_id=current_setting('cvpms.share_rls.share_id')::uuid))::text, true);

reset role;

select extensions.ok(
  current_setting('cvpms.share_rls.owner_parent_before_revoke')::integer = 1,
  'Owner can read the ParcelShare parent row'
);
select extensions.ok(
  current_setting('cvpms.share_rls.owner_link_before_revoke')::integer = 1
  and current_setting('cvpms.share_rls.delegate_link_before_revoke')::integer = 1,
  'Owner can read both normalized Owner and Delegate relationship rows'
);
select extensions.ok(
  current_setting('cvpms.share_rls.delegate_parent_before_revoke')::integer = 1,
  'Active Delegate can read the granted ParcelShare parent row'
);
select extensions.ok(
  current_setting('cvpms.share_rls.delegate_owner_link_before_revoke')::integer = 1
  and current_setting('cvpms.share_rls.delegate_recipient_link_before_revoke')::integer = 1,
  'Active Delegate can read both normalized party rows for the granted share'
);
select extensions.ok(
  current_setting('cvpms.share_rls.delegate_parent_after_revoke')::integer = 0,
  'Revoked Delegate can no longer read the ParcelShare parent row'
);
select extensions.ok(
  current_setting('cvpms.share_rls.delegate_links_after_revoke')::integer = 0,
  'Revoked Delegate can no longer read either normalized party row'
);
select extensions.ok(
  current_setting('cvpms.share_rls.owner_parent_after_revoke')::integer = 1,
  'Owner retains read access to revoked ParcelShare history'
);
select extensions.ok(
  current_setting('cvpms.share_rls.owner_links_after_revoke')::integer = 2,
  'Owner retains both normalized party rows for revoked-share history'
);
select extensions.ok(
  to_regprocedure('app_private.can_access_parcel_share(uuid,uuid)') is not null,
  'The private share-authorization helper exists'
);
select extensions.ok(
  (select p.prosecdef
     and coalesce(array_to_string(p.proconfig, ','), '') ilike '%search_path=%'
   from pg_proc p
   where p.oid='app_private.can_access_parcel_share(uuid,uuid)'::regprocedure)
  and has_function_privilege(
    'authenticated',
    'app_private.can_access_parcel_share(uuid,uuid)',
    'EXECUTE'
  )
  and not has_function_privilege(
    'anon',
    'app_private.can_access_parcel_share(uuid,uuid)',
    'EXECUTE'
  ),
  'Share helper is SECURITY DEFINER with a fixed search_path and is not executable by anon'
);

select * from extensions.finish();
rollback;
