-- CVPMS development-only fixtures. Idempotent and transactional.
-- Every fixture is clearly labelled. NEVER apply to a production database.
begin;

do $seed$
declare
  v_admin uuid;
  v_block text;
  v_floor integer;
  v_unit_no integer;
  v_unit1 uuid;
  v_unit2 uuid;
  v_unit3 uuid;
  v_unit4 uuid;
  v_unit5 uuid;
  v_pre_qr1 uuid;
  v_pre_pending uuid;
  v_pre_qr2 uuid;
  v_visitor_checked_in uuid;
  v_parcel_otp1 uuid;
  v_parcel_otp2 uuid;
  v_parcel_collected1 uuid;
  v_parcel_collected2 uuid;
  v_parcel_collected3 uuid;
  v_qr_token1 text := 'CVPMS-DEMO-QR-ONE-TIME-2026-TEST-ONLY';
  v_qr_token2 text := 'CVPMS-DEMO-QR-SECOND-2026-TEST-ONLY';
begin
  select id into v_admin
  from public.profiles
  where app_role = 'admin' and account_status = 'active'
  order by created_at
  limit 1;

  if v_admin is null then
    raise exception 'An active Admin profile is required before seeding CVPMS test fixtures';
  end if;

  -- Migrate the three original sample units into the first three slots of the
  -- requested 3-block x 4-floor x 2-unit layout without losing their foreign keys.
  update public.residential_units
  set block_name = 'TEST-BLOCK-A', unit_number = 'F1-U1', floor_label = 'Floor 1', is_active = true
  where block_name = 'TEST-BLOCK' and unit_number = 'T-01';

  update public.residential_units
  set block_name = 'TEST-BLOCK-A', unit_number = 'F1-U2', floor_label = 'Floor 1', is_active = true
  where block_name = 'TEST-BLOCK' and unit_number = 'T-02';

  update public.residential_units
  set block_name = 'TEST-BLOCK-A', unit_number = 'F2-U1', floor_label = 'Floor 2', is_active = true
  where block_name = 'TEST-BLOCK' and unit_number = 'T-03';

  -- Create exactly 24 demo homes: 3 blocks, 4 floors per block, 2 units per floor.
  for v_floor in 1..4 loop
    for v_unit_no in 1..2 loop
      foreach v_block in array array['TEST-BLOCK-A','TEST-BLOCK-B','TEST-BLOCK-C'] loop
        insert into public.residential_units(block_name, unit_number, floor_label, is_active)
        values (
          v_block,
          format('F%s-U%s', v_floor, v_unit_no),
          format('Floor %s', v_floor),
          true
        )
        on conflict (block_name, unit_number)
        do update set floor_label = excluded.floor_label, is_active = true;
      end loop;
    end loop;
  end loop;

  select id into v_unit1 from public.residential_units where block_name='TEST-BLOCK-A' and unit_number='F1-U1';
  select id into v_unit2 from public.residential_units where block_name='TEST-BLOCK-A' and unit_number='F1-U2';
  select id into v_unit3 from public.residential_units where block_name='TEST-BLOCK-A' and unit_number='F2-U1';
  select id into v_unit4 from public.residential_units where block_name='TEST-BLOCK-B' and unit_number='F1-U1';
  select id into v_unit5 from public.residential_units where block_name='TEST-BLOCK-C' and unit_number='F1-U1';

  -- 3 visitor pre-approvals: two approved passes and one pending request.
  select id into v_pre_qr1 from public.visitor_pre_approvals
  where notes='[CVPMS_TEST_SEED_V1] QR one-time validation fixture' limit 1;
  if v_pre_qr1 is null then
    insert into public.visitor_pre_approvals(
      unit_id,created_by,visitor_name,visitor_phone,visitor_vehicle_no,
      expected_at,expires_at,status,notes
    ) values (
      v_unit1,v_admin,'TEST VISITOR - QR VALIDATION 01','010-000-0001','TEST-QR-01',
      now()+interval '1 day',now()+interval '2 days','approved',
      '[CVPMS_TEST_SEED_V1] QR one-time validation fixture'
    ) returning id into v_pre_qr1;
  end if;

  select id into v_pre_pending from public.visitor_pre_approvals
  where notes='[CVPMS_TEST_SEED_V1] Pending pre-approval fixture' limit 1;
  if v_pre_pending is null then
    insert into public.visitor_pre_approvals(
      unit_id,created_by,visitor_name,visitor_phone,visitor_vehicle_no,
      expected_at,expires_at,status,notes
    ) values (
      v_unit2,v_admin,'TEST VISITOR - PENDING','010-000-0002','TEST-PEND-02',
      now()+interval '2 days',now()+interval '3 days','pending',
      '[CVPMS_TEST_SEED_V1] Pending pre-approval fixture'
    ) returning id into v_pre_pending;
  end if;

  select id into v_pre_qr2 from public.visitor_pre_approvals
  where notes='[CVPMS_TEST_SEED_V1] Second QR validation fixture' limit 1;
  if v_pre_qr2 is null then
    insert into public.visitor_pre_approvals(
      unit_id,created_by,visitor_name,visitor_phone,visitor_vehicle_no,
      expected_at,expires_at,status,notes
    ) values (
      v_unit3,v_admin,'TEST VISITOR - QR VALIDATION 02','010-000-0005','TEST-QR-02',
      now()+interval '1 day',now()+interval '2 days','approved',
      '[CVPMS_TEST_SEED_V1] Second QR validation fixture'
    ) returning id into v_pre_qr2;
  end if;

  if not exists(select 1 from public.visitor_passes where preapproval_id=v_pre_qr1) then
    insert into public.visitor_passes(preapproval_id,token_hash,expires_at)
    values(v_pre_qr1,encode(extensions.digest(v_qr_token1,'sha256'),'hex'),now()+interval '2 days');
  end if;
  if not exists(select 1 from public.visitor_passes where preapproval_id=v_pre_qr2) then
    insert into public.visitor_passes(preapproval_id,token_hash,expires_at)
    values(v_pre_qr2,encode(extensions.digest(v_qr_token2,'sha256'),'hex'),now()+interval '2 days');
  end if;

  -- At least 3 walk-in/history rows; each entry is labelled TEST DATA.
  if not exists(select 1 from public.visitor_records where notes='[CVPMS_TEST_SEED_V1] Walk-in visitor fixture - checked in') then
    insert into public.visitor_records(
      unit_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,
      checked_in_by,checked_in_at,status,notes
    ) values (
      v_unit2,'TEST VISITOR - WALK IN 01','010-000-0003','TEST-WALK-03','walk_in',
      v_admin,now()-interval '20 minutes','checked_in',
      '[CVPMS_TEST_SEED_V1] Walk-in visitor fixture - checked in'
    );
  end if;

  if not exists(select 1 from public.visitor_records where notes='[CVPMS_TEST_SEED_V1] Walk-in visitor fixture - checked out') then
    insert into public.visitor_records(
      unit_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,
      checked_in_by,checked_in_at,checked_out_by,checked_out_at,status,notes
    ) values (
      v_unit3,'TEST VISITOR - COMPLETED','010-000-0004','TEST-DONE-04','walk_in',
      v_admin,now()-interval '2 hours',v_admin,now()-interval '90 minutes','checked_out',
      '[CVPMS_TEST_SEED_V1] Walk-in visitor fixture - checked out'
    );
  end if;

  if not exists(select 1 from public.visitor_records where notes='[CVPMS_TEST_SEED_V1] Additional walk-in visitor fixture') then
    insert into public.visitor_records(
      unit_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,
      checked_in_by,checked_in_at,status,notes
    ) values (
      v_unit4,'TEST VISITOR - WALK IN 02','010-000-0006','TEST-WALK-06','walk_in',
      v_admin,now()-interval '5 minutes','checked_in',
      '[CVPMS_TEST_SEED_V1] Additional walk-in visitor fixture'
    );
  end if;

  -- 2 separate live OTP parcels. Only bcrypt hashes are stored in the credentials table.
  select id into v_parcel_otp1 from public.parcels
  where description='[CVPMS_TEST_SEED_V1] OTP verification fixture' limit 1;
  if v_parcel_otp1 is null then
    insert into public.parcels(
      unit_id,received_by,recipient_name,courier_name,tracking_reference,
      description,status,received_at,notified_at
    ) values (
      v_unit1,v_admin,'TEST RESIDENT - OTP FLOW 01','TEST COURIER',
      'TEST-OTP-001','[CVPMS_TEST_SEED_V1] OTP verification fixture',
      'notified',now()-interval '10 minutes',now()-interval '9 minutes'
    ) returning id into v_parcel_otp1;
  end if;
  if not exists(select 1 from public.parcel_credentials where parcel_id=v_parcel_otp1) then
    insert into public.parcel_credentials(parcel_id,otp_hash,expires_at)
    values(v_parcel_otp1,extensions.crypt('246810',extensions.gen_salt('bf')),now()+interval '7 days');
  end if;

  select id into v_parcel_otp2 from public.parcels
  where description='[CVPMS_TEST_SEED_V1] Second OTP verification fixture' limit 1;
  if v_parcel_otp2 is null then
    insert into public.parcels(
      unit_id,received_by,recipient_name,courier_name,tracking_reference,
      description,status,received_at,notified_at
    ) values (
      v_unit2,v_admin,'TEST RESIDENT - OTP FLOW 02','TEST COURIER',
      'TEST-OTP-002','[CVPMS_TEST_SEED_V1] Second OTP verification fixture',
      'notified',now()-interval '15 minutes',now()-interval '14 minutes'
    ) returning id into v_parcel_otp2;
  end if;
  if not exists(select 1 from public.parcel_credentials where parcel_id=v_parcel_otp2) then
    insert into public.parcel_credentials(parcel_id,otp_hash,expires_at)
    values(v_parcel_otp2,extensions.crypt('135790',extensions.gen_salt('bf')),now()+interval '7 days');
  end if;

  -- 3 completed parcels provide a non-empty collection history screen.
  select id into v_parcel_collected1 from public.parcels
  where description='[CVPMS_TEST_SEED_V1] Completed collection fixture 01' limit 1;
  if v_parcel_collected1 is null then
    insert into public.parcels(
      unit_id,received_by,recipient_name,courier_name,tracking_reference,
      description,status,received_at,notified_at,collected_at,collected_by
    ) values (
      v_unit3,v_admin,'TEST RESIDENT - COLLECTION 01','TEST COURIER',
      'TEST-COL-001','[CVPMS_TEST_SEED_V1] Completed collection fixture 01',
      'collected',now()-interval '3 days',now()-interval '3 days',now()-interval '2 days',v_admin
    ) returning id into v_parcel_collected1;
  end if;

  select id into v_parcel_collected2 from public.parcels
  where description in (
    '[CVPMS_TEST_SEED_V1] Completed collection history fixture',
    '[CVPMS_TEST_SEED_V1] Completed collection fixture 02'
  ) order by received_at limit 1;
  if v_parcel_collected2 is null then
    insert into public.parcels(
      unit_id,received_by,recipient_name,courier_name,tracking_reference,
      description,status,received_at,notified_at,collected_at,collected_by
    ) values (
      v_unit4,v_admin,'TEST RESIDENT - COLLECTION 02','TEST COURIER',
      'TEST-COL-002','[CVPMS_TEST_SEED_V1] Completed collection fixture 02',
      'collected',now()-interval '2 days',now()-interval '2 days',now()-interval '1 day',v_admin
    ) returning id into v_parcel_collected2;
  end if;

  select id into v_parcel_collected3 from public.parcels
  where description='[CVPMS_TEST_SEED_V1] Completed collection fixture 03' limit 1;
  if v_parcel_collected3 is null then
    insert into public.parcels(
      unit_id,received_by,recipient_name,courier_name,tracking_reference,
      description,status,received_at,notified_at,collected_at,collected_by
    ) values (
      v_unit5,v_admin,'TEST RESIDENT - COLLECTION 03','TEST COURIER',
      'TEST-COL-003','[CVPMS_TEST_SEED_V1] Completed collection fixture 03',
      'collected',now()-interval '1 day',now()-interval '1 day',now()-interval '20 hours',v_admin
    ) returning id into v_parcel_collected3;
  end if;

  if not exists(select 1 from public.parcel_collections where parcel_id=v_parcel_collected1) then
    insert into public.parcel_collections(parcel_id,collected_by,verified_by,verified_at)
    values(v_parcel_collected1,v_admin,v_admin,now()-interval '2 days');
  end if;
  if not exists(select 1 from public.parcel_collections where parcel_id=v_parcel_collected2) then
    insert into public.parcel_collections(parcel_id,collected_by,verified_by,verified_at)
    values(v_parcel_collected2,v_admin,v_admin,now()-interval '1 day');
  end if;
  if not exists(select 1 from public.parcel_collections where parcel_id=v_parcel_collected3) then
    insert into public.parcel_collections(parcel_id,collected_by,verified_by,verified_at)
    values(v_parcel_collected3,v_admin,v_admin,now()-interval '20 hours');
  end if;

  -- 5 in-app notifications: two pending OTP parcels + three history entries.
  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  select p.id,v_admin,'parcel_received','TEST DATA - Parcel received',
    'TEST DATA ONLY: parcel fixture '||coalesce(p.tracking_reference,'')||'. [CVPMS_TEST_SEED_V1]'
  from public.parcels p
  where p.description like '[CVPMS_TEST_SEED_V1]%'
    and not exists(
      select 1 from public.parcel_notifications n
      where n.parcel_id=p.id
        and n.recipient_user_id=v_admin
        and n.message like '%[CVPMS_TEST_SEED_V1]%'
    );

  if not exists (
    select 1 from public.audit_logs
    where action='test_seeded' and entity_type='test_fixture' and entity_id='CVPMS_TEST_SEED_V1'
  ) then
    insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
    values(
      v_admin,'test_seeded','test_fixture','CVPMS_TEST_SEED_V1',
      jsonb_build_object(
        'test_only',true,
        'version',2,
        'unit_layout','3 blocks x 4 floors x 2 units = 24 units',
        'note','Development fixtures only; no fabricated Auth Resident or Guard accounts'
      )
    );
  end if;
end
$seed$;

commit;
