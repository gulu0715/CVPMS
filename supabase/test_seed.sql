-- CVPMS realistic hosted/local demo fixtures (V3).
-- Auth identities are created through the Supabase Auth Admin API by seed_demo_data.sh.
-- This SQL seeds linked community business records and is safe to re-run using stable natural keys.
-- It intentionally does not delete existing user or historical application data.

begin;

-- Rename the earlier empty placeholder directory in place instead of creating a second set of Units.
update public.residential_units
set block_name = case block_name
  when 'TEST-BLOCK-A' then 'MAPLE RESIDENCES - BLOCK A'
  when 'TEST-BLOCK-B' then 'MAPLE RESIDENCES - BLOCK B'
  when 'TEST-BLOCK-C' then 'MAPLE RESIDENCES - BLOCK C'
  else block_name
end
where block_name in ('TEST-BLOCK-A','TEST-BLOCK-B','TEST-BLOCK-C');

do $seed$
declare
  v_admin uuid;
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
  v_unit_a3 uuid;
  v_unit_b1 uuid;
  v_unit_b2 uuid;
  v_unit_c1 uuid;
  v_pre_approved uuid;
  v_pre_pending uuid;
  v_pre_expired uuid;
  v_parcel_owner uuid;
  v_parcel_evelyn uuid;
  v_parcel_unassigned uuid;
  v_parcel_collected uuid;
  v_parcel_returned uuid;
  v_visitor_checked_in uuid;
  v_visitor_checked_out uuid;
  v_key text;
  v_block text;
  v_floor integer;
  v_unit_no integer;
begin
  -- Resolve Auth users created through the Supabase Admin Auth API.
  select id into v_admin from auth.users where lower(email)='admin@cvpms.test' limit 1;
  select id into v_guard from auth.users where lower(email)='guard@cvpms.test' limit 1;
  select id into v_alicia from auth.users where lower(email)='alicia.tan@cvpms.test' limit 1;
  select id into v_brandon from auth.users where lower(email)='brandon.lim@cvpms.test' limit 1;
  select id into v_chloe from auth.users where lower(email)='chloe.ng@cvpms.test' limit 1;
  select id into v_darren from auth.users where lower(email)='darren.wong@cvpms.test' limit 1;
  select id into v_evelyn from auth.users where lower(email)='evelyn.goh@cvpms.test' limit 1;
  select id into v_farid from auth.users where lower(email)='farid.aziz@cvpms.test' limit 1;
  select id into v_grace from auth.users where lower(email)='grace.chan@cvpms.test' limit 1;

  if v_admin is null or v_guard is null or v_alicia is null or v_brandon is null or v_chloe is null
     or v_darren is null or v_evelyn is null or v_farid is null or v_grace is null then
    raise exception 'Run supabase/seed_demo_data.sh first to create all nine demo Auth users.';
  end if;

  -- Give the Auth identities their correct application roles and realistic profiles.
  update public.profiles set full_name='Carmen Lee', phone='012-555-0100', app_role='admin', account_status='active' where id=v_admin;
  update public.profiles set full_name='Daniel Rahman', phone='012-555-0101', app_role='guard', account_status='active' where id=v_guard;
  update public.profiles set full_name='Alicia Tan', phone='012-555-0111', app_role='resident', account_status='active' where id=v_alicia;
  update public.profiles set full_name='Brandon Lim', phone='012-555-0112', app_role='resident', account_status='active' where id=v_brandon;
  update public.profiles set full_name='Chloe Ng', phone='012-555-0113', app_role='resident', account_status='active' where id=v_chloe;
  update public.profiles set full_name='Darren Wong', phone='012-555-0114', app_role='resident', account_status='active' where id=v_darren;
  update public.profiles set full_name='Evelyn Goh', phone='012-555-0115', app_role='resident', account_status='active' where id=v_evelyn;
  update public.profiles set full_name='Farid Aziz', phone='012-555-0116', app_role='resident', account_status='active' where id=v_farid;
  update public.profiles set full_name='Grace Chan', phone='012-555-0117', app_role='resident', account_status='active' where id=v_grace;

  -- Seed a complete 3-block x 4-floor x 2-unit residential directory.
  for v_floor in 1..4 loop
    for v_unit_no in 1..2 loop
      foreach v_block in array array['MAPLE RESIDENCES - BLOCK A','MAPLE RESIDENCES - BLOCK B','MAPLE RESIDENCES - BLOCK C'] loop
        insert into public.residential_units(block_name,unit_number,floor_label,is_active)
        values(v_block,format('F%s-U%s',v_floor,v_unit_no),format('Floor %s',v_floor),true)
        on conflict(block_name,unit_number) do update
          set floor_label=excluded.floor_label,is_active=true;
      end loop;
    end loop;
  end loop;

  select id into v_unit_a1 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U1';
  select id into v_unit_a2 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U2';
  select id into v_unit_a3 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F2-U1';
  select id into v_unit_b1 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK B' and unit_number='F1-U1';
  select id into v_unit_b2 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK B' and unit_number='F1-U2';
  select id into v_unit_c1 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK C' and unit_number='F1-U1';

  -- Equal independent Resident accounts; no Primary/Member hierarchy is used.
  insert into public.unit_memberships(unit_id,user_id,membership_role,is_active)
  values
    (v_unit_a1,v_alicia,'member',true),
    (v_unit_a1,v_brandon,'member',true),
    (v_unit_a1,v_chloe,'member',true),
    (v_unit_a2,v_darren,'member',true),
    (v_unit_b1,v_evelyn,'member',true),
    (v_unit_b1,v_farid,'member',true),
    (v_unit_b2,v_grace,'member',true)
  on conflict(unit_id,user_id) do update
    set membership_role='member',is_active=excluded.is_active;

  -- Generate deterministic, validator-compatible 32-character lowercase hexadecimal keys for repeatable demo logins.
  -- Revoke legacy active keys that have no revealable value, then create a displayable private value + bcrypt verifier.
  update app_private.registration_access_keys
     set is_active = false
   where is_active and key_value is null;

  for v_floor in 1..4 loop
    for v_unit_no in 1..2 loop
      foreach v_block in array array['A','B','C'] loop
        v_key := left(encode(extensions.digest('MAPLE-UNIT:' || v_block || ':' || v_floor::text || ':' || v_unit_no::text, 'sha256'), 'hex'), 32);
        insert into app_private.registration_access_keys(unit_id,key_hash,key_value,label,is_active)
        select u.id,extensions.crypt(v_key,extensions.gen_salt('bf')),v_key,
               u.block_name||' / '||u.floor_label||' / '||u.unit_number,true
        from public.residential_units u
        where u.block_name='MAPLE RESIDENCES - BLOCK '||v_block
          and u.unit_number=format('F%s-U%s',v_floor,v_unit_no)
          and not exists (
            select 1 from app_private.registration_access_keys active_key
            where active_key.unit_id=u.id and active_key.is_active and active_key.key_value is not null
          );
      end loop;
    end loop;
  end loop;

  -- Visitor pre-approval lifecycle examples (approved, pending and expired).
  select id into v_pre_approved from public.visitor_pre_approvals where visitor_name='Michael Chen' and visitor_phone='012-620-4811' and unit_id=v_unit_a1 and created_by=v_alicia limit 1;
  if v_pre_approved is null then
    insert into public.visitor_pre_approvals(unit_id,created_by,visitor_name,visitor_phone,visitor_vehicle_no,expected_at,expires_at,status,notes)
    values(v_unit_a1,v_alicia,'Michael Chen','012-620-4811','VBS 2486',now()+interval '2 hours',now()+interval '1 day','approved',
      'Family dinner visit') returning id into v_pre_approved;
  end if;
  if not exists(select 1 from public.visitor_passes where preapproval_id=v_pre_approved) then
    insert into public.visitor_passes(preapproval_id,token_hash,expires_at)
    values(v_pre_approved,encode(extensions.digest('MAPLE-A1-MICHAEL-QR-20261122','sha256'),'hex'),now()+interval '1 day');
  end if;

  select id into v_pre_pending from public.visitor_pre_approvals where visitor_name='Nur Aisyah' and visitor_phone='012-621-4822' and unit_id=v_unit_a1 and created_by=v_brandon limit 1;
  if v_pre_pending is null then
    insert into public.visitor_pre_approvals(unit_id,created_by,visitor_name,visitor_phone,visitor_vehicle_no,expected_at,expires_at,status,notes)
    values(v_unit_a1,v_brandon,'Nur Aisyah','012-621-4822','VCP 7310',now()+interval '1 day',now()+interval '2 days','pending',
      'Friend visiting after work') returning id into v_pre_pending;
  end if;

  select id into v_pre_expired from public.visitor_pre_approvals where visitor_name='Jonathan Lee' and visitor_phone='012-622-4833' and unit_id=v_unit_b1 and created_by=v_evelyn limit 1;
  if v_pre_expired is null then
    insert into public.visitor_pre_approvals(unit_id,created_by,visitor_name,visitor_phone,visitor_vehicle_no,expected_at,expires_at,status,notes)
    values(v_unit_b1,v_evelyn,'Jonathan Lee','012-622-4833','WXY 1902',now()-interval '3 days',now()-interval '2 days','expired',
      'Consultation visit') returning id into v_pre_expired;
  end if;

  -- Gate activity: an active walk-in visitor and a completed QR visit.
  select id into v_visitor_checked_in from public.visitor_records where visitor_name='Priya Nair' and visitor_phone='012-630-4901' and unit_id=v_unit_a2 limit 1;
  if v_visitor_checked_in is null then
    insert into public.visitor_records(unit_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,checked_in_by,checked_in_at,status,notes)
    values(v_unit_a2,'Priya Nair','012-630-4901','WXY 5271','walk_in',v_guard,now()-interval '18 minutes','checked_in',
      'Food delivery for a resident') returning id into v_visitor_checked_in;
  end if;
  select id into v_visitor_checked_out from public.visitor_records where visitor_name='Michael Chen' and visitor_phone='012-620-4811' and unit_id=v_unit_a1 and entry_method='qr' limit 1;
  if v_visitor_checked_out is null then
    insert into public.visitor_records(preapproval_id,unit_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,checked_in_by,checked_in_at,checked_out_by,checked_out_at,status,notes)
    values(v_pre_approved,v_unit_a1,'Michael Chen','012-620-4811','VBS 2486','qr',v_guard,now()-interval '1 day',v_guard,now()-interval '23 hours','checked_out',
      'Family dinner visit') returning id into v_visitor_checked_out;
  end if;

  -- Parcel currently assigned to Alicia. Brandon has a separate active share and OTP.
  select id into v_parcel_owner from public.parcels where tracking_reference='JTMY8361940275' limit 1;
  if v_parcel_owner is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at,notified_at)
    values(v_unit_a1,v_guard,'Alicia Tan',v_alicia,'J&T Express','JTMY8361940275','Replacement water filter cartridge',
      'notified',now()-interval '45 minutes',now()-interval '40 minutes') returning id into v_parcel_owner;
  end if;
  insert into public.parcel_shares(parcel_id,owner_user_id_snapshot,shared_with_user_id,revoked_at)
  values(v_parcel_owner,v_alicia,v_brandon,null)
  on conflict(parcel_id,shared_with_user_id) where revoked_at is null do nothing;
  insert into public.parcel_collection_credentials(parcel_id,authorized_user_id,otp_hash,expires_at)
  values
    (v_parcel_owner,v_alicia,extensions.crypt('246810',extensions.gen_salt('bf')),now()+interval '1 day'),
    (v_parcel_owner,v_brandon,extensions.crypt('135790',extensions.gen_salt('bf')),now()+interval '1 day')
  on conflict(parcel_id,authorized_user_id) do update
    set otp_hash=excluded.otp_hash,expires_at=excluded.expires_at,
        failed_attempts=0,locked_until=null,used_at=null,revoked_at=null;

  -- A second private parcel belonging only to Evelyn.
  select id into v_parcel_evelyn from public.parcels where tracking_reference='PLMY7205316849' limit 1;
  if v_parcel_evelyn is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at,notified_at)
    values(v_unit_b1,v_guard,'Evelyn Goh',v_evelyn,'Pos Laju','PLMY7205316849','Children''s reading books',
      'notified',now()-interval '2 hours',now()-interval '110 minutes') returning id into v_parcel_evelyn;
  end if;
  insert into public.parcel_collection_credentials(parcel_id,authorized_user_id,otp_hash,expires_at)
  values(v_parcel_evelyn,v_evelyn,extensions.crypt('654321',extensions.gen_salt('bf')),now()+interval '1 day')
  on conflict(parcel_id,authorized_user_id) do update
    set otp_hash=excluded.otp_hash,expires_at=excluded.expires_at,failed_attempts=0,locked_until=null,used_at=null,revoked_at=null;

  -- Unassigned parcel stays visible to staff only; deliberately no Resident notification or OTP.
  select id into v_parcel_unassigned from public.parcels where tracking_reference='DHLMY6018724592' limit 1;
  if v_parcel_unassigned is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at)
    values(v_unit_a2,v_guard,null,null,'DHL eCommerce','DHLMY6018724592','Express parcel awaiting recipient confirmation',
      'received',now()-interval '12 minutes') returning id into v_parcel_unassigned;
  end if;

  -- Completed history records the actual Resident collector and Guard verifier separately.
  select id into v_parcel_collected from public.parcels where tracking_reference='NVMY3817509264' limit 1;
  if v_parcel_collected is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at,notified_at)
    values(v_unit_a1,v_guard,'Chloe Ng',v_chloe,'Ninja Van','NVMY3817509264','Mobile phone accessories',
      'collected',now()-interval '3 days',now()-interval '3 days') returning id into v_parcel_collected;
  end if;
  insert into public.parcel_collections(parcel_id,collected_by,verified_by,verified_at)
  values(v_parcel_collected,v_chloe,v_guard,now()-interval '2 days')
  on conflict(parcel_id) do update set collected_by=excluded.collected_by,verified_by=excluded.verified_by,verified_at=excluded.verified_at;

  -- Returned parcel provides a terminal status example without an active OTP.
  select id into v_parcel_returned from public.parcels where tracking_reference='FXMY9184206357' limit 1;
  if v_parcel_returned is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at)
    values(v_unit_b1,v_guard,'Farid Aziz',v_farid,'Flash Express','FXMY9184206357','Sportswear return',
      'returned',now()-interval '5 days') returning id into v_parcel_returned;
  end if;

  -- Private inbox: Owner Alicia, Delegate Brandon and Owner Evelyn receive only their own entries.
  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  select v_parcel_owner,v_alicia,'parcel_received','Parcel received','Your parcel has been received by the management office. Open CVPMS to review your collection details.'
  where not exists(select 1 from public.parcel_notifications where parcel_id=v_parcel_owner and recipient_user_id=v_alicia and notification_type='parcel_received');
  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  select v_parcel_owner,v_brandon,'parcel_shared','Parcel shared with you','A household member shared this parcel with you. Open CVPMS to view your access and collection details.'
  where not exists(select 1 from public.parcel_notifications where parcel_id=v_parcel_owner and recipient_user_id=v_brandon and notification_type='parcel_shared');
  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  select v_parcel_evelyn,v_evelyn,'parcel_received','Parcel received','A parcel has arrived for you. Open CVPMS to view your personal collection details. '
  where not exists(select 1 from public.parcel_notifications where parcel_id=v_parcel_evelyn and recipient_user_id=v_evelyn and notification_type='parcel_received');

  -- A small, useful audit trail for the Admin dashboard.
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  select v_admin,'community_directory_reviewed','community_activity','MAPLE-RESIDENCES-OPERATIONS',
    jsonb_build_object('units_reviewed',24,'resident_accounts',7,'guard_accounts',1,'visitor_activity_reviewed',true,'parcel_activity_reviewed',true)
  where not exists(select 1 from public.audit_logs where action='community_directory_reviewed' and entity_id='MAPLE-RESIDENCES-OPERATIONS');
end
$seed$;


-- Additional day-to-day activity across the occupied Units.
do $scenarios$
declare
  v_admin uuid;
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
  v_parcel_grace uuid;
begin
  select id into v_admin from auth.users where lower(email)='admin@cvpms.test';
  select id into v_guard from auth.users where lower(email)='guard@cvpms.test';
  select id into v_alicia from auth.users where lower(email)='alicia.tan@cvpms.test';
  select id into v_brandon from auth.users where lower(email)='brandon.lim@cvpms.test';
  select id into v_chloe from auth.users where lower(email)='chloe.ng@cvpms.test';
  select id into v_darren from auth.users where lower(email)='darren.wong@cvpms.test';
  select id into v_evelyn from auth.users where lower(email)='evelyn.goh@cvpms.test';
  select id into v_farid from auth.users where lower(email)='farid.aziz@cvpms.test';
  select id into v_grace from auth.users where lower(email)='grace.chan@cvpms.test';
  select id into v_unit_a1 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U1';
  select id into v_unit_a2 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U2';
  select id into v_unit_b1 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK B' and unit_number='F1-U1';
  select id into v_unit_b2 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK B' and unit_number='F1-U2';

  -- Keep one vacant Unit unavailable while preserving its directory history.
  update public.residential_units
     set is_active=false
   where block_name='MAPLE RESIDENCES - BLOCK C' and unit_number='F4-U2';
  update app_private.registration_access_keys k
     set is_active=false,
         label=u.block_name||' / '||u.floor_label||' / '||u.unit_number
    from public.residential_units u
   where k.unit_id=u.id
     and u.block_name='MAPLE RESIDENCES - BLOCK C'
     and u.unit_number='F4-U2';


  -- Upcoming, cancelled, rejected and pending visitor requests.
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

  -- Gate log: active entries and completed visits, using QR and walk-in methods.
  if not exists(select 1 from public.visitor_records where visitor_name='Ravi Menon' and visitor_phone='012-634-4837' and unit_id=v_unit_a2) then
    insert into public.visitor_records(unit_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,checked_in_by,checked_in_at,status,notes)
    values(v_unit_a2,'Ravi Menon','012-634-4837','VBN 4820','walk_in',v_guard,now()-interval '22 minutes','checked_in','Food delivery for the second-floor apartment');
  end if;
  if not exists(select 1 from public.visitor_records where visitor_name='Marcus Wong' and visitor_phone='012-635-4838' and unit_id=v_unit_b1) then
    insert into public.visitor_records(unit_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,checked_in_by,checked_in_at,status,notes)
    values(v_unit_b1,'Marcus Wong','012-635-4838','WYD 7318','walk_in',v_guard,now()-interval '37 minutes','checked_in','Afternoon meeting with resident');
  end if;
  if not exists(select 1 from public.visitor_records where visitor_name='Harith Zainal' and visitor_phone='012-631-4834' and unit_id=v_unit_a1 and entry_method='qr') then
    insert into public.visitor_records(preapproval_id,unit_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,checked_in_by,checked_in_at,checked_out_by,checked_out_at,status,notes)
    values(v_pre_harith,v_unit_a1,'Harith Zainal','012-631-4834','VCR 6198','qr',v_guard,now()-interval '2 days',v_guard,now()-interval '46 hours','checked_out','Family gathering');
    update public.visitor_passes set used_at=now()-interval '46 hours' where preapproval_id=v_pre_harith;
  end if;
  if not exists(select 1 from public.visitor_records where visitor_name='Siti Aminah' and visitor_phone='012-636-4839' and unit_id=v_unit_b1) then
    insert into public.visitor_records(unit_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,checked_in_by,checked_in_at,checked_out_by,checked_out_at,status,notes)
    values(v_unit_b1,'Siti Aminah','012-636-4839','VBF 2048','walk_in',v_guard,now()-interval '3 days',v_guard,now()-interval '70 hours','checked_out','Family lunch visit');
  end if;
  if not exists(select 1 from public.visitor_records where visitor_name='Adrian Yeo' and visitor_phone='012-637-4840' and unit_id=v_unit_b2) then
    insert into public.visitor_records(unit_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,checked_in_by,checked_in_at,checked_out_by,checked_out_at,status,notes)
    values(v_unit_b2,'Adrian Yeo','012-637-4840','VCE 5291','walk_in',v_guard,now()-interval '4 days',v_guard,now()-interval '94 hours','checked_out','Furniture delivery');
  end if;

  -- Assigned parcels: pending collection, unread/read notifications, return and collection history.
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

  select id into v_parcel_grace from public.parcels where tracking_reference='JTMY8264175390' limit 1;
  if v_parcel_grace is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at,notified_at)
    values(v_unit_b2,v_guard,'Grace Chan',v_grace,'J&T Express','JTMY8264175390','Wireless keyboard and mouse','notified',now()-interval '3 hours',now()-interval '2 hours')
    returning id into v_parcel_grace;
  end if;

  -- Another unassigned parcel gives the Guard a separate owner-assignment path.
  if not exists(select 1 from public.parcels where tracking_reference='DHLMY7319052846') then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at)
    values(v_unit_b2,v_guard,null,null,'DHL eCommerce','DHLMY7319052846','Small household appliance awaiting recipient confirmation','received',now()-interval '28 minutes');
  end if;

  -- Explicit sharing: active Alicia/Brandon access and historical Evelyn/Farid revocation.
  insert into public.parcel_shares(parcel_id,owner_user_id_snapshot,shared_with_user_id,revoked_at)
  select v_parcel_evelyn,v_evelyn,v_farid,now()-interval '1 day'
  where not exists(select 1 from public.parcel_shares where parcel_id=v_parcel_evelyn and owner_user_id_snapshot=v_evelyn and shared_with_user_id=v_farid);

  -- Private notifications stay with the Owner or named Delegate only.
  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  select v_parcel_darren,v_darren,'parcel_received','Parcel received','Your parcel from Shopee Xpress is ready for collection at the management office.'
  where not exists(select 1 from public.parcel_notifications where parcel_id=v_parcel_darren and recipient_user_id=v_darren and notification_type='parcel_received');

  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  select v_parcel_alicia,v_alicia,'parcel_received','Parcel received','Your Ninja Van parcel is ready for collection at the management office.'
  where not exists(select 1 from public.parcel_notifications where parcel_id=v_parcel_alicia and recipient_user_id=v_alicia and notification_type='parcel_received');

  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message,read_at)
  select v_parcel_chloe,v_chloe,'parcel_received','Parcel received','Your parcel has been collected successfully.',now()-interval '7 days'
  where not exists(select 1 from public.parcel_notifications where parcel_id=v_parcel_chloe and recipient_user_id=v_chloe and notification_type='parcel_received');

  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  select v_parcel_evelyn,v_evelyn,'parcel_received','Parcel received','Your Pos Laju parcel is ready for collection at the management office.'
  where not exists(select 1 from public.parcel_notifications where parcel_id=v_parcel_evelyn and recipient_user_id=v_evelyn and notification_type='parcel_received');

  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  select v_parcel_grace,v_grace,'parcel_received','Parcel received','Your J&T Express parcel is ready for collection at the management office.'
  where not exists(select 1 from public.parcel_notifications where parcel_id=v_parcel_grace and recipient_user_id=v_grace and notification_type='parcel_received');

  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  select v_parcel_alicia,v_brandon,'parcel_shared','Parcel shared with you','Alicia Tan shared a parcel with you. Open CVPMS to view your collection access.'
  where not exists(select 1 from public.parcel_notifications where parcel_id=v_parcel_alicia and recipient_user_id=v_brandon and notification_type='parcel_shared');

  -- Useful operational history for the Admin activity view.
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  select v_guard,'parcel_received','parcel',v_parcel_darren::text,jsonb_build_object('courier','Shopee Xpress','unit','A / F1-U2')
  where not exists(select 1 from public.audit_logs where actor_id=v_guard and action='parcel_received' and entity_id=v_parcel_darren::text);
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  select v_guard,'visitor_checked_in','visitor_record','Ravi Menon',jsonb_build_object('entry_method','walk_in','unit','A / F1-U2')
  where not exists(select 1 from public.audit_logs where actor_id=v_guard and action='visitor_checked_in' and entity_id='Ravi Menon');
end
$scenarios$;

commit;
