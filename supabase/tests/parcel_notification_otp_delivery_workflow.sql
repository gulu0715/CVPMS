-- Parcel notifications never contain OTP plaintext.
-- A Resident generates their own OTP from their signed-in session.
-- Guard intake/assignment and Owner sharing create notices only.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(8);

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
  'The internal OTP issuer cannot be called directly by client roles'
);

-- Guard registers a parcel for Chloe. This creates a notice but no credential.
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

select set_config('cvpms.notice.owner_credentials_before_generate',
  (select count(*)::text from public.parcel_collection_credentials
   where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
     and profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid),true);

select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.owner_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select set_config('cvpms.notice.owner_notification_count',
  (select count(*)::text from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
     and profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid),true);
select set_config('cvpms.notice.owner_notice_has_plaintext',
  (select (message ~* 'collection code:[[:space:]]*[0-9]{6}')::text
   from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
     and profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid
     and notification_type='parcel_received'
   order by created_at desc limit 1),true);

select set_config('cvpms.notice.owner_returned_otp',o.collection_otp,true)
from public.resident_generate_parcel_collection_otp(
  current_setting('cvpms.notice.parcels_id')::uuid
) o;

reset role;

select extensions.ok(
  current_setting('cvpms.notice.guard_returned_otp')='<NULL>'
  and current_setting('cvpms.notice.guard_notification_count')='0'
  and current_setting('cvpms.notice.owner_credentials_before_generate')='0',
  'Guard intake neither reveals an OTP nor creates an Owner credential before the Owner requests one'
);

select extensions.ok(
  current_setting('cvpms.notice.owner_notification_count')='1'
  and current_setting('cvpms.notice.owner_notice_has_plaintext')='false',
  'Only the assigned Owner receives the arrival notice and it contains no OTP plaintext'
);

select extensions.ok(
  current_setting('cvpms.notice.owner_returned_otp') ~ '^[0-9]{6}$'
  and exists (
    select 1 from public.parcel_collection_credentials c
    where c.parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
      and c.profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid
      and extensions.crypt(current_setting('cvpms.notice.owner_returned_otp'),c.otp_hash)=c.otp_hash
      and c.expires_at > now()
  )
  and exists (
    select 1 from public.audit_logs
    where action='parcel_collection_otp_generated'
      and entity_id=current_setting('cvpms.notice.parcels_id')
      and profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid
      and metadata->>'recipient_profiles_id'=current_setting('cvpms.notice.owner_profiles_id')
  ),
  'The Owner alone generates the OTP through their session and receives the matching plaintext response'
);

-- An initially unassigned parcel is later assigned by Guard. Assignment also
-- creates only a notice; it does not create the Resident's OTP.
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

select set_config('cvpms.notice.assigned_owner_credentials_before_generate',
  (select count(*)::text from public.parcel_collection_credentials
   where parcels_id=current_setting('cvpms.notice.assigned_parcel_id')::uuid
     and profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid),true);

select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.owner_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select set_config('cvpms.notice.assigned_owner_notification_count',
  (select count(*)::text from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.assigned_parcel_id')::uuid
     and profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid),true);
select set_config('cvpms.notice.assigned_owner_notice_has_plaintext',
  (select (message ~* 'collection code:[[:space:]]*[0-9]{6}')::text
   from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.assigned_parcel_id')::uuid
     and profiles_id=current_setting('cvpms.notice.owner_profiles_id')::uuid
     and notification_type='parcel_received'
   order by created_at desc limit 1),true);

reset role;

select extensions.ok(
  current_setting('cvpms.notice.assigned_guard_notification_count')='0'
  and current_setting('cvpms.notice.assigned_owner_credentials_before_generate')='0'
  and current_setting('cvpms.notice.assigned_owner_notification_count')='1'
  and current_setting('cvpms.notice.assigned_owner_notice_has_plaintext')='false',
  'Guard assignment notifies only the selected Owner and does not pre-generate an OTP'
);

-- Owner shares the first parcel. The Delegate is notified but must generate
-- their own OTP from their own signed-in session.
select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.owner_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select set_config('cvpms.notice.share_id',s.share_id::text,true)
from public.resident_share_parcel(
  current_setting('cvpms.notice.parcels_id')::uuid,
  current_setting('cvpms.notice.delegate_profiles_id')::uuid
) s;

reset role;

select set_config('cvpms.notice.delegate_credentials_before_generate',
  (select count(*)::text from public.parcel_collection_credentials
   where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
     and profiles_id=current_setting('cvpms.notice.delegate_profiles_id')::uuid),true);

select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.delegate_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select set_config('cvpms.notice.delegate_notification_count',
  (select count(*)::text from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid),true);
select set_config('cvpms.notice.delegate_notice_has_plaintext',
  (select (message ~* 'collection code:[[:space:]]*[0-9]{6}')::text
   from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
     and profiles_id=current_setting('cvpms.notice.delegate_profiles_id')::uuid
     and notification_type='parcel_shared'
   order by created_at desc limit 1),true);

select set_config('cvpms.notice.delegate_returned_otp',o.collection_otp,true)
from public.resident_generate_parcel_collection_otp(
  current_setting('cvpms.notice.parcels_id')::uuid
) o;

reset role;

select extensions.ok(
  current_setting('cvpms.notice.delegate_credentials_before_generate')='0'
  and current_setting('cvpms.notice.delegate_notification_count')='1'
  and current_setting('cvpms.notice.delegate_notice_has_plaintext')='false',
  'Only the explicitly selected Delegate receives the share notice, with no embedded or pre-generated OTP'
);

select extensions.ok(
  current_setting('cvpms.notice.delegate_returned_otp') ~ '^[0-9]{6}$'
  and exists (
    select 1 from public.parcel_collection_credentials c
    where c.parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
      and c.profiles_id=current_setting('cvpms.notice.delegate_profiles_id')::uuid
      and extensions.crypt(current_setting('cvpms.notice.delegate_returned_otp'),c.otp_hash)=c.otp_hash
      and c.expires_at > now()
  )
  and exists (
    select 1 from public.audit_logs
    where action='parcel_collection_otp_generated'
      and entity_id=current_setting('cvpms.notice.parcels_id')
      and profiles_id=current_setting('cvpms.notice.delegate_profiles_id')::uuid
      and metadata->>'recipient_profiles_id'=current_setting('cvpms.notice.delegate_profiles_id')
  ),
  'The Delegate generates and receives only their own matching OTP from their session'
);

-- Revocation must keep the original share-granted notice and add exactly one
-- dedicated parcel_share_revoked notice. It must not rewrite the grant notice.
select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.owner_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select public.resident_revoke_parcel_share(current_setting('cvpms.notice.share_id')::uuid);

reset role;

select set_config('request.jwt.claim.sub',current_setting('cvpms.notice.delegate_auth_id'),true);
select set_config('request.jwt.claim.role','authenticated',true);
set local role authenticated;

select set_config('cvpms.notice.dedicated_revoke_count',
  (select count(*)::text from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
     and profiles_id=current_setting('cvpms.notice.delegate_profiles_id')::uuid
     and notification_type='parcel_share_revoked'),true);
select set_config('cvpms.notice.rewritten_grant_count',
  (select count(*)::text from public.parcel_notifications
   where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
     and profiles_id=current_setting('cvpms.notice.delegate_profiles_id')::uuid
     and notification_type='parcel_shared'
     and title='Parcel access revoked'),true);

reset role;

select extensions.ok(
  current_setting('cvpms.notice.dedicated_revoke_count')='1'
  and current_setting('cvpms.notice.rewritten_grant_count')='0'
  and exists (
    select 1 from public.parcel_notifications
    where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
      and profiles_id=current_setting('cvpms.notice.delegate_profiles_id')::uuid
      and notification_type='parcel_shared'
      and title='Parcel shared with you'
  )
  and exists (
    select 1 from public.parcel_collection_credentials
    where parcels_id=current_setting('cvpms.notice.parcels_id')::uuid
      and profiles_id=current_setting('cvpms.notice.delegate_profiles_id')::uuid
      and revoked_at is not null
  ),
  'Revocation produces one dedicated notice, preserves the grant history and invalidates the Delegate OTP'
);

select * from extensions.finish();
rollback;
