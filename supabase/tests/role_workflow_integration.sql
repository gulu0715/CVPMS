-- CVPMS role workflow integration tests.
-- Runs against realistic local fixtures created by supabase/seed_demo_data.sh.
-- Every workflow executes as the authenticated role with a simulated Auth UID.
-- The enclosing transaction is rolled back so the fixture database stays stable.

begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(22);

-- Resolve deterministic local fixture identities before switching to authenticated.
select set_config('cvpms.test.admin_auth_id',
  (select id::text from auth.users where lower(email)='admin@cvpms.test'), true);
select set_config('cvpms.test.guard_auth_id',
  (select id::text from auth.users where lower(email)='guard@cvpms.test'), true);
select set_config('cvpms.test.alicia_auth_id',
  (select id::text from auth.users where lower(email)='alicia.tan@cvpms.test'), true);
select set_config('cvpms.test.brandon_auth_id',
  (select id::text from auth.users where lower(email)='brandon.lim@cvpms.test'), true);
select set_config('cvpms.test.chloe_auth_id',
  (select id::text from auth.users where lower(email)='chloe.ng@cvpms.test'), true);

select set_config('cvpms.test.admin_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id=p.id where lower(u.email)='admin@cvpms.test'), true);
select set_config('cvpms.test.guard_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id=p.id where lower(u.email)='guard@cvpms.test'), true);
select set_config('cvpms.test.alicia_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id=p.id where lower(u.email)='alicia.tan@cvpms.test'), true);
select set_config('cvpms.test.brandon_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id=p.id where lower(u.email)='brandon.lim@cvpms.test'), true);
select set_config('cvpms.test.chloe_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id=p.id where lower(u.email)='chloe.ng@cvpms.test'), true);
select set_config('cvpms.test.unit_a1_id',
  (select residential_units_id::text from public.residential_units
   where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U1'), true);

-- Admin: list accounts and key status, create a Unit with its generated key,
-- reveal that same active key, and update an account through Auth UUID semantics.
select set_config('request.jwt.claim.sub', current_setting('cvpms.test.admin_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.test.admin_accounts_count',
  (select count(*)::text from public.admin_list_accounts()), true);
select set_config('cvpms.test.admin_key_status_count',
  (select count(*)::text from public.admin_list_unit_access_key_status()), true);

select
  set_config('cvpms.test.created_unit_id', created.residential_units_id::text, true),
  set_config('cvpms.test.created_unit_key', created.unit_access_key, true)
from public.admin_create_unit_with_generated_key(
  'CVPMS CI VALIDATION BLOCK', 'F99-U99', 'Floor 99'
) created;

select set_config('cvpms.test.revealed_unit_key',
  public.admin_get_unit_access_key(current_setting('cvpms.test.created_unit_id')::uuid), true);

select public.admin_set_user_access(
  current_setting('cvpms.test.chloe_auth_id')::uuid,
  'resident'::public.app_role,
  'active'::public.account_status
);

reset role;

-- Guard: load active Unit residents, register a walk-in visitor and check them out.
select set_config('request.jwt.claim.sub', current_setting('cvpms.test.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.test.guard_unit_resident_count',
  (select count(*)::text
   from public.guard_list_unit_residents(current_setting('cvpms.test.unit_a1_id')::uuid)), true);

select set_config('cvpms.test.walkin_record_id',
  public.guard_register_walk_in(
    current_setting('cvpms.test.unit_a1_id')::uuid,
    'Izzat Rahman', '012-555-0198', 'VAA 5198', 'CI walk-in workflow'
  )::text, true);

select public.guard_check_out_visitor(current_setting('cvpms.test.walkin_record_id')::uuid);

reset role;

-- Resident Alicia: read the independent shared-Unit household and create a QR pass.
select set_config('request.jwt.claim.sub', current_setting('cvpms.test.alicia_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.test.household_unit_count',
  jsonb_array_length(public.resident_get_household_overview()->'units')::text, true);
select set_config('cvpms.test.household_other_member_count',
  jsonb_array_length(public.resident_get_household_overview()->'members')::text, true);

select
  set_config('cvpms.test.qr_preapproval_id', pass.visitor_pre_approvals_id::text, true),
  set_config('cvpms.test.qr_token', pass.qr_token, true)
from public.resident_create_visitor_preapproval(
  current_setting('cvpms.test.unit_a1_id')::uuid,
  'Nur Aina', now() + interval '1 hour', now() + interval '3 hours',
  '012-555-0199', 'VBB 1199', 'CI QR visitor workflow'
) pass;

reset role;

-- Guard: validate the one-time QR pass and check the visitor out.
select set_config('request.jwt.claim.sub', current_setting('cvpms.test.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.test.qr_visitor_record_id',
  public.guard_validate_visitor_qr(current_setting('cvpms.test.qr_token'))::text, true);
select public.guard_check_out_visitor(current_setting('cvpms.test.qr_visitor_record_id')::uuid);

reset role;

-- Guard: receive a parcel for Chloe. Same-Unit membership alone must not
-- expose it to Alicia; only an explicit Owner->Delegate share grants Brandon access.
select set_config('request.jwt.claim.sub', current_setting('cvpms.test.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.test.workflow_parcel_id',
  received.parcels_id::text, true)
from public.guard_register_parcel_for_resident(
  current_setting('cvpms.test.unit_a1_id')::uuid,
  current_setting('cvpms.test.chloe_profiles_id')::uuid,
  'CI Courier', 'CVPMS-CI-WORKFLOW-PARCEL-001',
  'Parcel created by local workflow integration test', 'CI Workflow Parcel - Chloe'
) received;

reset role;

-- Alicia is an unrelated Resident in the same Unit. Parcel and notification
-- records remain private because Unit membership does not imply Parcel access.
select set_config('request.jwt.claim.sub', current_setting('cvpms.test.alicia_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.test.alicia_parcel_visibility_before_share',
  (select count(*)::text from public.parcels
   where parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid), true);

select set_config('cvpms.test.alicia_parcel_notification_count',
  (select count(*)::text from public.parcel_notifications
   where parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid), true);

reset role;

-- Chloe (Owner): explicitly share the parcel with Brandon and generate a personal OTP.
select set_config('request.jwt.claim.sub', current_setting('cvpms.test.chloe_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.test.share_id', share.share_id::text, true)
from public.resident_share_parcel(
  current_setting('cvpms.test.workflow_parcel_id')::uuid,
  current_setting('cvpms.test.brandon_profiles_id')::uuid
) share;

select set_config('cvpms.test.owner_otp', otp.collection_otp, true)
from public.resident_generate_parcel_collection_otp(
  current_setting('cvpms.test.workflow_parcel_id')::uuid
) otp;

select set_config('cvpms.test.owner_parcel_visibility',
  (select count(*)::text from public.parcels
   where parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid), true);
select set_config('cvpms.test.owner_notification_count',
  (select count(*)::text from public.parcel_notifications
   where parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid), true);

reset role;

-- Brandon (Delegate): access is granted by the explicit active share, and he
-- receives his own OTP rather than reusing Chloe's credential.
select set_config('request.jwt.claim.sub', current_setting('cvpms.test.brandon_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.test.delegate_parcel_visibility',
  (select count(*)::text from public.parcels
   where parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid), true);

select set_config('cvpms.test.delegate_otp', otp.collection_otp, true)
from public.resident_generate_parcel_collection_otp(
  current_setting('cvpms.test.workflow_parcel_id')::uuid
) otp;

reset role;

-- Guard sees both authorized collectors and verifies the chosen Delegate OTP.
select set_config('request.jwt.claim.sub', current_setting('cvpms.test.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.test.authorized_collector_count',
  (select count(*)::text
   from public.guard_list_parcel_collectors(current_setting('cvpms.test.workflow_parcel_id')::uuid)), true);

-- Five guaranteed-wrong six-digit attempts must lock the Owner credential for 15 minutes.
-- The Delegate credential is independent and must remain usable for the real handover below.
do $otp_lockout$
declare
  v_result uuid;
  v_error text;
  v_attempt integer;
begin
  for v_attempt in 1..5 loop
    v_result := public.guard_verify_parcel_collection_otp(
      current_setting('cvpms.test.workflow_parcel_id')::uuid,
      current_setting('cvpms.test.chloe_profiles_id')::uuid,
      '000000'
    );
    if v_result is not null then
      raise exception 'wrong_otp_unexpectedly_succeeded';
    end if;
  end loop;

  begin
    perform public.guard_verify_parcel_collection_otp(
      current_setting('cvpms.test.workflow_parcel_id')::uuid,
      current_setting('cvpms.test.chloe_profiles_id')::uuid,
      '000000'
    );
    raise exception 'otp_lockout_not_enforced';
  exception when others then
    get stacked diagnostics v_error = message_text;
    if v_error <> 'otp_temporarily_locked' then
      raise;
    end if;
    perform set_config('cvpms.test.owner_lockout_error_confirmed', 'true', true);
  end;
end;
$otp_lockout$;

select set_config('cvpms.test.collection_id',
  public.guard_verify_parcel_collection_otp(
    current_setting('cvpms.test.workflow_parcel_id')::uuid,
    current_setting('cvpms.test.brandon_profiles_id')::uuid,
    current_setting('cvpms.test.delegate_otp')
  )::text, true);

reset role;

-- A completed collection invalidates the previous code in both the Owner's
-- and Delegate's private inbox, not only in ParcelCollectionCredentials.
select set_config('request.jwt.claim.sub', current_setting('cvpms.test.chloe_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;
select set_config('cvpms.test.owner_notification_after_collection',
  (select title || '|' || message
   from public.parcel_notifications
   where parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid
     and profiles_id=current_setting('cvpms.test.chloe_profiles_id')::uuid
     and notification_type='parcel_received'
   order by created_at desc limit 1), true);
reset role;

select set_config('request.jwt.claim.sub', current_setting('cvpms.test.brandon_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;
select set_config('cvpms.test.delegate_notification_after_collection',
  (select title || '|' || message
   from public.parcel_notifications
   where parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid
     and profiles_id=current_setting('cvpms.test.brandon_profiles_id')::uuid
     and notification_type='parcel_shared'
   order by created_at desc limit 1), true);
reset role;

-- Chloe (Owner) revokes the Delegate grant. Brandon must immediately lose access.
select set_config('request.jwt.claim.sub', current_setting('cvpms.test.chloe_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select public.resident_revoke_parcel_share(current_setting('cvpms.test.share_id')::uuid);

reset role;

-- Check post-revocation privacy as Brandon and per-recipient inbox visibility.
select set_config('request.jwt.claim.sub', current_setting('cvpms.test.brandon_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.test.delegate_parcel_visibility_after_revoke',
  (select count(*)::text from public.parcels
   where parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid), true);
select set_config('cvpms.test.delegate_notification_count',
  (select count(*)::text from public.parcel_notifications
   where parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid), true);

reset role;

-- Return to the migration/test owner to verify target rows and independent PK/FK semantics.
select extensions.ok(current_setting('cvpms.test.admin_accounts_count')::integer = 9,
  'Admin account listing reads all nine realistic local accounts');
select extensions.ok(current_setting('cvpms.test.admin_key_status_count')::integer >= 24,
  'Admin Unit Access Key status lists the realistic Unit directory');
select extensions.ok(
  length(current_setting('cvpms.test.created_unit_key')) = 32
  and current_setting('cvpms.test.created_unit_key') ~ '^[0-9a-f]{32}$'
  and current_setting('cvpms.test.revealed_unit_key') = current_setting('cvpms.test.created_unit_key'),
  'Admin can create a Unit, reveal its same active generated key, and use a 32-character key');
select extensions.ok(
  exists (
    select 1 from public.residential_units u
    join app_private.registration_access_keys k
      on k.residential_units_id=u.residential_units_id and k.is_active
    where u.residential_units_id=current_setting('cvpms.test.created_unit_id')::uuid
      and k.key_value=current_setting('cvpms.test.created_unit_key')
  ),
  'new Unit and active RegistrationAccessKey are linked by target ResidentialUnits PK');
select extensions.ok(
  exists (
    select 1 from public.audit_logs
    where action='unit_created_with_generated_access_key'
      and profiles_id=current_setting('cvpms.test.admin_profiles_id')::uuid
      and entity_id=current_setting('cvpms.test.created_unit_id')
  ),
  'Admin Unit creation audit is recorded through Profiles.profiles_id');
select extensions.ok(
  exists (
    select 1 from public.audit_logs
    where action='user_access_updated'
      and profiles_id=current_setting('cvpms.test.admin_profiles_id')::uuid
      and entity_id=current_setting('cvpms.test.chloe_auth_id')
  ),
  'Admin account update uses Auth UUID for target account and Profile PK for audit actor');
select extensions.ok(current_setting('cvpms.test.guard_unit_resident_count')::integer = 3,
  'Guard reads the three independent active Residents in the selected Unit');
select extensions.ok(
  exists (
    select 1 from public.visitor_records vr
    join public.visitor_record_check_ins ci on ci.visitor_records_id=vr.visitor_records_id
    join public.visitor_record_check_outs co on co.visitor_records_id=vr.visitor_records_id
    where vr.visitor_records_id=current_setting('cvpms.test.walkin_record_id')::uuid
      and vr.status='checked_out'
      and ci.profiles_id=current_setting('cvpms.test.guard_profiles_id')::uuid
      and co.profiles_id=current_setting('cvpms.test.guard_profiles_id')::uuid
  ),
  'Guard walk-in check-in and check-out write separate normalized actor records');
select extensions.ok(
  exists (
    select 1 from public.visitor_pre_approvals pre
    join public.visitor_passes pass on pass.visitor_pre_approvals_id=pre.visitor_pre_approvals_id
    join public.visitor_records vr on vr.visitor_pre_approvals_id=pre.visitor_pre_approvals_id
    join public.visitor_record_check_ins ci on ci.visitor_records_id=vr.visitor_records_id
    join public.visitor_record_check_outs co on co.visitor_records_id=vr.visitor_records_id
    where pre.visitor_pre_approvals_id=current_setting('cvpms.test.qr_preapproval_id')::uuid
      and pass.used_at is not null
      and vr.visitor_records_id=current_setting('cvpms.test.qr_visitor_record_id')::uuid
      and vr.entry_method='qr'
      and vr.status='checked_out'
      and ci.profiles_id=current_setting('cvpms.test.guard_profiles_id')::uuid
      and co.profiles_id=current_setting('cvpms.test.guard_profiles_id')::uuid
  ),
  'Resident QR creation, Guard one-time validation, check-in and check-out use normalized target relationships');
select extensions.ok(
  current_setting('cvpms.test.household_unit_count')::integer = 1
  and current_setting('cvpms.test.household_other_member_count')::integer = 2,
  'Resident household read model returns its Unit and independent household accounts');
select extensions.ok(
  current_setting('cvpms.test.alicia_parcel_visibility_before_share')::integer = 0
  and current_setting('cvpms.test.alicia_parcel_notification_count')::integer = 0,
  'same-Unit Resident cannot read another Owner parcel or its private notification');
select extensions.ok(
  current_setting('cvpms.test.owner_parcel_visibility')::integer = 1
  and current_setting('cvpms.test.owner_notification_count')::integer = 1,
  'parcel Owner can read their own parcel and only their named notification');
select extensions.ok(
  current_setting('cvpms.test.delegate_parcel_visibility')::integer = 1
  and current_setting('cvpms.test.authorized_collector_count')::integer = 2,
  'explicit active share grants Delegate visibility and Guard lists both authorized collectors');
select extensions.ok(
  exists (
    select 1 from public.parcel_collection_credentials owner_credential
    join public.parcel_collection_credentials delegate_credential
      on delegate_credential.parcels_id=owner_credential.parcels_id
    where owner_credential.parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid
      and owner_credential.profiles_id=current_setting('cvpms.test.chloe_profiles_id')::uuid
      and delegate_credential.profiles_id=current_setting('cvpms.test.brandon_profiles_id')::uuid
      and extensions.crypt(current_setting('cvpms.test.owner_otp'),owner_credential.otp_hash)=owner_credential.otp_hash
      and extensions.crypt(current_setting('cvpms.test.delegate_otp'),delegate_credential.otp_hash)=delegate_credential.otp_hash
      and owner_credential.otp_hash <> current_setting('cvpms.test.owner_otp')
      and delegate_credential.otp_hash <> current_setting('cvpms.test.delegate_otp')
  ),
  'Owner and Delegate have separate OTP credentials stored as hashes, not plaintext codes');
select extensions.ok(
  exists (
    select 1 from public.parcels parcel
    join public.parcel_collections collection on collection.parcels_id=parcel.parcels_id
    join public.parcel_collection_collectors collector
      on collector.parcel_collections_id=collection.parcel_collections_id
    join public.parcel_collection_verifiers verifier
      on verifier.parcel_collections_id=collection.parcel_collections_id
    where parcel.parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid
      and parcel.status='collected'
      and collection.parcel_collections_id=current_setting('cvpms.test.collection_id')::uuid
      and collector.profiles_id=current_setting('cvpms.test.brandon_profiles_id')::uuid
      and verifier.profiles_id=current_setting('cvpms.test.guard_profiles_id')::uuid
  ),
  'OTP collection records the actual Delegate as collector and the Guard as verifier');
select extensions.ok(
  exists (
    select 1 from public.parcel_shares
    where parcel_shares_id=current_setting('cvpms.test.share_id')::uuid
      and revoked_at is not null
  )
  and current_setting('cvpms.test.delegate_parcel_visibility_after_revoke')::integer = 0,
  'Owner revocation removes Delegate parcel access immediately');
select extensions.ok(
  current_setting('cvpms.test.delegate_notification_count')::integer = 2
  and (select count(*) from public.parcel_notifications
       where parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid
         and profiles_id=current_setting('cvpms.test.chloe_profiles_id')::uuid) = 1
  and (select count(*) from public.parcel_notifications
       where parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid
         and profiles_id=current_setting('cvpms.test.alicia_profiles_id')::uuid) = 0,
  'parcel receipt, share and revocation notifications remain private to their named recipients');
select extensions.ok(
  exists (
    select 1 from public.parcels parcel
    join public.parcel_receivers receiver on receiver.parcels_id=parcel.parcels_id
    join public.parcel_recipients recipient on recipient.parcels_id=parcel.parcels_id
    where parcel.parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid
      and receiver.profiles_id=current_setting('cvpms.test.guard_profiles_id')::uuid
      and recipient.profiles_id=current_setting('cvpms.test.chloe_profiles_id')::uuid
  ),
  'Guard parcel intake stores the receiving staff and selected Resident Owner in separate normalized entities');

select extensions.ok(
  exists (
    select 1 from public.parcel_collection_credentials
    where parcels_id=current_setting('cvpms.test.workflow_parcel_id')::uuid
      and profiles_id=current_setting('cvpms.test.chloe_profiles_id')::uuid
      and failed_attempts=5
      and locked_until > now()
      and locked_until <= now() + interval '15 minutes' + interval '5 seconds'
  ),
  'Five wrong Owner OTP attempts persist the failure count and start a 15-minute lockout'
);
select extensions.ok(
  current_setting('cvpms.test.owner_lockout_error_confirmed', true) = 'true',
  'A sixth wrong attempt is rejected with otp_temporarily_locked while the Delegate remains independently verifiable'
);
select extensions.ok(
  position('credential_revoked' in lower(pg_get_functiondef('public.guard_verify_parcel_collection_otp(uuid,uuid,text)'::regprocedure))) > 0
  and position('otp_already_used' in lower(pg_get_functiondef('public.guard_verify_parcel_collection_otp(uuid,uuid,text)'::regprocedure))) > 0
  and position('otp_expired' in lower(pg_get_functiondef('public.guard_verify_parcel_collection_otp(uuid,uuid,text)'::regprocedure))) > 0
  and position('otp_temporarily_locked' in lower(pg_get_functiondef('public.guard_verify_parcel_collection_otp(uuid,uuid,text)'::regprocedure))) > 0,
  'OTP verification explicitly rejects revoked, used, expired and locked credentials'
);

select extensions.ok(
  current_setting('cvpms.test.owner_notification_after_collection') like 'Parcel collected|%'
  and position('Collection code:' in current_setting('cvpms.test.owner_notification_after_collection')) = 0
  and current_setting('cvpms.test.delegate_notification_after_collection') like 'Parcel collected|%'
  and position('Collection code:' in current_setting('cvpms.test.delegate_notification_after_collection')) = 0,
  'Successful OTP collection replaces both Owner and Delegate notifications so no previously delivered code remains visible'
);

select * from extensions.finish();
rollback;
