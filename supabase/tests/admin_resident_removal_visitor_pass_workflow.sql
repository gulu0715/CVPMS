-- Admin removal must invalidate the removed Resident's outstanding QR passes.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(4);

select set_config('cvpms.admin_qr.admin_auth_id',
  (select id::text from auth.users where lower(email)='admin@cvpms.test'), true);
select set_config('cvpms.admin_qr.guard_auth_id',
  (select id::text from auth.users where lower(email)='guard@cvpms.test'), true);
select set_config('cvpms.admin_qr.resident_auth_id',
  (select id::text from auth.users where lower(email)='chloe.ng@cvpms.test'), true);
select set_config('cvpms.admin_qr.resident_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id=p.id
   where lower(u.email)='chloe.ng@cvpms.test'), true);
select set_config('cvpms.admin_qr.unit_id',
  (select residential_units_id::text from public.residential_units
   where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U1'), true);

-- Chloe issues a valid pass while she remains an active member.
select set_config('request.jwt.claim.sub', current_setting('cvpms.admin_qr.resident_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select
  set_config('cvpms.admin_qr.preapproval_id', p.visitor_pre_approvals_id::text, true),
  set_config('cvpms.admin_qr.qr_token', p.qr_token, true)
from public.resident_create_visitor_preapproval(
  current_setting('cvpms.admin_qr.unit_id')::uuid,
  'Chloe Admin Removal Visitor',
  now() + interval '1 hour',
  now() + interval '3 hours',
  null,
  null,
  'Must be invalidated by Admin membership removal'
) p;

reset role;

-- Admin removes Chloe from the Unit; the Membership trigger handles QR invalidation.
select set_config('request.jwt.claim.sub', current_setting('cvpms.admin_qr.admin_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select public.admin_remove_resident_from_unit(
  current_setting('cvpms.admin_qr.resident_profiles_id')::uuid,
  current_setting('cvpms.admin_qr.unit_id')::uuid
);

reset role;

select extensions.ok(
  exists (
    select 1 from public.visitor_pre_approvals vpa
    join public.visitor_passes vp
      on vp.visitor_pre_approvals_id = vpa.visitor_pre_approvals_id
    where vpa.visitor_pre_approvals_id = current_setting('cvpms.admin_qr.preapproval_id')::uuid
      and vpa.status = 'cancelled'
      and vp.used_at is not null
  ),
  'Admin removal cancels the Resident PreApproval and consumes its QR Pass'
);

select extensions.ok(
  exists (
    select 1 from public.user_notifications n
    where n.id = current_setting('cvpms.admin_qr.resident_auth_id')::uuid
      and n.notification_type = 'visitor_passes_invalidated'
      and n.related_entity_id = current_setting('cvpms.admin_qr.unit_id')::uuid
  ),
  'Removed Resident receives a private notice that outstanding Visitor QR passes were cancelled'
);

select set_config('request.jwt.claim.sub', current_setting('cvpms.admin_qr.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select extensions.throws_ok(
  $$select public.guard_validate_visitor_qr(current_setting('cvpms.admin_qr.qr_token'))$$,
  'P0001', 'preapproval_not_approved',
  'Guard rejects a QR token issued before Admin removed its creator from the Unit'
);

select extensions.ok(
  not exists (
    select 1 from public.unit_memberships
    where profiles_id = current_setting('cvpms.admin_qr.resident_profiles_id')::uuid
      and residential_units_id = current_setting('cvpms.admin_qr.unit_id')::uuid
      and is_active
  ),
  'Admin removal deactivates the same UnitMembership whose trigger invalidates QR passes'
);

select * from extensions.finish();
rollback;
