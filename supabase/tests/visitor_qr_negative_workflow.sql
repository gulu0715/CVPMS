-- Negative workflow coverage for one-time Resident Visitor QR passes.
-- Requires the deterministic local demo fixtures from supabase/seed_demo_data.sh.
-- All generated rows are rolled back; no hosted Supabase project is touched.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(7);

select set_config('cvpms.qr.resident_auth_id',
  (select id::text from auth.users where lower(email) = 'alicia.tan@cvpms.test'), true);
select set_config('cvpms.qr.guard_auth_id',
  (select id::text from auth.users where lower(email) = 'guard@cvpms.test'), true);
select set_config('cvpms.qr.unit_id',
  (select residential_units_id::text
   from public.residential_units
   where block_name = 'MAPLE RESIDENCES - BLOCK A' and unit_number = 'F1-U1'), true);

-- Create isolated passes as the Resident. The test deliberately changes only
-- expiry/cancellation state after creation to exercise the actual Guard RPC.
select set_config('request.jwt.claim.sub', current_setting('cvpms.qr.resident_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select
  set_config('cvpms.qr.expired_pass_id', p.visitor_pre_approvals_id::text, true),
  set_config('cvpms.qr.expired_pass_token', p.qr_token, true)
from public.resident_create_visitor_preapproval(
  current_setting('cvpms.qr.unit_id')::uuid,
  'QR Expired Pass Test', now() + interval '1 hour', now() + interval '3 hours'
) p;

select
  set_config('cvpms.qr.expired_preapproval_id', p.visitor_pre_approvals_id::text, true),
  set_config('cvpms.qr.expired_preapproval_token', p.qr_token, true)
from public.resident_create_visitor_preapproval(
  current_setting('cvpms.qr.unit_id')::uuid,
  'QR Expired Approval Test', now() + interval '1 hour', now() + interval '3 hours'
) p;

select
  set_config('cvpms.qr.cancelled_id', p.visitor_pre_approvals_id::text, true),
  set_config('cvpms.qr.cancelled_token', p.qr_token, true)
from public.resident_create_visitor_preapproval(
  current_setting('cvpms.qr.unit_id')::uuid,
  'QR Cancelled Test', now() + interval '1 hour', now() + interval '3 hours'
) p;

select
  set_config('cvpms.qr.single_use_id', p.visitor_pre_approvals_id::text, true),
  set_config('cvpms.qr.single_use_token', p.qr_token, true)
from public.resident_create_visitor_preapproval(
  current_setting('cvpms.qr.unit_id')::uuid,
  'QR Single Use Test', now() + interval '1 hour', now() + interval '3 hours'
) p;

select
  set_config('cvpms.qr.unauthorized_id', p.visitor_pre_approvals_id::text, true),
  set_config('cvpms.qr.unauthorized_token', p.qr_token, true)
from public.resident_create_visitor_preapproval(
  current_setting('cvpms.qr.unit_id')::uuid,
  'QR Unauthorized Test', now() + interval '1 hour', now() + interval '3 hours'
) p;

select
  set_config('cvpms.qr.reissued_id', p.visitor_pre_approvals_id::text, true),
  set_config('cvpms.qr.reissued_old_token', p.qr_token, true)
from public.resident_create_visitor_preapproval(
  current_setting('cvpms.qr.unit_id')::uuid,
  'QR Reissue Test', now() + interval '1 hour', now() + interval '3 hours'
) p;

select public.resident_cancel_visitor_preapproval(
  current_setting('cvpms.qr.cancelled_id')::uuid
);

select set_config('cvpms.qr.reissued_new_token', p.qr_token, true)
from public.resident_regenerate_visitor_pass(
  current_setting('cvpms.qr.reissued_id')::uuid
) p;

reset role;

-- Simulate elapsed pass expiry and pre-approval expiry independently.
update public.visitor_passes
set expires_at = now() - interval '1 second'
where visitor_pre_approvals_id = current_setting('cvpms.qr.expired_pass_id')::uuid;

update public.visitor_pre_approvals
set expires_at = now() - interval '1 second'
where visitor_pre_approvals_id = current_setting('cvpms.qr.expired_preapproval_id')::uuid;

-- Guard attempts: expired, cancelled, reused and superseded QR tokens must fail.
select set_config('request.jwt.claim.sub', current_setting('cvpms.qr.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select extensions.throws_ok(
  $$select public.guard_validate_visitor_qr(current_setting('cvpms.qr.expired_pass_token'))$$,
  'P0001', 'qr_invalid_expired_or_used',
  'Guard rejects an expired QR pass'
);

select extensions.throws_ok(
  $$select public.guard_validate_visitor_qr(current_setting('cvpms.qr.expired_preapproval_token'))$$,
  'P0001', 'preapproval_not_approved',
  'Guard rejects an expired Visitor PreApproval even if the pass expiry has not elapsed'
);

select extensions.throws_ok(
  $$select public.guard_validate_visitor_qr(current_setting('cvpms.qr.cancelled_token'))$$,
  'P0001', 'qr_invalid_expired_or_used',
  'Guard rejects a cancelled/revoked Visitor QR pass'
);

select set_config(
  'cvpms.qr.single_use_record_id',
  public.guard_validate_visitor_qr(current_setting('cvpms.qr.single_use_token'))::text,
  true
);

select extensions.throws_ok(
  $$select public.guard_validate_visitor_qr(current_setting('cvpms.qr.single_use_token'))$$,
  'P0001', 'qr_invalid_expired_or_used',
  'Guard rejects a second use of the same one-time QR token'
);

select extensions.throws_ok(
  $$select public.guard_validate_visitor_qr(current_setting('cvpms.qr.reissued_old_token'))$$,
  'P0001', 'qr_invalid_expired_or_used',
  'Reissuing a Visitor QR immediately invalidates the previous token'
);

select extensions.ok(
  public.guard_validate_visitor_qr(current_setting('cvpms.qr.reissued_new_token')) is not null,
  'The replacement QR token remains valid after reissue'
);

reset role;

-- A valid QR token is still not a Resident operation: only Guard/Admin may scan it.
select set_config('request.jwt.claim.sub', current_setting('cvpms.qr.resident_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select extensions.throws_ok(
  $$select public.guard_validate_visitor_qr(current_setting('cvpms.qr.unauthorized_token'))$$,
  'P0001', 'guard_required',
  'Resident cannot invoke the Guard QR validation workflow'
);

select * from extensions.finish();
rollback;
