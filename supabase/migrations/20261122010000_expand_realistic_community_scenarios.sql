-- Enrich the existing Maple Residences sample community with believable operational records.
-- Only rows carrying the previous seed markers are rewritten; normal user-created records are untouched.
-- New records are linked only to the dedicated CVPMS sample accounts and their matching Units.
do $scenario_data$
declare
  v_guard uuid;
  v_alicia uuid;
  v_brandon uuid;
  v_chloe uuid;
  v_darren uuid;
  v_evelyn uuid;
  v_farid uuid;
  v_grace uuid;
  v_unit_a1 uuid;
  v_unit_a2 uuid;
  v_unit_b1 uuid;
  v_unit_b2 uuid;
  v_pre_harith uuid;
  v_pre_sofia uuid;
  v_pre_daniel uuid;
  v_pre_ravi uuid;
  v_parcel_darren uuid;
  v_parcel_alicia uuid;
  v_parcel_chloe uuid;
  v_parcel_evelyn uuid;
  v_parcel_farid uuid;
begin
  select id into v_guard from auth.users where lower(email)='guard@cvpms.test' limit 1;
  select id into v_alicia from auth.users where lower(email)='alicia.tan@cvpms.test' limit 1;
  select id into v_brandon from auth.users where lower(email)='brandon.lim@cvpms.test' limit 1;
  select id into v_chloe from auth.users where lower(email)='chloe.ng@cvpms.test' limit 1;
  select id into v_darren from auth.users where lower(email)='darren.wong@cvpms.test' limit 1;
  select id into v_evelyn from auth.users where lower(email)='evelyn.goh@cvpms.test' limit 1;
  select id into v_farid from auth.users where lower(email)='farid.aziz@cvpms.test' limit 1;
  select id into v_grace from auth.users where lower(email)='grace.chan@cvpms.test' limit 1;

  -- The hosted application may not yet have the full dedicated scenario account set.
  -- Never create identities or modify non-sample profiles as part of this data migration.
  if v_guard is null or v_alicia is null or v_brandon is null or v_chloe is null
     or v_darren is null or v_evelyn is null or v_farid is null or v_grace is null then
    return;
  end if;

  select id into v_unit_a1 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U1' limit 1;
  select id into v_unit_a2 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U2' limit 1;
  select id into v_unit_b1 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK B' and unit_number='F1-U1' limit 1;
  select id into v_unit_b2 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK B' and unit_number='F1-U2' limit 1;
  if v_unit_a1 is null or v_unit_a2 is null or v_unit_b1 is null or v_unit_b2 is null then
    return;
  end if;

  -- Replace older visitor sample placeholders with ordinary visitor details and correct creators.
  update public.visitor_pre_approvals
     set unit_id=v_unit_a1, created_by=v_alicia, visitor_name='Kevin Tan',
         visitor_phone='012-633-4810', visitor_vehicle_no='VCA 6018',
         expected_at=now()+interval '1 day', expires_at=now()+interval '2 days',
         status='approved', notes='Family dinner visit'
   where visitor_phone='010-000-0001' or visitor_name='TEST VISITOR - QR VALIDATION';

  update public.visitor_pre_approvals
     set unit_id=v_unit_a2, created_by=v_darren, visitor_name='Aiman Yusof',
         visitor_phone='012-633-4811', visitor_vehicle_no='VCP 7312',
         expected_at=now()+interval '2 days', expires_at=now()+interval '3 days',
         status='pending', notes='Weekend family gathering'
   where visitor_phone='010-000-0002' or visitor_name='TEST VISITOR - PENDING';

  update public.visitor_pre_approvals
     set unit_id=v_unit_b1, created_by=v_evelyn, visitor_name='Melissa Wong',
         visitor_phone='012-633-4812', visitor_vehicle_no='WXY 6310',
         expected_at=now()+interval '1 day', expires_at=now()+interval '2 days',
         status='approved', notes='Afternoon family visit'
   where visitor_phone='010-000-0005' or visitor_name='TEST VISITOR - QR VALIDATION 02';

  update public.visitor_pre_approvals
     set expected_at=now()+interval '3 hours', expires_at=now()+interval '2 days',
         status='approved', notes='Family dinner visit'
   where visitor_phone='012-620-4811' and visitor_name='Michael Chen';

  update public.visitor_pre_approvals
     set expected_at=now()+interval '1 day', expires_at=now()+interval '2 days',
         status='pending', notes='Friend visiting after work'
   where visitor_phone='012-621-4822' and visitor_name='Nur Aisyah';

  update public.visitor_pre_approvals
     set expected_at=now()-interval '3 days', expires_at=now()-interval '2 days',
         status='expired', notes='Consultation visit'
   where visitor_phone='012-622-4833' and visitor_name='Jonathan Lee';

  update public.visitor_passes vp
     set expires_at=pa.expires_at,
         used_at=coalesce(vr.checked_out_at,vp.used_at)
    from public.visitor_pre_approvals pa
    left join public.visitor_records vr on vr.preapproval_id=pa.id and vr.status='checked_out'
   where vp.preapproval_id=pa.id
     and (pa.visitor_phone in ('012-620-4811','012-633-4810','012-633-4812'));

  -- Replace the previous visitor gate placeholders with valid names, resident Units and Guard ownership.
  update public.visitor_records
     set unit_id=v_unit_a1, visitor_name='Siti Aminah', visitor_phone='012-636-4839',
         visitor_vehicle_no='VBF 2048', entry_method='walk_in', checked_in_by=v_guard,
         checked_in_at=now()-interval '3 days', checked_out_by=v_guard,
         checked_out_at=now()-interval '70 hours', status='checked_out', notes='Family lunch visit'
   where visitor_phone='010-000-0004' or visitor_name='TEST VISITOR - COMPLETED';

  update public.visitor_records
     set unit_id=v_unit_a2, visitor_name='Ravi Menon', visitor_phone='012-634-4837',
         visitor_vehicle_no='VBN 4820', entry_method='walk_in', checked_in_by=v_guard,
         checked_in_at=now()-interval '22 minutes', checked_out_by=null,
         checked_out_at=null, status='checked_in', notes='Food delivery for a resident'
   where visitor_phone='010-000-0003' or visitor_name='TEST VISITOR - WALK IN';

  update public.visitor_records
     set unit_id=v_unit_b1, visitor_name='Marcus Wong', visitor_phone='012-635-4838',
         visitor_vehicle_no='WYD 7318', entry_method='walk_in', checked_in_by=v_guard,
         checked_in_at=now()-interval '37 minutes', checked_out_by=null,
         checked_out_at=null, status='checked_in', notes='Afternoon meeting with resident'
   where visitor_phone='010-000-0006' or visitor_name='TEST VISITOR - WALK IN 02';

  update public.visitor_records
     set checked_in_at=now()-interval '18 minutes', checked_out_by=null,
         checked_out_at=null, status='checked_in', notes='Food delivery for a resident'
   where visitor_phone='012-630-4901' and visitor_name='Priya Nair';

  update public.visitor_records
     set notes='Family dinner visit', checked_in_by=v_guard, checked_out_by=v_guard
   where visitor_phone='012-620-4811' and visitor_name='Michael Chen' and entry_method='qr';

  -- Add a few more visitor request states without inserting duplicate rows on re-run.
  select id into v_pre_harith from public.visitor_pre_approvals
   where visitor_name='Harith Zainal' and visitor_phone='012-631-4834' and unit_id=v_unit_a1 and created_by=v_alicia limit 1;
  if v_pre_harith is null then
    insert into public.visitor_pre_approvals(unit_id,created_by,visitor_name,visitor_phone,visitor_vehicle_no,expected_at,expires_at,status,notes)
    values(v_unit_a1,v_alicia,'Harith Zainal','012-631-4834','VCR 6198',now()+interval '1 day',now()+interval '2 days','approved','Family gathering')
    returning id into v_pre_harith;
  end if;
  insert into public.visitor_passes(preapproval_id,token_hash,expires_at)
  values(v_pre_harith,encode(extensions.digest('MAPLE-A1-HARITH-QR-20261122','sha256'),'hex'),now()+interval '2 days')
  on conflict(preapproval_id) do update set expires_at=excluded.expires_at,used_at=null;

  select id into v_pre_sofia from public.visitor_pre_approvals
   where visitor_name='Sofia Abdullah' and visitor_phone='012-632-4835' and unit_id=v_unit_b2 and created_by=v_grace limit 1;
  if v_pre_sofia is null then
    insert into public.visitor_pre_approvals(unit_id,created_by,visitor_name,visitor_phone,visitor_vehicle_no,expected_at,expires_at,status,notes)
    values(v_unit_b2,v_grace,'Sofia Abdullah','012-632-4835','WSC 2831',now()+interval '3 days',now()+interval '4 days','cancelled','Family visit postponed')
    returning id into v_pre_sofia;
  end if;

  select id into v_pre_daniel from public.visitor_pre_approvals
   where visitor_name='Daniel Chong' and visitor_phone='012-633-4836' and unit_id=v_unit_b1 and created_by=v_farid limit 1;
  if v_pre_daniel is null then
    insert into public.visitor_pre_approvals(unit_id,created_by,visitor_name,visitor_phone,visitor_vehicle_no,expected_at,expires_at,status,notes)
    values(v_unit_b1,v_farid,'Daniel Chong','012-633-4836','BKW 1927',now()+interval '4 days',now()+interval '5 days','rejected','Unconfirmed visit details')
    returning id into v_pre_daniel;
  end if;

  select id into v_pre_ravi from public.visitor_pre_approvals
   where visitor_name='Imran Malik' and visitor_phone='012-638-4841' and unit_id=v_unit_a2 and created_by=v_darren limit 1;
  if v_pre_ravi is null then
    insert into public.visitor_pre_approvals(unit_id,created_by,visitor_name,visitor_phone,visitor_vehicle_no,expected_at,expires_at,status,notes)
    values(v_unit_a2,v_darren,'Imran Malik','012-638-4841','WXC 1438',now()+interval '6 hours',now()+interval '1 day','pending','Dinner with friends')
    returning id into v_pre_ravi;
  end if;

  if not exists(select 1 from public.visitor_records where visitor_name='Adrian Yeo' and visitor_phone='012-637-4840' and unit_id=v_unit_b2) then
    insert into public.visitor_records(unit_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,checked_in_by,checked_in_at,checked_out_by,checked_out_at,status,notes)
    values(v_unit_b2,'Adrian Yeo','012-637-4840','VCE 5291','walk_in',v_guard,now()-interval '4 days',v_guard,now()-interval '94 hours','checked_out','Furniture delivery');
  end if;

  -- Reassign previous sample parcels to the Resident who owns each item.
  update public.parcels
     set unit_id=v_unit_a1, received_by=v_guard, recipient_name_snapshot='Chloe Ng',
         recipient_user_id=v_chloe, courier_name='Ninja Van', tracking_reference='NVMY4802917365',
         description='Replacement phone accessories', status='collected',
         received_at=now()-interval '8 days', notified_at=now()-interval '8 days'
   where tracking_reference='TEST-COL-001';

  update public.parcels
     set unit_id=v_unit_a2, received_by=v_guard, recipient_name_snapshot='Darren Wong',
         recipient_user_id=v_darren, courier_name='Shopee Xpress', tracking_reference='SPXMY6103948275',
         description='Household storage set', status='collected',
         received_at=now()-interval '10 days', notified_at=now()-interval '10 days'
   where tracking_reference='TEST-COL-002';

  update public.parcels
     set unit_id=v_unit_b1, received_by=v_guard, recipient_name_snapshot='Farid Aziz',
         recipient_user_id=v_farid, courier_name='Flash Express', tracking_reference='FXMY7204916385',
         description='Sportswear replacement', status='collected',
         received_at=now()-interval '9 days', notified_at=now()-interval '9 days'
   where tracking_reference='TEST-COL-003';

  update public.parcels
     set unit_id=v_unit_a1, received_by=v_guard, recipient_name_snapshot='Alicia Tan',
         recipient_user_id=v_alicia, courier_name='J&T Express', tracking_reference='JTMY5028193746',
         description='Kitchen water filter cartridge', status='notified',
         received_at=now()-interval '1 hour', notified_at=now()-interval '50 minutes'
   where tracking_reference='TEST-OTP-001';

  update public.parcels
     set unit_id=v_unit_a2, received_by=v_guard, recipient_name_snapshot='Darren Wong',
         recipient_user_id=v_darren, courier_name='Ninja Van', tracking_reference='NVMY6192837460',
         description='Office desk organiser', status='notified',
         received_at=now()-interval '2 hours', notified_at=now()-interval '110 minutes'
   where tracking_reference='TEST-OTP-002';

  update public.parcels
     set tracking_reference='JTMY8361940275', description='Replacement water filter cartridge',
         received_by=v_guard, status='notified',
         received_at=now()-interval '45 minutes', notified_at=now()-interval '40 minutes'
   where tracking_reference='JTDEMO260001';

  update public.parcels
     set tracking_reference='PLMY7205316849', description='Children''s reading books',
         received_by=v_guard, status='notified',
         received_at=now()-interval '2 hours', notified_at=now()-interval '110 minutes'
   where tracking_reference='PLDEMO260002';

  update public.parcels
     set tracking_reference='DHLMY6018724592', description='Express parcel awaiting recipient confirmation',
         received_by=v_guard, recipient_user_id=null, recipient_name_snapshot=null,
         status='received', notified_at=null
   where tracking_reference='DHDEMO260003';

  update public.parcels
     set tracking_reference='NVMY3817509264', description='Mobile phone accessories',
         received_by=v_guard, status='collected',
         received_at=now()-interval '3 days', notified_at=now()-interval '3 days'
   where tracking_reference='NVDEMO260004';

  update public.parcels
     set tracking_reference='FXMY9184206357', description='Sportswear return',
         received_by=v_guard, status='returned', notified_at=null
   where tracking_reference='FXDEMO260005';

  -- Every completed handover now records the actual Resident collector and the verifying Guard.
  update public.parcel_collections pc
     set collected_by=case p.tracking_reference
           when 'NVMY4802917365' then v_chloe
           when 'SPXMY6103948275' then v_darren
           when 'FXMY7204916385' then v_farid
           when 'NVMY3817509264' then v_chloe
           else pc.collected_by end,
         verified_by=v_guard,
         verified_at=case p.tracking_reference
           when 'NVMY4802917365' then now()-interval '7 days'
           when 'SPXMY6103948275' then now()-interval '9 days'
           when 'FXMY7204916385' then now()-interval '8 days'
           else coalesce(pc.verified_at,now()-interval '2 days') end
    from public.parcels p
   where pc.parcel_id=p.id
     and p.tracking_reference in ('NVMY4802917365','SPXMY6103948275','FXMY7204916385','NVMY3817509264');

  -- Add additional current parcel states using the existing Resident accounts.
  select id into v_parcel_darren from public.parcels where tracking_reference='SPXMY5602938174' limit 1;
  if v_parcel_darren is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at,notified_at)
    values(v_unit_a2,v_guard,'Darren Wong',v_darren,'Shopee Xpress','SPXMY5602938174','Ceramic dinner set','notified',now()-interval '4 hours',now()-interval '3 hours')
    returning id into v_parcel_darren;
  end if;

  select id into v_parcel_alicia from public.parcels where tracking_reference='NVMY4902817365' limit 1;
  if v_parcel_alicia is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at,notified_at)
    values(v_unit_a1,v_guard,'Alicia Tan',v_alicia,'Ninja Van','NVMY4902817365','Laptop charger and USB hub','notified',now()-interval '6 hours',now()-interval '5 hours')
    returning id into v_parcel_alicia;
  end if;

  select id into v_parcel_chloe from public.parcels where tracking_reference='NVMY7620318495' limit 1;
  if v_parcel_chloe is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at,notified_at)
    values(v_unit_a1,v_guard,'Chloe Ng',v_chloe,'Ninja Van','NVMY7620318495','Mobile phone case','collected',now()-interval '8 days',now()-interval '8 days')
    returning id into v_parcel_chloe;
  end if;
  insert into public.parcel_collections(parcel_id,collected_by,verified_by,verified_at)
  values(v_parcel_chloe,v_chloe,v_guard,now()-interval '7 days')
  on conflict(parcel_id) do update set collected_by=excluded.collected_by,verified_by=excluded.verified_by,verified_at=excluded.verified_at;

  select id into v_parcel_evelyn from public.parcels where tracking_reference='PLMY8361920475' limit 1;
  if v_parcel_evelyn is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at,notified_at)
    values(v_unit_b1,v_guard,'Evelyn Goh',v_evelyn,'Pos Laju','PLMY8361920475','University textbooks','notified',now()-interval '1 day',now()-interval '22 hours')
    returning id into v_parcel_evelyn;
  end if;

  select id into v_parcel_farid from public.parcels where tracking_reference='FXMY3157284906' limit 1;
  if v_parcel_farid is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at)
    values(v_unit_b1,v_guard,'Farid Aziz',v_farid,'Flash Express','FXMY3157284906','Running shoes return','returned',now()-interval '6 days')
    returning id into v_parcel_farid;
  end if;

  if not exists(select 1 from public.parcels where tracking_reference='DHLMY7319052846') then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at)
    values(v_unit_b2,v_guard,null,null,'DHL eCommerce','DHLMY7319052846','Small household appliance awaiting recipient confirmation','received',now()-interval '28 minutes');
  end if;

  insert into public.parcel_collections(parcel_id,collected_by,verified_by,verified_at)
  select v_parcel_chloe,v_chloe,v_guard,now()-interval '7 days'
  where not exists(select 1 from public.parcel_collections where parcel_id=v_parcel_chloe);

  -- Retain a revocation history while the current Alicia-to-Brandon share remains active.
  insert into public.parcel_shares(parcel_id,owner_user_id_snapshot,shared_with_user_id,revoked_at)
  select v_parcel_evelyn,v_evelyn,v_farid,now()-interval '1 day'
  where v_parcel_evelyn is not null
    and not exists(select 1 from public.parcel_shares where parcel_id=v_parcel_evelyn and owner_user_id_snapshot=v_evelyn and shared_with_user_id=v_farid);

  -- Correct the previous internal notification labels and their recipient links.
  update public.parcel_notifications n
     set recipient_user_id=case when n.notification_type='parcel_shared' then n.recipient_user_id else p.recipient_user_id end,
         notification_type=case when n.notification_type='parcel_shared' then 'parcel_shared' else 'parcel_received' end,
         title=case when n.notification_type='parcel_shared' then 'Parcel shared with you' else 'Parcel received' end,
         message=case when n.notification_type='parcel_shared'
           then 'A household member shared this parcel with you. Open CVPMS to view your collection access.'
           else 'Your parcel is ready for collection at the management office.' end,
         read_at=case when p.status='collected' and n.notification_type<>'parcel_shared'
                      then coalesce(n.read_at,p.received_at) else n.read_at end
    from public.parcels p
   where n.parcel_id=p.id
     and p.recipient_user_id is not null
     and (n.title ilike '%test%' or n.message ilike '%test%' or n.message ilike '%CVPMS_%' or n.message ilike '%DEMO%');

  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  select p.id,p.recipient_user_id,'parcel_received','Parcel received','Your parcel from the courier is ready for collection at the management office.'
    from public.parcels p
   where p.tracking_reference in ('SPXMY5602938174','NVMY4902817365','PLMY8361920475')
     and p.recipient_user_id is not null
     and not exists(select 1 from public.parcel_notifications n where n.parcel_id=p.id and n.recipient_user_id=p.recipient_user_id and n.notification_type='parcel_received');

  insert into public.parcel_shares(parcel_id,owner_user_id_snapshot,shared_with_user_id,revoked_at)
  select v_parcel_alicia,v_alicia,v_brandon,null
  where v_parcel_alicia is not null
    and not exists(select 1 from public.parcel_shares where parcel_id=v_parcel_alicia and owner_user_id_snapshot=v_alicia and shared_with_user_id=v_brandon and revoked_at is null);

  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  select v_parcel_alicia,v_brandon,'parcel_shared','Parcel shared with you','Alicia Tan shared a parcel with you. Open CVPMS to view your collection access.'
  where v_parcel_alicia is not null
    and not exists(select 1 from public.parcel_notifications where parcel_id=v_parcel_alicia and recipient_user_id=v_brandon and notification_type='parcel_shared');

  -- Operational history for the Admin activity view.
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  select v_guard,'community_gate_activity_reviewed','community_activity','MAPLE-RESIDENCES-GATE',
         jsonb_build_object('visitor_records_reviewed',true,'guard',true)
  where not exists(select 1 from public.audit_logs where action='community_gate_activity_reviewed' and entity_id='MAPLE-RESIDENCES-GATE');

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  select v_guard,'parcel_register_activity_reviewed','community_activity','MAPLE-RESIDENCES-PARCELS',
         jsonb_build_object('parcel_records_reviewed',true,'collection_history_reviewed',true)
  where not exists(select 1 from public.audit_logs where action='parcel_register_activity_reviewed' and entity_id='MAPLE-RESIDENCES-PARCELS');
end
$scenario_data$;

notify pgrst, 'reload schema';
