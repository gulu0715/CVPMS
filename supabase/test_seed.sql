-- CVPMS development-only test fixtures. Safe to run repeatedly.
-- All records are visibly marked TEST DATA. Do not use in production.
begin;
do $seed$
declare
  v_admin uuid;
  v_unit1 uuid;
  v_unit2 uuid;
  v_unit3 uuid;
  v_pre_qr uuid;
  v_pre_pending uuid;
  v_parcel_otp uuid;
  v_parcel_collected uuid;
  v_qr_token text := 'CVPMS-DEMO-QR-ONE-TIME-2026-TEST-ONLY';
begin
  select id into v_admin
  from public.profiles
  where app_role = 'admin' and account_status = 'active'
  order by created_at
  limit 1;
  if v_admin is null then
    raise exception 'An active Admin profile is required before seeding CVPMS test fixtures';
  end if;

  insert into public.residential_units(block_name, unit_number, floor_label, is_active)
  values ('TEST-BLOCK', 'T-01', 'TEST FLOOR 1', true)
  on conflict (block_name, unit_number)
  do update set floor_label = excluded.floor_label, is_active = true
  returning id into v_unit1;

  insert into public.residential_units(block_name, unit_number, floor_label, is_active)
  values ('TEST-BLOCK', 'T-02', 'TEST FLOOR 2', true)
  on conflict (block_name, unit_number)
  do update set floor_label = excluded.floor_label, is_active = true
  returning id into v_unit2;

  insert into public.residential_units(block_name, unit_number, floor_label, is_active)
  values ('TEST-BLOCK', 'T-03', 'TEST FLOOR 3', true)
  on conflict (block_name, unit_number)
  do update set floor_label = excluded.floor_label, is_active = true
  returning id into v_unit3;

  select id into v_pre_qr from public.visitor_pre_approvals
  where notes = '[CVPMS_TEST_SEED_V1] QR one-time validation fixture' limit 1;
  if v_pre_qr is null then
    insert into public.visitor_pre_approvals(
      unit_id, created_by, visitor_name, visitor_phone, visitor_vehicle_no,
      expected_at, expires_at, status, notes
    ) values (
      v_unit1, v_admin, 'TEST VISITOR - QR VALIDATION', '010-000-0001', 'TEST-QR-01',
      now() + interval '1 day', now() + interval '2 days', 'approved',
      '[CVPMS_TEST_SEED_V1] QR one-time validation fixture'
    ) returning id into v_pre_qr;
  end if;

  select id into v_pre_pending from public.visitor_pre_approvals
  where notes = '[CVPMS_TEST_SEED_V1] Pending pre-approval fixture' limit 1;
  if v_pre_pending is null then
    insert into public.visitor_pre_approvals(
      unit_id, created_by, visitor_name, visitor_phone, visitor_vehicle_no,
      expected_at, expires_at, status, notes
    ) values (
      v_unit2, v_admin, 'TEST VISITOR - PENDING', '010-000-0002', 'TEST-PEND-02',
      now() + interval '2 days', now() + interval '3 days', 'pending',
      '[CVPMS_TEST_SEED_V1] Pending pre-approval fixture'
    ) returning id into v_pre_pending;
  end if;

  if not exists (select 1 from public.visitor_passes where preapproval_id = v_pre_qr) then
    insert into public.visitor_passes(preapproval_id, token_hash, expires_at)
    values (
      v_pre_qr,
      encode(extensions.digest(v_qr_token, 'sha256'), 'hex'),
      now() + interval '2 days'
    );
  end if;

  if not exists (select 1 from public.visitor_records where notes = '[CVPMS_TEST_SEED_V1] Walk-in visitor fixture - checked in') then
    insert into public.visitor_records(
      unit_id, visitor_name, visitor_phone, visitor_vehicle_no, entry_method,
      checked_in_by, checked_in_at, status, notes
    ) values (
      v_unit2, 'TEST VISITOR - WALK IN', '010-000-0003', 'TEST-WALK-03', 'walk_in',
      v_admin, now() - interval '20 minutes', 'checked_in',
      '[CVPMS_TEST_SEED_V1] Walk-in visitor fixture - checked in'
    );
  end if;

  if not exists (select 1 from public.visitor_records where notes = '[CVPMS_TEST_SEED_V1] Walk-in visitor fixture - checked out') then
    insert into public.visitor_records(
      unit_id, visitor_name, visitor_phone, visitor_vehicle_no, entry_method,
      checked_in_by, checked_in_at, checked_out_by, checked_out_at, status, notes
    ) values (
      v_unit3, 'TEST VISITOR - COMPLETED', '010-000-0004', 'TEST-DONE-04', 'walk_in',
      v_admin, now() - interval '2 hours', v_admin, now() - interval '90 minutes',
      'checked_out', '[CVPMS_TEST_SEED_V1] Walk-in visitor fixture - checked out'
    );
  end if;

  select id into v_parcel_otp from public.parcels
  where description = '[CVPMS_TEST_SEED_V1] OTP verification fixture' limit 1;
  if v_parcel_otp is null then
    insert into public.parcels(
      unit_id, received_by, recipient_name, courier_name, tracking_reference,
      description, status, received_at, notified_at
    ) values (
      v_unit1, v_admin, 'TEST RESIDENT - OTP FLOW', 'TEST COURIER',
      'TEST-OTP-001', '[CVPMS_TEST_SEED_V1] OTP verification fixture',
      'notified', now() - interval '10 minutes', now() - interval '9 minutes'
    ) returning id into v_parcel_otp;
  end if;

  if not exists (select 1 from public.parcel_credentials where parcel_id = v_parcel_otp) then
    insert into public.parcel_credentials(parcel_id, otp_hash, expires_at)
    values (
      v_parcel_otp,
      extensions.crypt('246810', extensions.gen_salt('bf')),
      now() + interval '7 days'
    );
  end if;

  if not exists (
    select 1 from public.parcel_notifications
    where parcel_id = v_parcel_otp
      and recipient_user_id = v_admin
      and message like '%[CVPMS_TEST_SEED_V1]%'
  ) then
    insert into public.parcel_notifications(
      parcel_id, recipient_user_id, notification_type, title, message
    ) values (
      v_parcel_otp, v_admin, 'parcel_received',
      'TEST DATA - Parcel received',
      'TEST DATA ONLY: OTP flow fixture. [CVPMS_TEST_SEED_V1]'
    );
  end if;

  select id into v_parcel_collected from public.parcels
  where description = '[CVPMS_TEST_SEED_V1] Completed collection history fixture' limit 1;
  if v_parcel_collected is null then
    insert into public.parcels(
      unit_id, received_by, recipient_name, courier_name, tracking_reference,
      description, status, received_at, notified_at, collected_at, collected_by
    ) values (
      v_unit3, v_admin, 'TEST RESIDENT - COLLECTION HISTORY', 'TEST COURIER',
      'TEST-COL-002', '[CVPMS_TEST_SEED_V1] Completed collection history fixture',
      'collected', now() - interval '1 day', now() - interval '1 day',
      now() - interval '20 hours', v_admin
    ) returning id into v_parcel_collected;
  end if;

  if not exists (select 1 from public.parcel_collections where parcel_id = v_parcel_collected) then
    insert into public.parcel_collections(parcel_id, collected_by, verified_by, verified_at)
    values (v_parcel_collected, v_admin, v_admin, now() - interval '20 hours');
  end if;

  if not exists (
    select 1 from public.audit_logs
    where action = 'test_seeded'
      and entity_type = 'test_fixture'
      and entity_id = 'CVPMS_TEST_SEED_V1'
  ) then
    insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
    values (
      v_admin, 'test_seeded', 'test_fixture', 'CVPMS_TEST_SEED_V1',
      jsonb_build_object('test_only', true, 'version', 1, 'note', 'Development fixtures; not real residents, visitors or parcels')
    );
  end if;
end
$seed$;
commit;
