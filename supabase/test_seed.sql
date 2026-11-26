-- CVPMS 23-entity realistic local fixtures (target-schema only).
-- Auth identities are created by seed_demo_data.sh before this script runs.
-- This file intentionally writes no legacy FK or flattened actor columns.

begin;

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
  v_admin_auth uuid;
  v_guard_auth uuid;
  v_alicia_auth uuid;
  v_brandon_auth uuid;
  v_chloe_auth uuid;
  v_darren_auth uuid;
  v_evelyn_auth uuid;
  v_farid_auth uuid;
  v_grace_auth uuid;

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
  v_unit_c1 uuid;
  v_key text;
  v_block text;
  v_floor integer;
  v_unit_no integer;

  v_pre_approved uuid;
  v_pre_pending uuid;
  v_pre_expired uuid;
  v_pre_harith uuid;
  v_pre_sofia uuid;
  v_pre_daniel uuid;
  v_pre_imran uuid;

  v_visitor_id uuid;
  v_parcel_id uuid;
  v_share_id uuid;
  v_collection_id uuid;
  v_parcel_owner uuid;
  v_parcel_evelyn uuid;
  v_parcel_unassigned uuid;
  v_parcel_collected uuid;
  v_parcel_returned uuid;
  v_parcel_darren uuid;
  v_parcel_alicia uuid;
  v_parcel_chloe uuid;
  v_parcel_grace uuid;
  v_parcel_grace_share uuid;
  v_parcel_evelyn_share uuid;
  v_parcel_unassigned_b2 uuid;
  v_item record;
begin
  -- Resolve the nine local Auth identities created by seed_demo_data.sh.
  select id into v_admin_auth from auth.users where lower(email)='admin@cvpms.test' limit 1;
  select id into v_guard_auth from auth.users where lower(email)='guard@cvpms.test' limit 1;
  select id into v_alicia_auth from auth.users where lower(email)='alicia.tan@cvpms.test' limit 1;
  select id into v_brandon_auth from auth.users where lower(email)='brandon.lim@cvpms.test' limit 1;
  select id into v_chloe_auth from auth.users where lower(email)='chloe.ng@cvpms.test' limit 1;
  select id into v_darren_auth from auth.users where lower(email)='darren.wong@cvpms.test' limit 1;
  select id into v_evelyn_auth from auth.users where lower(email)='evelyn.goh@cvpms.test' limit 1;
  select id into v_farid_auth from auth.users where lower(email)='farid.aziz@cvpms.test' limit 1;
  select id into v_grace_auth from auth.users where lower(email)='grace.chan@cvpms.test' limit 1;

  if v_admin_auth is null or v_guard_auth is null or v_alicia_auth is null
     or v_brandon_auth is null or v_chloe_auth is null or v_darren_auth is null
     or v_evelyn_auth is null or v_farid_auth is null or v_grace_auth is null then
    raise exception 'Run supabase/seed_demo_data.sh first to create all nine demo Auth users.';
  end if;

  update public.profiles set full_name='Carmen Lee', phone='012-555-0100', app_role='admin', account_status='active' where id=v_admin_auth;
  update public.profiles set full_name='Daniel Rahman', phone='012-555-0101', app_role='guard', account_status='active' where id=v_guard_auth;
  update public.profiles set full_name='Alicia Tan', phone='012-555-0111', app_role='resident', account_status='active' where id=v_alicia_auth;
  update public.profiles set full_name='Brandon Lim', phone='012-555-0112', app_role='resident', account_status='active' where id=v_brandon_auth;
  update public.profiles set full_name='Chloe Ng', phone='012-555-0113', app_role='resident', account_status='active' where id=v_chloe_auth;
  update public.profiles set full_name='Darren Wong', phone='012-555-0114', app_role='resident', account_status='active' where id=v_darren_auth;
  update public.profiles set full_name='Evelyn Goh', phone='012-555-0115', app_role='resident', account_status='active' where id=v_evelyn_auth;
  update public.profiles set full_name='Farid Aziz', phone='012-555-0116', app_role='resident', account_status='active' where id=v_farid_auth;
  update public.profiles set full_name='Grace Chan', phone='012-555-0117', app_role='resident', account_status='active' where id=v_grace_auth;

  select profiles_id into v_admin from public.profiles where id=v_admin_auth;
  select profiles_id into v_guard from public.profiles where id=v_guard_auth;
  select profiles_id into v_alicia from public.profiles where id=v_alicia_auth;
  select profiles_id into v_brandon from public.profiles where id=v_brandon_auth;
  select profiles_id into v_chloe from public.profiles where id=v_chloe_auth;
  select profiles_id into v_darren from public.profiles where id=v_darren_auth;
  select profiles_id into v_evelyn from public.profiles where id=v_evelyn_auth;
  select profiles_id into v_farid from public.profiles where id=v_farid_auth;
  select profiles_id into v_grace from public.profiles where id=v_grace_auth;

  -- A realistic 3-block x 4-floor x 2-unit directory.
  for v_floor in 1..4 loop
    for v_unit_no in 1..2 loop
      foreach v_block in array array[
        'MAPLE RESIDENCES - BLOCK A',
        'MAPLE RESIDENCES - BLOCK B',
        'MAPLE RESIDENCES - BLOCK C'
      ] loop
        insert into public.residential_units(block_name,unit_number,floor_label,is_active)
        values(v_block,format('F%s-U%s',v_floor,v_unit_no),format('Floor %s',v_floor),true)
        on conflict(block_name,unit_number) do update
          set floor_label=excluded.floor_label,is_active=true;
      end loop;
    end loop;
  end loop;

  select residential_units_id into v_unit_a1 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U1';
  select residential_units_id into v_unit_a2 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U2';
  select residential_units_id into v_unit_b1 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK B' and unit_number='F1-U1';
  select residential_units_id into v_unit_b2 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK B' and unit_number='F1-U2';
  select residential_units_id into v_unit_c1 from public.residential_units where block_name='MAPLE RESIDENCES - BLOCK C' and unit_number='F1-U1';

  -- Independent Resident accounts share Unit access without a primary/member role.
  insert into public.unit_memberships(residential_units_id,profiles_id,is_active)
  values
    (v_unit_a1,v_alicia,true),
    (v_unit_a1,v_brandon,true),
    (v_unit_a1,v_chloe,true),
    (v_unit_a2,v_darren,true),
    (v_unit_b1,v_evelyn,true),
    (v_unit_b1,v_farid,true),
    (v_unit_b2,v_grace,true)
  on conflict(residential_units_id,profiles_id) do update set is_active=excluded.is_active;

  -- Deterministic 32-character demo keys. One Unit is intentionally inactive and has no active key.
  update public.residential_units
     set is_active=false
   where block_name='MAPLE RESIDENCES - BLOCK C' and unit_number='F4-U2';

  update app_private.registration_access_keys k
     set is_active=false
    from public.residential_units u
   where k.residential_units_id=u.residential_units_id
     and u.block_name='MAPLE RESIDENCES - BLOCK C'
     and u.unit_number='F4-U2'
     and k.is_active;

  for v_floor in 1..4 loop
    for v_unit_no in 1..2 loop
      foreach v_block in array array['A','B','C'] loop
        v_key := left(encode(extensions.digest('MAPLE-UNIT:' || v_block || ':' || v_floor::text || ':' || v_unit_no::text, 'sha256'), 'hex'), 32);
        update app_private.registration_access_keys k
           set is_active=false
          from public.residential_units u
         where k.residential_units_id=u.residential_units_id
           and u.block_name='MAPLE RESIDENCES - BLOCK '||v_block
           and u.unit_number=format('F%s-U%s',v_floor,v_unit_no)
           and k.is_active and k.key_value is distinct from v_key;

        insert into app_private.registration_access_keys(
          residential_units_id,key_hash,key_value,label,is_active
        )
        select u.residential_units_id,extensions.crypt(v_key,extensions.gen_salt('bf')),v_key,
               u.block_name||' / '||u.floor_label||' / '||u.unit_number,true
        from public.residential_units u
        where u.block_name='MAPLE RESIDENCES - BLOCK '||v_block
          and u.unit_number=format('F%s-U%s',v_floor,v_unit_no)
          and u.is_active
          and not exists (
            select 1 from app_private.registration_access_keys active_key
            where active_key.residential_units_id=u.residential_units_id
              and active_key.is_active and active_key.key_value=v_key
          );
      end loop;
    end loop;
  end loop;

  -- Visitor pre-approval lifecycle: approved, pending, expired, cancelled and rejected.
  select visitor_pre_approvals_id into v_pre_approved
  from public.visitor_pre_approvals
  where visitor_name='Michael Chen' and visitor_phone='012-620-4811'
    and residential_units_id=v_unit_a1 and profiles_id=v_alicia
  limit 1;
  if v_pre_approved is null then
    insert into public.visitor_pre_approvals(
      residential_units_id,profiles_id,visitor_name,visitor_phone,visitor_vehicle_no,
      expected_at,expires_at,status,notes
    )
    values(v_unit_a1,v_alicia,'Michael Chen','012-620-4811','VBS 2486',
      now()+interval '2 hours',now()+interval '1 day','approved','Family dinner visit')
    returning visitor_pre_approvals_id into v_pre_approved;
  end if;
  insert into public.visitor_passes(visitor_pre_approvals_id,token_hash,expires_at)
  values(v_pre_approved,encode(extensions.digest('MAPLE-A1-MICHAEL-QR-20261122','sha256'),'hex'),now()+interval '1 day')
  on conflict(visitor_pre_approvals_id) do update set expires_at=excluded.expires_at,used_at=null;

  select visitor_pre_approvals_id into v_pre_pending
  from public.visitor_pre_approvals
  where visitor_name='Nur Aisyah' and visitor_phone='012-621-4822'
    and residential_units_id=v_unit_a1 and profiles_id=v_brandon
  limit 1;
  if v_pre_pending is null then
    insert into public.visitor_pre_approvals(
      residential_units_id,profiles_id,visitor_name,visitor_phone,visitor_vehicle_no,
      expected_at,expires_at,status,notes
    )
    values(v_unit_a1,v_brandon,'Nur Aisyah','012-621-4822','VCP 7310',
      now()+interval '1 day',now()+interval '2 days','pending','Friend visiting after work')
    returning visitor_pre_approvals_id into v_pre_pending;
  end if;

  select visitor_pre_approvals_id into v_pre_expired
  from public.visitor_pre_approvals
  where visitor_name='Jonathan Lee' and visitor_phone='012-622-4833'
    and residential_units_id=v_unit_b1 and profiles_id=v_evelyn
  limit 1;
  if v_pre_expired is null then
    insert into public.visitor_pre_approvals(
      residential_units_id,profiles_id,visitor_name,visitor_phone,visitor_vehicle_no,
      expected_at,expires_at,status,notes
    )
    values(v_unit_b1,v_evelyn,'Jonathan Lee','012-622-4833','WXY 1902',
      now()-interval '3 days',now()-interval '2 days','expired','Consultation visit')
    returning visitor_pre_approvals_id into v_pre_expired;
  end if;

  select visitor_pre_approvals_id into v_pre_harith
  from public.visitor_pre_approvals
  where visitor_name='Harith Zainal' and visitor_phone='012-631-4834'
    and residential_units_id=v_unit_a1 and profiles_id=v_alicia
  limit 1;
  if v_pre_harith is null then
    insert into public.visitor_pre_approvals(
      residential_units_id,profiles_id,visitor_name,visitor_phone,visitor_vehicle_no,
      expected_at,expires_at,status,notes
    )
    values(v_unit_a1,v_alicia,'Harith Zainal','012-631-4834','VCR 6198',
      now()+interval '1 day',now()+interval '2 days','approved','Family gathering')
    returning visitor_pre_approvals_id into v_pre_harith;
  end if;
  insert into public.visitor_passes(visitor_pre_approvals_id,token_hash,expires_at)
  values(v_pre_harith,encode(extensions.digest('MAPLE-A1-HARITH-QR-20261122','sha256'),'hex'),now()+interval '2 days')
  on conflict(visitor_pre_approvals_id) do update set expires_at=excluded.expires_at,used_at=null;

  select visitor_pre_approvals_id into v_pre_sofia
  from public.visitor_pre_approvals
  where visitor_name='Sofia Abdullah' and visitor_phone='012-632-4835'
    and residential_units_id=v_unit_b2 and profiles_id=v_grace
  limit 1;
  if v_pre_sofia is null then
    insert into public.visitor_pre_approvals(
      residential_units_id,profiles_id,visitor_name,visitor_phone,visitor_vehicle_no,
      expected_at,expires_at,status,notes
    )
    values(v_unit_b2,v_grace,'Sofia Abdullah','012-632-4835','WSC 2831',
      now()+interval '3 days',now()+interval '4 days','cancelled','Family visit postponed')
    returning visitor_pre_approvals_id into v_pre_sofia;
  end if;

  select visitor_pre_approvals_id into v_pre_daniel
  from public.visitor_pre_approvals
  where visitor_name='Daniel Chong' and visitor_phone='012-633-4836'
    and residential_units_id=v_unit_b1 and profiles_id=v_farid
  limit 1;
  if v_pre_daniel is null then
    insert into public.visitor_pre_approvals(
      residential_units_id,profiles_id,visitor_name,visitor_phone,visitor_vehicle_no,
      expected_at,expires_at,status,notes
    )
    values(v_unit_b1,v_farid,'Daniel Chong','012-633-4836','BKW 1927',
      now()+interval '4 days',now()+interval '5 days','rejected','Unconfirmed visit details')
    returning visitor_pre_approvals_id into v_pre_daniel;
  end if;

  select visitor_pre_approvals_id into v_pre_imran
  from public.visitor_pre_approvals
  where visitor_name='Imran Malik' and visitor_phone='012-638-4841'
    and residential_units_id=v_unit_a2 and profiles_id=v_darren
  limit 1;
  if v_pre_imran is null then
    insert into public.visitor_pre_approvals(
      residential_units_id,profiles_id,visitor_name,visitor_phone,visitor_vehicle_no,
      expected_at,expires_at,status,notes
    )
    values(v_unit_a2,v_darren,'Imran Malik','012-638-4841','WXC 1438',
      now()+interval '6 hours',now()+interval '1 day','pending','Dinner with friends')
    returning visitor_pre_approvals_id into v_pre_imran;
  end if;

  -- Gate activity uses only target FKs and the split check-in/check-out entities.
  select visitor_records_id into v_visitor_id
  from public.visitor_records
  where visitor_name='Priya Nair' and visitor_phone='012-630-4901'
    and residential_units_id=v_unit_a2
  limit 1;
  if v_visitor_id is null then
    insert into public.visitor_records(
      residential_units_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,status,notes
    )
    values(v_unit_a2,'Priya Nair','012-630-4901','WXY 5271','walk_in','checked_in','Food delivery for a resident')
    returning visitor_records_id into v_visitor_id;
  end if;
  insert into public.visitor_record_check_ins(visitor_records_id,profiles_id,checked_in_at)
  values(v_visitor_id,v_guard,now()-interval '18 minutes')
  on conflict(visitor_records_id) do update
    set profiles_id=excluded.profiles_id,checked_in_at=excluded.checked_in_at;

  select visitor_records_id into v_visitor_id
  from public.visitor_records
  where visitor_name='Ravi Menon' and visitor_phone='012-634-4837'
    and residential_units_id=v_unit_a2
  limit 1;
  if v_visitor_id is null then
    insert into public.visitor_records(
      residential_units_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,status,notes
    )
    values(v_unit_a2,'Ravi Menon','012-634-4837','VBN 4820','walk_in','checked_in','Food delivery for the second-floor apartment')
    returning visitor_records_id into v_visitor_id;
  end if;
  insert into public.visitor_record_check_ins(visitor_records_id,profiles_id,checked_in_at)
  values(v_visitor_id,v_guard,now()-interval '22 minutes')
  on conflict(visitor_records_id) do update
    set profiles_id=excluded.profiles_id,checked_in_at=excluded.checked_in_at;

  select visitor_records_id into v_visitor_id
  from public.visitor_records
  where visitor_name='Marcus Wong' and visitor_phone='012-635-4838'
    and residential_units_id=v_unit_b1
  limit 1;
  if v_visitor_id is null then
    insert into public.visitor_records(
      residential_units_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,status,notes
    )
    values(v_unit_b1,'Marcus Wong','012-635-4838','WYD 7318','walk_in','checked_in','Afternoon meeting with resident')
    returning visitor_records_id into v_visitor_id;
  end if;
  insert into public.visitor_record_check_ins(visitor_records_id,profiles_id,checked_in_at)
  values(v_visitor_id,v_guard,now()-interval '37 minutes')
  on conflict(visitor_records_id) do update
    set profiles_id=excluded.profiles_id,checked_in_at=excluded.checked_in_at;

  -- Michael's QR visit and three other completed visits provide audit history.
  for v_item in
    select * from (values
      ('Michael Chen','012-620-4811','VBS 2486'::text,'qr'::text,v_unit_a1,v_pre_approved,now()-interval '1 day',now()-interval '23 hours','Family dinner visit'),
      ('Harith Zainal','012-631-4834','VCR 6198'::text,'qr'::text,v_unit_a1,v_pre_harith,now()-interval '2 days',now()-interval '46 hours','Family gathering'),
      ('Siti Aminah','012-636-4839','VBF 2048'::text,'walk_in'::text,v_unit_b1,null::uuid,now()-interval '3 days',now()-interval '70 hours','Family lunch visit'),
      ('Adrian Yeo','012-637-4840','VCE 5291'::text,'walk_in'::text,v_unit_b2,null::uuid,now()-interval '4 days',now()-interval '94 hours','Furniture delivery')
    ) as visit(visitor_name,visitor_phone,vehicle_no,entry_method,residential_units_id,visitor_pre_approvals_id,checked_in_at,checked_out_at,notes)
  loop
    select visitor_records_id into v_visitor_id
    from public.visitor_records
    where visitor_name=v_item.visitor_name and visitor_phone=v_item.visitor_phone
      and residential_units_id=v_item.residential_units_id
    limit 1;
    if v_visitor_id is null then
      insert into public.visitor_records(
        visitor_pre_approvals_id,residential_units_id,visitor_name,visitor_phone,
        visitor_vehicle_no,entry_method,status,notes
      )
      values(
        v_item.visitor_pre_approvals_id,v_item.residential_units_id,
        v_item.visitor_name,v_item.visitor_phone,v_item.vehicle_no,
        v_item.entry_method,'checked_out',v_item.notes
      )
      returning visitor_records_id into v_visitor_id;
    end if;
    insert into public.visitor_record_check_ins(visitor_records_id,profiles_id,checked_in_at)
    values(v_visitor_id,v_guard,v_item.checked_in_at)
    on conflict(visitor_records_id) do update
      set profiles_id=excluded.profiles_id,checked_in_at=excluded.checked_in_at;
    insert into public.visitor_record_check_outs(visitor_records_id,profiles_id,checked_out_at)
    values(v_visitor_id,v_guard,v_item.checked_out_at)
    on conflict(visitor_records_id) do update
      set profiles_id=excluded.profiles_id,checked_out_at=excluded.checked_out_at;
  end loop;

  -- Parcel data are inserted as parent rows with independent receiver/owner children.
  for v_item in
    select * from (values
      ('JTMY8361940275',v_unit_a1,'Alicia Tan'::text,v_alicia,'J&T Express'::text,'Replacement water filter cartridge'::text,'J&T Express - Water filter cartridge'::text,'notified'::public.parcel_status,now()-interval '45 minutes',now()-interval '40 minutes'),
      ('PLMY7205316849',v_unit_b1,'Evelyn Goh'::text,v_evelyn,'Pos Laju'::text,'Children''s reading books'::text,'Pos Laju - Reading books'::text,'notified'::public.parcel_status,now()-interval '2 hours',now()-interval '110 minutes'),
      ('DHLMY6018724592',v_unit_a2,null::text,null::uuid,'DHL eCommerce'::text,'Express parcel awaiting recipient confirmation'::text,'DHL - Unassigned parcel'::text,'received'::public.parcel_status,now()-interval '12 minutes',null::timestamptz),
      ('NVMY3817509264',v_unit_a1,'Chloe Ng'::text,v_chloe,'Ninja Van'::text,'Mobile phone accessories'::text,'Ninja Van - Mobile accessories'::text,'collected'::public.parcel_status,now()-interval '3 days',now()-interval '3 days'),
      ('FXMY9184206357',v_unit_b1,'Farid Aziz'::text,v_farid,'Flash Express'::text,'Sportswear return'::text,'Flash Express - Sportswear'::text,'returned'::public.parcel_status,now()-interval '5 days',null::timestamptz),
      ('SPXMY5602938174',v_unit_a2,'Darren Wong'::text,v_darren,'Shopee Xpress'::text,'Ceramic dinner set'::text,'Shopee Xpress - Dinner set'::text,'notified'::public.parcel_status,now()-interval '4 hours',now()-interval '3 hours'),
      ('NVMY4902817365',v_unit_a1,'Alicia Tan'::text,v_alicia,'Ninja Van'::text,'Laptop charger and USB hub'::text,'Ninja Van - Laptop charger'::text,'notified'::public.parcel_status,now()-interval '6 hours',now()-interval '5 hours'),
      ('NVMY7620318495',v_unit_a1,'Chloe Ng'::text,v_chloe,'Ninja Van'::text,'Mobile phone case'::text,'Ninja Van - Phone case'::text,'collected'::public.parcel_status,now()-interval '8 days',now()-interval '8 days'),
      ('PLMY8361920475',v_unit_b1,'Evelyn Goh'::text,v_evelyn,'Pos Laju'::text,'University textbooks'::text,'Pos Laju - Textbooks'::text,'notified'::public.parcel_status,now()-interval '1 day',now()-interval '22 hours'),
      ('FXMY3157284906',v_unit_b1,'Farid Aziz'::text,v_farid,'Flash Express'::text,'Running shoes return'::text,'Flash Express - Running shoes'::text,'returned'::public.parcel_status,now()-interval '6 days',null::timestamptz),
      ('JTMY8264175390',v_unit_b2,'Grace Chan'::text,v_grace,'J&T Express'::text,'Wireless keyboard and mouse'::text,'J&T Express - Keyboard and mouse'::text,'notified'::public.parcel_status,now()-interval '3 hours',now()-interval '2 hours'),
      ('DHLMY7319052846',v_unit_b2,null::text,null::uuid,'DHL eCommerce'::text,'Small household appliance awaiting recipient confirmation'::text,'DHL - Appliance awaiting owner'::text,'received'::public.parcel_status,now()-interval '28 minutes',null::timestamptz)
    ) as parcel_data(tracking_reference,residential_units_id,recipient_name_snapshot,recipient_profiles_id,courier_name,description,parcel_label,status,received_at,notified_at)
  loop
    select parcels_id into v_parcel_id from public.parcels
    where tracking_reference=v_item.tracking_reference limit 1;
    if v_parcel_id is null then
      insert into public.parcels(
        residential_units_id,recipient_name_snapshot,courier_name,tracking_reference,
        description,parcel_label,status,received_at,notified_at
      )
      values(
        v_item.residential_units_id,v_item.recipient_name_snapshot,v_item.courier_name,
        v_item.tracking_reference,v_item.description,v_item.parcel_label,v_item.status,
        v_item.received_at,v_item.notified_at
      )
      returning parcels_id into v_parcel_id;
    else
      update public.parcels
      set residential_units_id=v_item.residential_units_id,
          recipient_name_snapshot=v_item.recipient_name_snapshot,
          courier_name=v_item.courier_name,
          description=v_item.description,
          parcel_label=v_item.parcel_label,
          status=v_item.status,
          notified_at=v_item.notified_at
      where parcels_id=v_parcel_id;
    end if;

    insert into public.parcel_receivers(parcels_id,profiles_id)
    values(v_parcel_id,v_guard)
    on conflict(parcels_id) do update set profiles_id=excluded.profiles_id;

    if v_item.recipient_profiles_id is null then
      delete from public.parcel_recipients where parcels_id=v_parcel_id;
    else
      insert into public.parcel_recipients(parcels_id,profiles_id)
      values(v_parcel_id,v_item.recipient_profiles_id)
      on conflict(parcels_id) do update set profiles_id=excluded.profiles_id;
    end if;
  end loop;

  select parcels_id into v_parcel_owner from public.parcels where tracking_reference='JTMY8361940275';
  select parcels_id into v_parcel_evelyn from public.parcels where tracking_reference='PLMY7205316849';
  select parcels_id into v_parcel_unassigned from public.parcels where tracking_reference='DHLMY6018724592';
  select parcels_id into v_parcel_collected from public.parcels where tracking_reference='NVMY3817509264';
  select parcels_id into v_parcel_returned from public.parcels where tracking_reference='FXMY9184206357';
  select parcels_id into v_parcel_darren from public.parcels where tracking_reference='SPXMY5602938174';
  select parcels_id into v_parcel_alicia from public.parcels where tracking_reference='NVMY4902817365';
  select parcels_id into v_parcel_chloe from public.parcels where tracking_reference='NVMY7620318495';
  select parcels_id into v_parcel_grace from public.parcels where tracking_reference='JTMY8264175390';
  select parcels_id into v_parcel_unassigned_b2 from public.parcels where tracking_reference='DHLMY7319052846';

  -- The Owner and the explicitly selected Delegate each have an independent OTP.
  insert into public.parcel_collection_credentials(parcels_id,profiles_id,otp_hash,expires_at)
  values
    (v_parcel_owner,v_alicia,extensions.crypt('246810',extensions.gen_salt('bf')),now()+interval '1 day'),
    (v_parcel_owner,v_brandon,extensions.crypt('135790',extensions.gen_salt('bf')),now()+interval '1 day'),
    (v_parcel_evelyn,v_evelyn,extensions.crypt('654321',extensions.gen_salt('bf')),now()+interval '1 day'),
    (v_parcel_darren,v_darren,extensions.crypt('112233',extensions.gen_salt('bf')),now()+interval '1 day'),
    (v_parcel_alicia,v_alicia,extensions.crypt('221133',extensions.gen_salt('bf')),now()+interval '1 day'),
    (v_parcel_chloe,v_chloe,extensions.crypt('331122',extensions.gen_salt('bf')),now()+interval '1 day'),
    (v_parcel_grace,v_grace,extensions.crypt('445566',extensions.gen_salt('bf')),now()+interval '1 day')
  on conflict(parcels_id,profiles_id) do update
    set otp_hash=excluded.otp_hash,expires_at=excluded.expires_at,
        failed_attempts=0,locked_until=null,used_at=null,revoked_at=null;

  -- Active Alicia -> Brandon share; revoked Evelyn -> Farid history.
  select s.parcel_shares_id into v_share_id
  from public.parcel_shares s
  join public.parcel_share_owners o on o.parcel_shares_id=s.parcel_shares_id
  join public.parcel_share_recipients d on d.parcel_shares_id=s.parcel_shares_id
  where s.parcels_id=v_parcel_owner and s.revoked_at is null
    and o.profiles_id=v_alicia and d.profiles_id=v_brandon
  limit 1;
  if v_share_id is null then
    insert into public.parcel_shares(parcels_id,created_at,revoked_at)
    values(v_parcel_owner,now(),null)
    returning parcel_shares_id into v_share_id;
    insert into public.parcel_share_owners(parcel_shares_id,profiles_id)
    values(v_share_id,v_alicia);
    insert into public.parcel_share_recipients(parcel_shares_id,profiles_id)
    values(v_share_id,v_brandon);
  end if;

  select s.parcel_shares_id into v_share_id
  from public.parcel_shares s
  join public.parcel_share_owners o on o.parcel_shares_id=s.parcel_shares_id
  join public.parcel_share_recipients d on d.parcel_shares_id=s.parcel_shares_id
  where s.parcels_id=v_parcel_evelyn and s.revoked_at is not null
    and o.profiles_id=v_evelyn and d.profiles_id=v_farid
  limit 1;
  if v_share_id is null then
    insert into public.parcel_shares(parcels_id,created_at,revoked_at)
    values(v_parcel_evelyn,now()-interval '2 days',now()-interval '1 day')
    returning parcel_shares_id into v_share_id;
    insert into public.parcel_share_owners(parcel_shares_id,profiles_id)
    values(v_share_id,v_evelyn);
    insert into public.parcel_share_recipients(parcel_shares_id,profiles_id)
    values(v_share_id,v_farid);
  end if;

  -- Successful collections contain the actual collector and separate verifier.
  for v_item in
    select * from (values
      (v_parcel_collected,v_chloe,v_guard,now()-interval '2 days'),
      (v_parcel_chloe,v_chloe,v_guard,now()-interval '7 days')
    ) as collected(parcels_id,collector_profiles_id,verifier_profiles_id,verified_at)
  loop
    insert into public.parcel_collections(parcels_id)
    values(v_item.parcels_id)
    on conflict(parcels_id) do nothing;
    select parcel_collections_id into v_collection_id
    from public.parcel_collections where parcels_id=v_item.parcels_id;
    insert into public.parcel_collection_collectors(parcel_collections_id,profiles_id)
    values(v_collection_id,v_item.collector_profiles_id)
    on conflict(parcel_collections_id) do update set profiles_id=excluded.profiles_id;
    insert into public.parcel_collection_verifiers(parcel_collections_id,profiles_id,verified_at)
    values(v_collection_id,v_item.verifier_profiles_id,v_item.verified_at)
    on conflict(parcel_collections_id) do update
      set profiles_id=excluded.profiles_id,verified_at=excluded.verified_at;
  end loop;

  -- Private ParcelNotifications belong to exactly one named Profile.
  insert into public.parcel_notifications(parcels_id,profiles_id,notification_type,title,message)
  select v_parcel_owner,v_alicia,'parcel_received','Parcel received',
    'Your parcel has been received by the management office. Open CVPMS to review your collection details.'
  where not exists(select 1 from public.parcel_notifications where parcels_id=v_parcel_owner and profiles_id=v_alicia and notification_type='parcel_received');

  insert into public.parcel_notifications(parcels_id,profiles_id,notification_type,title,message)
  select v_parcel_owner,v_brandon,'parcel_shared','Parcel shared with you',
    'A household member shared this parcel with you. Open CVPMS to view your access and collection details.'
  where not exists(select 1 from public.parcel_notifications where parcels_id=v_parcel_owner and profiles_id=v_brandon and notification_type='parcel_shared');

  insert into public.parcel_notifications(parcels_id,profiles_id,notification_type,title,message)
  select v_parcel_evelyn,v_evelyn,'parcel_received','Parcel received',
    'A parcel has arrived for you. Open CVPMS to view your personal collection details.'
  where not exists(select 1 from public.parcel_notifications where parcels_id=v_parcel_evelyn and profiles_id=v_evelyn and notification_type='parcel_received');

  insert into public.parcel_notifications(parcels_id,profiles_id,notification_type,title,message)
  select v_parcel_darren,v_darren,'parcel_received','Parcel received',
    'Your parcel from Shopee Xpress is ready for collection at the management office.'
  where not exists(select 1 from public.parcel_notifications where parcels_id=v_parcel_darren and profiles_id=v_darren and notification_type='parcel_received');

  insert into public.parcel_notifications(parcels_id,profiles_id,notification_type,title,message)
  select v_parcel_alicia,v_alicia,'parcel_received','Parcel received',
    'Your Ninja Van parcel is ready for collection at the management office.'
  where not exists(select 1 from public.parcel_notifications where parcels_id=v_parcel_alicia and profiles_id=v_alicia and notification_type='parcel_received');

  insert into public.parcel_notifications(parcels_id,profiles_id,notification_type,title,message,read_at)
  select v_parcel_chloe,v_chloe,'parcel_received','Parcel received',
    'Your parcel has been collected successfully.',now()-interval '7 days'
  where not exists(select 1 from public.parcel_notifications where parcels_id=v_parcel_chloe and profiles_id=v_chloe and notification_type='parcel_received');

  insert into public.parcel_notifications(parcels_id,profiles_id,notification_type,title,message)
  select v_parcel_grace,v_grace,'parcel_received','Parcel received',
    'Your J&T Express parcel is ready for collection at the management office.'
  where not exists(select 1 from public.parcel_notifications where parcels_id=v_parcel_grace and profiles_id=v_grace and notification_type='parcel_received');

  -- Visitor/pass UserNotifications keep Auth UUID in UserNotifications.id.
  insert into public.user_notifications(id,notification_type,title,message,related_entity_type,related_entity_id)
  select v_alicia_auth,'visitor_pass_created','Visitor pass approved','Your visitor QR pass is ready.','VISITOR_PRE_APPROVAL',v_pre_approved::text
  where not exists(select 1 from public.user_notifications where id=v_alicia_auth and related_entity_type='VISITOR_PRE_APPROVAL' and related_entity_id=v_pre_approved::text);

  insert into public.user_notifications(id,notification_type,title,message,related_entity_type,related_entity_id)
  select v_brandon_auth,'visitor_preapproval_pending','Visitor request pending','Your visitor request is awaiting review.','VISITOR_PRE_APPROVAL',v_pre_pending::text
  where not exists(select 1 from public.user_notifications where id=v_brandon_auth and related_entity_type='VISITOR_PRE_APPROVAL' and related_entity_id=v_pre_pending::text);

  -- A small operational audit trail uses Profiles.profiles_id, not Auth UUIDs.
  insert into public.audit_logs(profiles_id,action,entity_type,entity_id,metadata)
  select v_admin,'community_directory_reviewed','community_activity','MAPLE-RESIDENCES-OPERATIONS',
    jsonb_build_object('units_reviewed',24,'resident_accounts',7,'guard_accounts',1,'visitor_activity_reviewed',true,'parcel_activity_reviewed',true)
  where not exists(select 1 from public.audit_logs where action='community_directory_reviewed' and entity_id='MAPLE-RESIDENCES-OPERATIONS');

  insert into public.audit_logs(profiles_id,action,entity_type,entity_id,metadata)
  select v_guard,'parcel_received','parcel',v_parcel_darren::text,
    jsonb_build_object('courier','Shopee Xpress','unit','A / F1-U2')
  where not exists(select 1 from public.audit_logs where profiles_id=v_guard and action='parcel_received' and entity_id=v_parcel_darren::text);

  insert into public.audit_logs(profiles_id,action,entity_type,entity_id,metadata)
  select v_guard,'visitor_checked_in','visitor_record','Ravi Menon',
    jsonb_build_object('entry_method','walk_in','unit','A / F1-U2')
  where not exists(select 1 from public.audit_logs where profiles_id=v_guard and action='visitor_checked_in' and entity_id='Ravi Menon');

  -- A few rate-limit fingerprints make the private operational table non-empty.
  insert into app_private.unit_access_key_rate_limits(ip_fingerprint,window_started_at,attempt_count)
  values
    (encode(extensions.digest('demo-ip-setapak-01','sha256'),'hex'),now()-interval '2 minutes',1),
    (encode(extensions.digest('demo-ip-setapak-02','sha256'),'hex'),now()-interval '1 minute',2)
  on conflict(ip_fingerprint) do update
    set window_started_at=excluded.window_started_at,attempt_count=excluded.attempt_count;
end;
$seed$;

commit;
