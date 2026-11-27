-- Parcel arrival/share notifications must deliver the matching personal OTP
-- only to the authorized Resident. Guard RPC responses never contain OTP plaintext.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(7);

select set_config('cvpms.notice.guard_auth_id',
  (select id::text from auth.users where lower(email)='guard@cvpms.test'), true);
select set_config('cvpms.notice.guard_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id=p.id
   where lower(u.email)='guard@cvpms.test'), true);
select set_config('cvpms.notice.owner_auth_id',
  (select id::text from auth.users where lower(email)='chloe.ng@cvpms.test'), true);
select set_config('cvpms.notice.owner_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id=p.id
   where lower(u.email)='chloe.ng@cvpms.test'), true);
select set_config('cvpms.notice.delegate_auth_id',
  (select id::text from auth.users where lower(email)='brandon.lim@cvpms.test'), true);
select set_config('cvpms.notice.delegate_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id=p.id
   where lower(u.email)='brandon.lim@cvpms.test'), true);
select set_config('cvpms.notice.unit_id',
  (select residential_units_id::text from public.residential_units
   where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U1'), true);

select extensions.ok(
  not has_function_privilege(
    'anon',
    'app_private.issue_parcel_collection_otp_notification(uuid,uuid,uuid,text,text,text)',
    'EXECUTE'
  )
  and not has_function_privilege(
    'authenticated',
    'app_private.issue_parcel_collection_otp_notification(uuid,uuid,uuid,text,text,text)',
    'EXECUTE'
  )
  and not has_function_privilege(
    'service_role',
    'app_private.issue_parcel_collection_otp_notification(uuid,uuid,uuid,text,text,text)',
    'EXECUTE'
  ),
  'The internal OTP notification issuer cannot be called directly by anon, authenticated or service_role clients'
);

-- Guard receives no code in the RPC response and cannot read the Owner's inbox.
select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.guard_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select
  set_config('cvpms.notice.parcels_id',p.parcels_id::text,true),
  set_config('cvpms.notice.guard_returned_otp',coalesce(p.collection_otp,'<NULL>'),true)
from public.guard_register_parcel_for_resident(
  current_setting('cvpms.notice.unit_id')::uuid,
  current_setting('cvpms.notice.owner_profiles_id')::uuid,
  'CI Courier','CVPMS-OTP-NOTICE-001',
  'Private notification OTP test','Notification OTP Test Parcel'
) p;

select set_config('cvpms.notice.guard_notification_count',
  (select count(*)::text from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid),true);

reset role;

select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.owner_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select set_config('cvpms.notice.owner_notification_count',
  (select count(*)::text from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
     and profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid),true);
select set_config('cvpms.notice.owner_delivered_otp',
  (select substring(message from 'Collection code: ([0-9]{6})')
   from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
     and profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid
     and notification_type='parcel_received'
   order by created_at desc limit 1),true);

reset role;

select extensions.ok(
  current_setting('cvpms.notice.guard_returned_otp')='<NULL>'
  and current_setting('cvpms.notice.guard_notification_count')='0'
  and current_setting('cvpms.notice.owner_notification_count')='1'
  and exists (
    select 1
    from public.parcel_collection_credentials c
    where c.parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
      and c.profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid
      and extensions.crypt(current_setting('cvpms.notice.owner_delivered_otp'),c.otp_hash)=c.otp_hash
  )
  and exists (
    select 1 from public.audit_logs
    where action='parcel_collection_otp_generated'
      and entity_id=current_setting('cvpms.notice.parcels_id')
      and profiles_id=current_setting('cvpms.notice.guard_profiles_id')::uuid
      and metadata->>'recipient_profiles_id'=current_setting('cvpms.notice.owner_profiles_id')
  ),
  'Guard receives no OTP while only the assigned Owner can read the matching arrival-notification code'
);

-- Also exercise the Guard's later assignment flow for a Parcel that arrived
-- without an identified Resident. The newly assigned Owner receives the code;
-- the Guard still cannot read or receive it.
select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.guard_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select set_config('cvpms.notice.assigned_parcel_id',p.parcels_id::text,true)
from public.guard_register_parcel_for_resident(
  current_setting('cvpms.notice.unit_id')::uuid,
  null,
  'CI Courier','CVPMS-OTP-NOTICE-ASSIGN-001',
  'Private assignment OTP test','Assigned Notification Parcel'
) p;

select public.guard_assign_parcel_owner(
  current_setting('cvpms.notice.assigned_parcel_id')::uuid,
  current_setting('cvpms.notice.owner_profiles_id')::uuid
);

select set_config('cvpms.notice.assigned_guard_notification_count',
  (select count(*)::text from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.assigned_parcel_id')::uuid),true);

reset role;

select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.owner_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select set_config('cvpms.notice.assigned_owner_otp',
  (select substring(message from 'Collection code: ([0-9]{6})')
   from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.assigned_parcel_id')::uuid
     and profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid
     and notification_type='parcel_received'
   order by created_at desc limit 1),true);

reset role;

select extensions.ok(
  current_setting('cvpms.notice.assigned_guard_notification_count')='0'
  and current_setting('cvpms.notice.assigned_owner_otp') is not null
  and exists (
    select 1
    from public.parcel_collection_credentials c
    where c.parcels_id=current_setting('cvpms.notice.assigned_parcel_id')::uuid
      and c.profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid
      and extensions.crypt(current_setting('cvpms.notice.assigned_owner_otp'),c.otp_hash)=c.otp_hash
  )
  and exists (
    select 1 from public.audit_logs
    where action='parcel_collection_otp_generated'
      and entity_id=current_setting('cvpms.notice.assigned_parcel_id')
      and profiles_id=current_setting('cvpms.notice.guard_profiles_id')::uuid
      and metadata->>'recipient_profiles_id'=current_setting('cvpms.notice.owner_profiles_id')
  ),
  'Guard assignment of a staff-only Parcel issues a private matching Owner code without exposing it to Guard'
);

select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.owner_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select set_config('cvpms.notice.owner_refreshed_otp',o.collection_otp,true)
from public.resident_generate_parcel_collection_otp(
  current_setting('cvpms.notice.parcels_id')::uuid
) o;

reset role;

select extensions.ok(
  exists (
    select 1
    from public.parcel_notifications n
    join public.parcel_collection_credentials c
      on c.parcels_id=n.parcels_id and c.profiles_id=n.profiles_id
    where n.parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
      and n.profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid
      and n.notification_type='parcel_received'
      and substring(n.message from 'Collection code: ([0-9]{6})')=current_setting('cvpms.notice.owner_refreshed_otp')
      and extensions.crypt(current_setting('cvpms.notice.owner_refreshed_otp'),c.otp_hash)=c.otp_hash
  ),
  'Owner OTP regeneration refreshes the same recipient-only notification with the current valid code'
);

select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.owner_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select set_config('cvpms.notice.share_id',s.share_id::text,true)
from public.resident_share_parcel(
  current_setting('cvpms.notice.parcels_id')::uuid,
  current_setting('cvpms.notice.delegate_profiles_id')::uuid
) s;

reset role;

select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.delegate_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select set_config('cvpms.notice.delegate_notification_count',
  (select count(*)::text from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid),true);
select set_config('cvpms.notice.delegate_delivered_otp',
  (select substring(message from 'Collection code: ([0-9]{6})')
   from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
     and notification_type='parcel_shared'
   order by created_at desc limit 1),true);

reset role;

select extensions.ok(
  current_setting('cvpms.notice.delegate_notification_count')='1'
  and current_setting('cvpms.notice.delegate_delivered_otp') is not null
  and exists (
    select 1
    from public.parcel_collection_credentials c
    where c.parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
      and c.profiles_id=current_setting('cvpms.notice.delegate_profiles_id')::uuid
      and extensions.crypt(current_setting('cvpms.notice.delegate_delivered_otp'),c.otp_hash)=c.otp_hash
  )
  and exists (
    select 1 from public.audit_logs
    where action='parcel_collection_otp_generated'
      and entity_id=current_setting('cvpms.notice.parcels_id')
      and profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid
      and metadata->>'recipient_profiles_id'=current_setting('cvpms.notice.delegate_profiles_id')
  ),
  'The explicitly selected Delegate receives a separate private notification with their own matching OTP'
);

select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.delegate_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select set_config('cvpms.notice.delegate_refreshed_otp',o.collection_otp,true)
from public.resident_generate_parcel_collection_otp(
  current_setting('cvpms.notice.parcels_id')::uuid
) o;

reset role;

select extensions.ok(
  exists (
    select 1
    from public.parcel_notifications n
    join public.parcel_collection_credentials c
      on c.parcels_id=n.parcels_id and c.profiles_id=n.profiles_id
    where n.parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
      and n.profiles_id=current_setting('cvpms.notice.delegate_profiles_id')::uuid
      and n.notification_type='parcel_shared'
      and substring(n.message from 'Collection code: ([0-9]{6})')=current_setting('cvpms.notice.delegate_refreshed_otp')
      and extensions.crypt(current_setting('cvpms.notice.delegate_refreshed_otp'),c.otp_hash)=c.otp_hash
  ),
  'Delegate OTP regeneration refreshes only that Delegate's private notification code'
);

-- Owner revocation updates the previous shared-code notification and locks the credential.
select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.owner_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select public.resident_revoke_parcel_share(current_setting('cvpms.notice.share_id')::uuid);

reset role;

select extensions.ok(
  exists (
    select 1 from public.parcel_notifications
    where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
      and profiles_id=current_setting('cvpms.notice.delegate_profiles_id')::uuid
      and notification_type='parcel_shared'
      and title='Parcel access revoked'
      and message ilike '%code is invalidated%'
  )
  and exists (
    select 1 from public.parcel_collection_credentials
    where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
      and profiles_id=current_setting('cvpms.notice.delegate_profiles_id')::uuid
      and revoked_at is not null
  ),
  'Revoking a share invalidates the Delegate credential and visibly marks its previously delivered code as unusable'
);

select * from extensions.finish();
rollback;
