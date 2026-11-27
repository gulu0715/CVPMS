-- Runtime RLS workflow for Resident Visitor PreApproval and Pass visibility.
-- Same-Unit members share PreApproval metadata, but only the Owner/Admin/Guard
-- can read a Pass row. A suspended Owner loses both read paths immediately.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(6);

select set_config('cvpms.visitor_rls.admin_auth_id',
  (select id::text from auth.users where lower(email)='admin@cvpms.test'), true);
select set_config('cvpms.visitor_rls.guard_auth_id',
  (select id::text from auth.users where lower(email)='guard@cvpms.test'), true);
select set_config('cvpms.visitor_rls.owner_auth_id',
  (select id::text from auth.users where lower(email)='alicia.tan@cvpms.test'), true);
select set_config('cvpms.visitor_rls.same_unit_auth_id',
  (select id::text from auth.users where lower(email)='brandon.lim@cvpms.test'), true);
select set_config('cvpms.visitor_rls.admin_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id=p.id
   where lower(u.email)='admin@cvpms.test'), true);
select set_config('cvpms.visitor_rls.unit_id',
  (select residential_units_id::text from public.residential_units
   where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U1'), true);

-- Alicia creates the PreApproval. Only the token hash is persisted in VisitorPass.
select set_config('request.jwt.claim.sub', current_setting('cvpms.visitor_rls.owner_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.visitor_rls.preapproval_id', p.visitor_pre_approvals_id::text, true)
from public.resident_create_visitor_preapproval(
  current_setting('cvpms.visitor_rls.unit_id')::uuid,
  'Visitor RLS Owner Test',
  now() + interval '1 hour',
  now() + interval '3 hours',
  '012-555-0188',
  'VAA 1888',
  'Same-Unit visibility test'
) p;

select
  set_config('cvpms.visitor_rls.owner_preapproval_count',
    (select count(*)::text from public.visitor_pre_approvals
     where visitor_pre_approvals_id=current_setting('cvpms.visitor_rls.preapproval_id')::uuid), true),
  set_config('cvpms.visitor_rls.owner_pass_count',
    (select count(*)::text from public.visitor_passes
     where visitor_pre_approvals_id=current_setting('cvpms.visitor_rls.preapproval_id')::uuid), true);

reset role;

select extensions.ok(
  current_setting('cvpms.visitor_rls.owner_preapproval_count')='1'
  and current_setting('cvpms.visitor_rls.owner_pass_count')='1',
  'Active Owner can read their own VisitorPreApproval and VisitorPass rows'
);

-- Brandon is an independent active Resident of the same Unit.
select set_config('request.jwt.claim.sub', current_setting('cvpms.visitor_rls.same_unit_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select
  set_config('cvpms.visitor_rls.same_unit_preapproval_count',
    (select count(*)::text from public.visitor_pre_approvals
     where visitor_pre_approvals_id=current_setting('cvpms.visitor_rls.preapproval_id')::uuid), true),
  set_config('cvpms.visitor_rls.same_unit_pass_count',
    (select count(*)::text from public.visitor_passes
     where visitor_pre_approvals_id=current_setting('cvpms.visitor_rls.preapproval_id')::uuid), true);

reset role;

select extensions.ok(
  current_setting('cvpms.visitor_rls.same_unit_preapproval_count')='1'
  and current_setting('cvpms.visitor_rls.same_unit_pass_count')='0',
  'Another active same-Unit Resident can see PreApproval metadata but cannot read the Owner Pass row'
);

-- Staff can inspect the operational records; the stored value is a hash, not
-- the original QR token returned once by the Resident RPC.
select set_config('request.jwt.claim.sub', current_setting('cvpms.visitor_rls.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select
  set_config('cvpms.visitor_rls.guard_preapproval_count',
    (select count(*)::text from public.visitor_pre_approvals
     where visitor_pre_approvals_id=current_setting('cvpms.visitor_rls.preapproval_id')::uuid), true),
  set_config('cvpms.visitor_rls.guard_pass_count',
    (select count(*)::text from public.visitor_passes
     where visitor_pre_approvals_id=current_setting('cvpms.visitor_rls.preapproval_id')::uuid), true);

reset role;

select extensions.ok(
  current_setting('cvpms.visitor_rls.guard_preapproval_count')='1'
  and current_setting('cvpms.visitor_rls.guard_pass_count')='1',
  'Guard can read the PreApproval and Pass rows needed for gate operations'
);

select set_config('request.jwt.claim.sub', current_setting('cvpms.visitor_rls.admin_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select
  set_config('cvpms.visitor_rls.admin_preapproval_count',
    (select count(*)::text from public.visitor_pre_approvals
     where visitor_pre_approvals_id=current_setting('cvpms.visitor_rls.preapproval_id')::uuid), true),
  set_config('cvpms.visitor_rls.admin_pass_count',
    (select count(*)::text from public.visitor_passes
     where visitor_pre_approvals_id=current_setting('cvpms.visitor_rls.preapproval_id')::uuid), true);

reset role;

select extensions.ok(
  current_setting('cvpms.visitor_rls.admin_preapproval_count')='1'
  and current_setting('cvpms.visitor_rls.admin_pass_count')='1',
  'Admin retains audit visibility of PreApproval and Pass rows'
);

-- Suspend the Owner without ending their Unit membership. The account-access
-- trigger cancels pending passes, and RLS must deny the former Owner regardless.
select set_config('request.jwt.claim.sub', current_setting('cvpms.visitor_rls.admin_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select public.admin_set_user_access(
  current_setting('cvpms.visitor_rls.owner_auth_id')::uuid,
  'resident'::public.app_role,
  'suspended'::public.account_status
);

reset role;

select set_config('request.jwt.claim.sub', current_setting('cvpms.visitor_rls.owner_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select
  set_config('cvpms.visitor_rls.suspended_preapproval_count',
    (select count(*)::text from public.visitor_pre_approvals
     where visitor_pre_approvals_id=current_setting('cvpms.visitor_rls.preapproval_id')::uuid), true),
  set_config('cvpms.visitor_rls.suspended_pass_count',
    (select count(*)::text from public.visitor_passes
     where visitor_pre_approvals_id=current_setting('cvpms.visitor_rls.preapproval_id')::uuid), true);
select set_config('cvpms.visitor_rls.suspended_membership_count',
  (select count(*)::text from public.unit_memberships
   where residential_units_id=current_setting('cvpms.visitor_rls.unit_id')::uuid), true);

reset role;

select extensions.ok(
  current_setting('cvpms.visitor_rls.suspended_preapproval_count')='0'
  and current_setting('cvpms.visitor_rls.suspended_pass_count')='0',
  'Suspended Owner can no longer read either their PreApproval or VisitorPass row'
);

select extensions.ok(
  current_setting('cvpms.visitor_rls.suspended_membership_count')='0',
  'Suspended Resident cannot read UnitMembership rows, including their former own membership'
);

select * from extensions.finish();
rollback;
