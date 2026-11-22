-- Add an independent private parcel scenario for the Grace Chan household account.
-- This touches only the dedicated Maple Residences sample Resident and their Unit.
do $grace_parcel$
declare
  v_guard uuid;
  v_grace uuid;
  v_unit_b2 uuid;
  v_parcel uuid;
begin
  select id into v_guard from auth.users where lower(email)='guard@cvpms.test' limit 1;
  select id into v_grace from auth.users where lower(email)='grace.chan@cvpms.test' limit 1;
  select id into v_unit_b2 from public.residential_units
   where block_name='MAPLE RESIDENCES - BLOCK B' and unit_number='F1-U2' limit 1;

  if v_guard is null or v_grace is null or v_unit_b2 is null then
    return;
  end if;

  select id into v_parcel from public.parcels
   where tracking_reference='JTMY8264175390' limit 1;

  if v_parcel is null then
    insert into public.parcels(
      unit_id,received_by,recipient_name_snapshot,recipient_user_id,
      courier_name,tracking_reference,description,status,received_at,notified_at
    )
    values(
      v_unit_b2,v_guard,'Grace Chan',v_grace,
      'J&T Express','JTMY8264175390','Wireless keyboard and mouse',
      'notified',now()-interval '3 hours',now()-interval '2 hours'
    )
    returning id into v_parcel;
  end if;

  insert into public.parcel_notifications(
    parcel_id,recipient_user_id,notification_type,title,message
  )
  select v_parcel,v_grace,'parcel_received','Parcel received',
         'Your J&T Express parcel is ready for collection at the management office.'
  where not exists(
    select 1 from public.parcel_notifications
    where parcel_id=v_parcel and recipient_user_id=v_grace
      and notification_type='parcel_received'
  );
end
$grace_parcel$;
