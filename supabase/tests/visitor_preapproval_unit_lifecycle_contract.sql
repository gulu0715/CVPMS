-- Visitor PreApproval creation must serialize against Unit deactivation.
-- The workflow fixture is transaction-scoped and rolled back.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(7);

select extensions.ok(
  position(
    'from public.profiles p' || chr(10) ||
    '  join public.unit_memberships m on m.profiles_id = p.profiles_id'
    in pg_get_functiondef(
      'public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text)'::regprocedure
    )
  ) <
  position(
    'from public.residential_units ru'
    in pg_get_functiondef(
      'public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text)'::regprocedure
    )
  )
  and position(
    'for update of p, m'
    in pg_get_functiondef(
      'public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text)'::regprocedure
    )
  ) <
  position(
    'from public.residential_units ru' || chr(10) ||
    '  where ru.residential_units_id = p_residential_units_id' || chr(10) ||
    '    and ru.is_active' || chr(10) ||
    '  for update'
    in pg_get_functiondef(
      'public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text)'::regprocedure
    )
  ),
  'Resident Profile and active Unit Membership are locked before the Unit row'
);

select extensions.ok(
  position(
    'from public.residential_units ru' || chr(10) ||
    '  where ru.residential_units_id = p_residential_units_id' || chr(10) ||
    '    and ru.is_active' || chr(10) ||
    '  for update'
    in pg_get_functiondef(
      'public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text)'::regprocedure
    )
  ) <
  position(
    'insert into public.visitor_pre_approvals as inserted_preapproval'
    in pg_get_functiondef(
      'public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text)'::regprocedure
    )
  ),
  'Resident PreApproval creation locks an active Unit before inserting PreApproval/Pass rows'
);

select extensions.ok(
  position(
    'from public.residential_units ru' || chr(10) ||
    '  where ru.residential_units_id = p_residential_units_id' || chr(10) ||
    '    and ru.is_active' || chr(10) ||
    '  for update'
    in pg_get_functiondef('public.guard_register_walk_in(uuid,text,text,text,text)'::regprocedure)
  ) <
  position(
    'insert into public.visitor_records as inserted_record'
    in pg_get_functiondef('public.guard_register_walk_in(uuid,text,text,text,text)'::regprocedure)
  ),
  'Guard walk-in check-in locks an active Unit before inserting the VisitorRecord'
);

select extensions.ok(
  position(
    'where residential_units_id = p_residential_units_id for update'
    in pg_get_functiondef('public.admin_update_unit(uuid,text,text,text,boolean)'::regprocedure)
  ) <
  position(
    'update public.visitor_pre_approvals'
    in pg_get_functiondef('public.admin_update_unit(uuid,text,text,text,boolean)'::regprocedure)
  ),
  'Admin Unit deactivation locks Unit before cancelling its Visitor PreApprovals'
);

select set_config('cvpms.preapproval.admin_auth_id',
  (select id::text from auth.users where lower(email) = 'admin@cvpms.test'), true);
select set_config('cvpms.preapproval.resident_auth_id',
  (select id::text from auth.users where lower(email) = 'alicia.tan@cvpms.test'), true);
select set_config('cvpms.preapproval.guard_auth_id',
  (select id::text from auth.users where lower(email) = 'guard@cvpms.test'), true);
select set_config('cvpms.preapproval.unit_id',
  (select residential_units_id::text from public.residential_units
   where block_name = 'MAPLE RESIDENCES - BLOCK A' and unit_number = 'F1-U1'), true);
select set_config('cvpms.preapproval.block_name',
  (select block_name from public.residential_units
   where residential_units_id = current_setting('cvpms.preapproval.unit_id')::uuid), true);
select set_config('cvpms.preapproval.unit_number',
  (select unit_number from public.residential_units
   where residential_units_id = current_setting('cvpms.preapproval.unit_id')::uuid), true);
select set_config('cvpms.preapproval.floor_label',
  (select coalesce(floor_label, '') from public.residential_units
   where residential_units_id = current_setting('cvpms.preapproval.unit_id')::uuid), true);

-- Create a pass before disabling the Unit.
select set_config('request.jwt.claim.sub', current_setting('cvpms.preapproval.resident_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select
  set_config('cvpms.preapproval.id', p.visitor_pre_approvals_id::text, true),
  set_config('cvpms.preapproval.token', p.qr_token, true)
from public.resident_create_visitor_preapproval(
  current_setting('cvpms.preapproval.unit_id')::uuid,
  'Unit Deactivation QR Test',
  now() + interval '1 hour',
  now() + interval '3 hours'
) p;

reset role;

-- Admin disables the Unit. The existing PreApproval is cancelled in the same
-- transaction and Guard validation must reject its previously issued QR.
select set_config('request.jwt.claim.sub', current_setting('cvpms.preapproval.admin_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select public.admin_update_unit(
  current_setting('cvpms.preapproval.unit_id')::uuid,
  current_setting('cvpms.preapproval.block_name'),
  current_setting('cvpms.preapproval.unit_number'),
  nullif(current_setting('cvpms.preapproval.floor_label'), ''),
  false
);

reset role;

select set_config('request.jwt.claim.sub', current_setting('cvpms.preapproval.resident_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select extensions.throws_ok(
  $$select * from public.resident_create_visitor_preapproval(
    current_setting('cvpms.preapproval.unit_id')::uuid,
    'Must Not Be Created',
    now() + interval '1 hour',
    now() + interval '3 hours'
  )$$,
  'P0001', 'unit_not_found_or_inactive',
  'Resident cannot create a new Visitor PreApproval after Unit deactivation'
);

reset role;

select set_config('request.jwt.claim.sub', current_setting('cvpms.preapproval.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select extensions.throws_ok(
  $select public.guard_register_walk_in(
    current_setting('cvpms.preapproval.unit_id')::uuid,
    'Walk-In After Unit Deactivation',
    null,
    null,
    'Must be rejected'
  )$,
  'P0001', 'unit_not_found_or_inactive',
  'Guard cannot check in a new walk-in visitor after Unit deactivation'
);

select extensions.throws_ok(
  $select public.guard_validate_visitor_qr(current_setting('cvpms.preapproval.token'))$,
  'P0001', 'preapproval_not_approved',
  'Guard cannot validate a QR issued before its Unit was deactivated'
);

reset role;

select * from extensions.finish();
rollback;
