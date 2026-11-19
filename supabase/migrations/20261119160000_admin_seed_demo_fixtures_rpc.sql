-- Admin-only hosted demo data seeding entry point.
-- Auth identities are provisioned through the Edge Function Auth Admin API.
-- This RPC seeds/reconciles related CVPMS business records; it never deletes user history.

create or replace function public.admin_seed_demo_fixture_data(p_actor_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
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
  if p_actor_id is null or not exists (
    select 1 from public.profiles p
    where p.id = p_actor_id
      and p.app_role = 'admin'::public.app_role
      and p.account_status = 'active'::public.account_status
  ) then
    raise exception 'admin_required';
  end if;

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
        v_key := left(encode(extensions.digest('CVPMS-DEMO-UNIT:' || v_block || ':' || v_floor::text || ':' || v_unit_no::text, 'sha256'), 'hex'), 32);
        insert into app_private.registration_access_keys(unit_id,key_hash,key_value,label,is_active)
        select u.id,extensions.crypt(v_key,extensions.gen_salt('bf')),v_key,
               'CVPMS DEMO - '||u.block_name||' / '||u.floor_label||' / '||u.unit_number,true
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
  select id into v_pre_approved from public.visitor_pre_approvals where notes='[CVPMS_DEMO_SEED_V2] Approved QR pass for Alicia Tan' limit 1;
  if v_pre_approved is null then
    insert into public.visitor_pre_approvals(unit_id,created_by,visitor_name,visitor_phone,visitor_vehicle_no,expected_at,expires_at,status,notes)
    values(v_unit_a1,v_alicia,'Michael Chen','012-620-4811','VBS 2486',now()+interval '2 hours',now()+interval '1 day','approved',
      '[CVPMS_DEMO_SEED_V2] Approved QR pass for Alicia Tan') returning id into v_pre_approved;
  end if;
  if not exists(select 1 from public.visitor_passes where preapproval_id=v_pre_approved) then
    insert into public.visitor_passes(preapproval_id,token_hash,expires_at)
    values(v_pre_approved,encode(extensions.digest('CVPMS-DEMO-QR-ALICIA-2026','sha256'),'hex'),now()+interval '1 day');
  end if;

  select id into v_pre_pending from public.visitor_pre_approvals where notes='[CVPMS_DEMO_SEED_V2] Pending visitor request' limit 1;
  if v_pre_pending is null then
    insert into public.visitor_pre_approvals(unit_id,created_by,visitor_name,visitor_phone,visitor_vehicle_no,expected_at,expires_at,status,notes)
    values(v_unit_a1,v_brandon,'Nur Aisyah','012-621-4822','VCP 7310',now()+interval '1 day',now()+interval '2 days','pending',
      '[CVPMS_DEMO_SEED_V2] Pending visitor request') returning id into v_pre_pending;
  end if;

  select id into v_pre_expired from public.visitor_pre_approvals where notes='[CVPMS_DEMO_SEED_V2] Expired visitor request' limit 1;
  if v_pre_expired is null then
    insert into public.visitor_pre_approvals(unit_id,created_by,visitor_name,visitor_phone,visitor_vehicle_no,expected_at,expires_at,status,notes)
    values(v_unit_b1,v_evelyn,'Jonathan Lee','012-622-4833','WXY 1902',now()-interval '3 days',now()-interval '2 days','expired',
      '[CVPMS_DEMO_SEED_V2] Expired visitor request') returning id into v_pre_expired;
  end if;

  -- Gate activity: an active walk-in visitor and a completed QR visit.
  select id into v_visitor_checked_in from public.visitor_records where notes='[CVPMS_DEMO_SEED_V2] Active walk-in gate record' limit 1;
  if v_visitor_checked_in is null then
    insert into public.visitor_records(unit_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,checked_in_by,checked_in_at,status,notes)
    values(v_unit_a2,'Priya Nair','012-630-4901','WXY 5271','walk_in',v_guard,now()-interval '18 minutes','checked_in',
      '[CVPMS_DEMO_SEED_V2] Active walk-in gate record') returning id into v_visitor_checked_in;
  end if;
  select id into v_visitor_checked_out from public.visitor_records where notes='[CVPMS_DEMO_SEED_V2] Completed QR gate record' limit 1;
  if v_visitor_checked_out is null then
    insert into public.visitor_records(preapproval_id,unit_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,checked_in_by,checked_in_at,checked_out_by,checked_out_at,status,notes)
    values(v_pre_approved,v_unit_a1,'Michael Chen','012-620-4811','VBS 2486','qr',v_guard,now()-interval '1 day',v_guard,now()-interval '23 hours','checked_out',
      '[CVPMS_DEMO_SEED_V2] Completed QR gate record') returning id into v_visitor_checked_out;
  end if;

  -- Parcel currently assigned to Alicia. Brandon has a separate active share and OTP.
  select id into v_parcel_owner from public.parcels where description='[CVPMS_DEMO_SEED_V2] Alicia owner parcel with Brandon delegate' limit 1;
  if v_parcel_owner is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at,notified_at)
    values(v_unit_a1,v_guard,'Alicia Tan',v_alicia,'J&T Express','JTDEMO260001','[CVPMS_DEMO_SEED_V2] Alicia owner parcel with Brandon delegate',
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
  select id into v_parcel_evelyn from public.parcels where description='[CVPMS_DEMO_SEED_V2] Evelyn private parcel' limit 1;
  if v_parcel_evelyn is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at,notified_at)
    values(v_unit_b1,v_guard,'Evelyn Goh',v_evelyn,'Pos Laju','PLDEMO260002','[CVPMS_DEMO_SEED_V2] Evelyn private parcel',
      'notified',now()-interval '2 hours',now()-interval '110 minutes') returning id into v_parcel_evelyn;
  end if;
  insert into public.parcel_collection_credentials(parcel_id,authorized_user_id,otp_hash,expires_at)
  values(v_parcel_evelyn,v_evelyn,extensions.crypt('654321',extensions.gen_salt('bf')),now()+interval '1 day')
  on conflict(parcel_id,authorized_user_id) do update
    set otp_hash=excluded.otp_hash,expires_at=excluded.expires_at,failed_attempts=0,locked_until=null,used_at=null,revoked_at=null;

  -- Unassigned parcel stays visible to staff only; deliberately no Resident notification or OTP.
  select id into v_parcel_unassigned from public.parcels where description='[CVPMS_DEMO_SEED_V2] Staff-only unassigned parcel' limit 1;
  if v_parcel_unassigned is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at)
    values(v_unit_a2,v_guard,null,null,'DHL eCommerce','DHDEMO260003','[CVPMS_DEMO_SEED_V2] Staff-only unassigned parcel',
      'received',now()-interval '12 minutes') returning id into v_parcel_unassigned;
  end if;

  -- Completed history records the actual Resident collector and Guard verifier separately.
  select id into v_parcel_collected from public.parcels where description='[CVPMS_DEMO_SEED_V2] Completed collection by Chloe Ng' limit 1;
  if v_parcel_collected is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at,notified_at)
    values(v_unit_a1,v_guard,'Chloe Ng',v_chloe,'Ninja Van','NVDEMO260004','[CVPMS_DEMO_SEED_V2] Completed collection by Chloe Ng',
      'collected',now()-interval '3 days',now()-interval '3 days') returning id into v_parcel_collected;
  end if;
  insert into public.parcel_collections(parcel_id,collected_by,verified_by,verified_at)
  values(v_parcel_collected,v_chloe,v_guard,now()-interval '2 days')
  on conflict(parcel_id) do update set collected_by=excluded.collected_by,verified_by=excluded.verified_by,verified_at=excluded.verified_at;

  -- Returned parcel provides a terminal status example without an active OTP.
  select id into v_parcel_returned from public.parcels where description='[CVPMS_DEMO_SEED_V2] Returned parcel history' limit 1;
  if v_parcel_returned is null then
    insert into public.parcels(unit_id,received_by,recipient_name_snapshot,recipient_user_id,courier_name,tracking_reference,description,status,received_at)
    values(v_unit_b1,v_guard,'Farid Aziz',v_farid,'Flash Express','FXDEMO260005','[CVPMS_DEMO_SEED_V2] Returned parcel history',
      'returned',now()-interval '5 days') returning id into v_parcel_returned;
  end if;

  -- Private inbox: Owner Alicia, Delegate Brandon and Owner Evelyn receive only their own entries.
  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  select v_parcel_owner,v_alicia,'parcel_received','Parcel received','A parcel has arrived for you. Open CVPMS to view your personal collection details. [CVPMS_DEMO_SEED_V2]'
  where not exists(select 1 from public.parcel_notifications where parcel_id=v_parcel_owner and recipient_user_id=v_alicia and message like '%[CVPMS_DEMO_SEED_V2]%');
  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  select v_parcel_owner,v_brandon,'parcel_shared','Parcel shared with you','A household member shared a parcel with you. Generate your own collection OTP in CVPMS. [CVPMS_DEMO_SEED_V2]'
  where not exists(select 1 from public.parcel_notifications where parcel_id=v_parcel_owner and recipient_user_id=v_brandon and message like '%[CVPMS_DEMO_SEED_V2]%');
  insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
  select v_parcel_evelyn,v_evelyn,'parcel_received','Parcel received','A parcel has arrived for you. Open CVPMS to view your personal collection details. [CVPMS_DEMO_SEED_V2]'
  where not exists(select 1 from public.parcel_notifications where parcel_id=v_parcel_evelyn and recipient_user_id=v_evelyn and message like '%[CVPMS_DEMO_SEED_V2]%');

  -- A small, useful audit trail for the Admin dashboard.
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  select p_actor_id,'demo_data_seeded','development_fixture','CVPMS_DEMO_SEED_V2',
    jsonb_build_object('units',24,'residents',7,'guard_accounts',1,'visitor_flows',3,'parcel_flows',5,'test_only',true)
  where not exists(select 1 from public.audit_logs where action='demo_data_seeded' and entity_id='CVPMS_DEMO_SEED_V2');

  return jsonb_build_object(
    'admin_accounts', 1,
    'guard_accounts', 1,
    'active_resident_accounts', 7,
    'residential_units', 24,
    'visitor_scenarios', 3,
    'parcel_scenarios', 5,
    'idempotent', true
  );
end;
$function$;

revoke all on function public.admin_seed_demo_fixture_data(uuid) from public, anon, authenticated;
grant execute on function public.admin_seed_demo_fixture_data(uuid) to service_role;
