-- Source contract for a consistent Visitor QR lifecycle lock order.
-- Guard validation, Resident reissue and Resident cancellation must all
-- serialize on VisitorPreApproval -> VisitorPass.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(4);

select extensions.ok(
  position(
    'from public.visitor_pre_approvals vpa' || chr(10) ||
    '  where vpa.visitor_pre_approvals_id = v_preapproval_id' || chr(10) ||
    '  for update'
    in pg_get_functiondef('public.guard_validate_visitor_qr(text)'::regprocedure)
  ) <
  position(
    'from public.visitor_passes vp' || chr(10) ||
    '  where vp.visitor_pre_approvals_id = v_preapproval_id' || chr(10) ||
    '  for update'
    in pg_get_functiondef('public.guard_validate_visitor_qr(text)'::regprocedure)
  ),
  'Guard QR validation locks PreApproval before its Pass'
);

select extensions.ok(
  position(
    'v_pass.token_hash <> encode(extensions.digest(p_qr_token, ''sha256''), ''hex'')'
    in pg_get_functiondef('public.guard_validate_visitor_qr(text)'::regprocedure)
  ) >
  position(
    'from public.visitor_passes vp' || chr(10) ||
    '  where vp.visitor_pre_approvals_id = v_preapproval_id' || chr(10) ||
    '  for update'
    in pg_get_functiondef('public.guard_validate_visitor_qr(text)'::regprocedure)
  ),
  'Guard rechecks the supplied token after acquiring the Pass lock'
);

select extensions.ok(
  position('from public.visitor_pre_approvals' in
    pg_get_functiondef('public.resident_regenerate_visitor_pass(uuid)'::regprocedure)
  ) <
  position('from public.visitor_passes vp' in
    pg_get_functiondef('public.resident_regenerate_visitor_pass(uuid)'::regprocedure)
  ),
  'Resident QR reissue locks PreApproval before Pass'
);

select extensions.ok(
  position('update public.visitor_pre_approvals' in
    pg_get_functiondef('public.resident_cancel_visitor_preapproval(uuid)'::regprocedure)
  ) <
  position('update public.visitor_passes' in
    pg_get_functiondef('public.resident_cancel_visitor_preapproval(uuid)'::regprocedure)
  ),
  'Resident QR cancellation updates PreApproval before Pass'
);

select * from extensions.finish();
rollback;
