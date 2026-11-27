-- Suspending an active Resident must revoke outstanding Visitor QR passes
-- even while the Unit membership itself remains active.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(5);

select set_config('cvpms.suspend_qr.admin_auth_id',
  (select id::text from auth.users where lower(email)='admin@cvpms.test'), true);
select set_config('cvpms.suspend_qr.guard_auth_id',
  (select id::text from auth.users where lower(email)='guard@cvpms.test'), true);
select set_config('cvpms.suspend_qr.resident_auth_id',
  (select id::text from auth.users where lower(email)='chloe.ng@cvpms.test'), true);
select set_config('cvpms.suspend_qr.resident_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id=p.id
   where lower(u.email)='chloe.ng@cvpms.test'), true);
select set_config('cvpms.suspend_qr.unit_id',
  (select residential_units_id::text from public.residential_units
   where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U1'), true);

select set_config('request.jwt.claim.sub', current_setting('cvpms.suspend_qr.resident_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select
  set_config('cvpms.suspend_qr.preapproval_id', p.visitor_pre_approvals_id::text, true),
  set_config('cvpms.suspend_qr.qr_token', p.qr_token, true)
from public.resident_create_visitor_preapproval(
  current_setting('cvpms.suspend_qr.unit_id')::uuid,
  'Chloe Suspension QR Test',
  now() + interval '1 hour',
  now() + interval '3 hours',
  null,
  null,
  'Must be invalidated when account is suspended'
) p;

reset role;

select set_config('request.jwt.claim.sub', current_setting('cvpms.suspend_qr.admin_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select public.admin_set_user_access(
  current_setting('cvpms.suspend_qr.resident_auth_id')::uuid,
  'resident'::public.app_role,
  'suspended'::public.account_status
);

reset role;

select extensions.ok(
  exists (
    select 1
    from pg_trigger
    where tgname = 'trg_invalidate_visitor_passes_on_resident_access_loss'
      and tgrelid = 'public.profiles'::regclass
      and not tgisinternal
  ),
  'Resident account access-loss trigger is installed on Profiles'
);

select extensions.ok(
  exists (
    select 1 from public.profiles
    where profiles_id = current_setting('cvpms.suspend_qr.resident_profiles_id')::uuid
      and account_status = 'suspended'::public.account_status
  )
  and exists (
    select 1 from public.unit_memberships
    where profiles_id = current_setting('cvpms.suspend_qr.resident_profiles_id')::uuid
      and residential_units_id = current_setting('cvpms.suspend_qr.unit_id')::uuid
      and is_active
  ),
  'Account suspension is effective while the existing Unit membership remains intact'
);

select extensions.ok(
  exists (
    select 1 from public.visitor_pre_approvals vpa
    join public.visitor_passes vp
      on vp.visitor_pre_approvals_id = vpa.visitor_pre_approvals_id
    where vpa.visitor_pre_approvals_id = current_setting('cvpms.suspend_qr.preapproval_id')::uuid
      and vpa.status = 'cancelled'
      and vp.used_at is not null
  ),
  'Suspending the Resident cancels their outstanding PreApproval and consumes its QR Pass'
);

select extensions.ok(
  exists (
    select 1 from public.user_notifications n
    where n.id = current_setting('cvpms.suspend_qr.resident_auth_id')::uuid
      and n.notification_type = 'visitor_passes_invalidated'
      and n.related_entity_id = current_setting('cvpms.suspend_qr.resident_profiles_id')::uuid
  ),
  'Suspended Resident receives a private notice that their outstanding QR passes were cancelled'
);

select set_config('request.jwt.claim.sub', current_setting('cvpms.suspend_qr.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select extensions.throws_ok(
  $$select public.guard_validate_visitor_qr(current_setting('cvpms.suspend_qr.qr_token'))$$,
  'P0001', 'preapproval_not_approved',
  'Guard rejects the old QR token after its creator loses Resident access'
);

select * from extensions.finish();
rollback;
