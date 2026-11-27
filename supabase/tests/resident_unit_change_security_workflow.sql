-- Resident self-service Unit change must revoke the old Unit access key and
-- all old-Unit Parcel authorization while preserving completed history.
-- Requires the deterministic local demo fixtures from supabase/seed_demo_data.sh.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(9);

select set_config('cvpms.move.auth_user_id',
  (select id::text from auth.users where lower(email)='brandon.lim@cvpms.test'), true);
select set_config('cvpms.move.guard_auth_id',
  (select id::text from auth.users where lower(email)='guard@cvpms.test'), true);
select set_config('cvpms.move.profile_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id=p.id
   where lower(u.email)='brandon.lim@cvpms.test'), true);
select set_config('cvpms.move.owner_profile_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id=p.id
   where lower(u.email)='alicia.tan@cvpms.test'), true);
select set_config('cvpms.move.source_unit_id',
  (select residential_units_id::text from public.residential_units
   where block_name='MAPLE RESIDENCES - BLOCK A' and unit_number='F1-U1'), true);
select set_config('cvpms.move.target_unit_id',
  (select residential_units_id::text from public.residential_units
   where block_name='MAPLE RESIDENCES - BLOCK B' and unit_number='F1-U1'), true);
select set_config('cvpms.move.old_source_key',
  (select key_value from app_private.registration_access_keys
   where residential_units_id=current_setting('cvpms.move.source_unit_id')::uuid and is_active
   order by created_at desc limit 1), true);
select set_config('cvpms.move.target_key_before',
  (select key_value from app_private.registration_access_keys
   where residential_units_id=current_setting('cvpms.move.target_unit_id')::uuid and is_active
   order by created_at desc limit 1), true);
select set_config('cvpms.move.shared_parcel_id',
  (select parcels_id::text from public.parcels where tracking_reference='JTMY8361940275'), true);
select set_config('cvpms.move.owned_pending_parcel_id',
  (select parcels_id::text from public.parcels where tracking_reference='NVMY4902817365'), true);

-- Re-purpose an isolated seeded pending Parcel as Brandon's own pending item.
-- The fixture transaction rolls this change back after the assertions.
update public.parcels
set recipient_name_snapshot='Brandon Lim', status='notified', notified_at=now()
where parcels_id=current_setting('cvpms.move.owned_pending_parcel_id')::uuid;
update public.parcel_recipients
set profiles_id=current_setting('cvpms.move.profile_id')::uuid
where parcels_id=current_setting('cvpms.move.owned_pending_parcel_id')::uuid;
update public.parcel_collection_credentials
set profiles_id=current_setting('cvpms.move.profile_id')::uuid
where parcels_id=current_setting('cvpms.move.owned_pending_parcel_id')::uuid
  and profiles_id=current_setting('cvpms.move.owner_profile_id')::uuid;

-- Issue a QR pass while Brandon is still a member of the source Unit.
select set_config('request.jwt.claim.sub', current_setting('cvpms.move.auth_user_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select
  set_config('cvpms.move.visitor_preapproval_id', p.visitor_pre_approvals_id::text, true),
  set_config('cvpms.move.visitor_qr_token', p.qr_token, true)
from public.resident_create_visitor_preapproval(
  current_setting('cvpms.move.source_unit_id')::uuid,
  'Brandon Unit Transfer Visitor',
  now() + interval '1 hour',
  now() + interval '3 hours',
  null,
  null,
  'Must be invalidated after Unit transfer'
) p;

reset role;

-- Exercise the modern PostgREST JWT claims path used by service-role RPC calls.
select set_config('request.jwt.claim.role', '', true);
select set_config('request.jwt.claims',
  jsonb_build_object('role','service_role','sub',current_setting('cvpms.move.auth_user_id'))::text, true);
select public.resident_change_unit_after_key(
  current_setting('cvpms.move.auth_user_id')::uuid,
  current_setting('cvpms.move.target_unit_id')::uuid
);

select set_config('cvpms.move.new_source_key',
  (select key_value from app_private.registration_access_keys
   where residential_units_id=current_setting('cvpms.move.source_unit_id')::uuid and is_active
   order by created_at desc limit 1), true);

select extensions.ok(
  exists (
    select 1 from public.unit_memberships
    where profiles_id=current_setting('cvpms.move.profile_id')::uuid
      and residential_units_id=current_setting('cvpms.move.target_unit_id')::uuid and is_active
  )
  and not exists (
    select 1 from public.unit_memberships
    where profiles_id=current_setting('cvpms.move.profile_id')::uuid
      and residential_units_id=current_setting('cvpms.move.source_unit_id')::uuid and is_active
  ),
  'Resident is moved from the source Unit to the destination Unit'
);

select extensions.ok(
  not exists (
    select 1 from public.resolve_unit_access_key(current_setting('cvpms.move.old_source_key'))
  ),
  'The old source Unit Access Key can no longer resolve after the Resident leaves'
);

select extensions.ok(
  current_setting('cvpms.move.new_source_key') <> current_setting('cvpms.move.old_source_key')
  and exists (
    select 1 from app_private.registration_access_keys k
    where k.residential_units_id=current_setting('cvpms.move.source_unit_id')::uuid
      and k.key_value=current_setting('cvpms.move.new_source_key')
      and k.is_active
  )
  and exists (
    select 1 from public.resolve_unit_access_key(current_setting('cvpms.move.new_source_key')) r
    where r.residential_units_id=current_setting('cvpms.move.source_unit_id')::uuid
  ),
  'The active source Unit receives a new usable key for its remaining household members'
);

select extensions.ok(
  exists (
    select 1 from app_private.registration_access_keys
    where residential_units_id=current_setting('cvpms.move.target_unit_id')::uuid
      and key_value=current_setting('cvpms.move.target_key_before') and is_active
  ),
  'The destination Unit Access Key is not changed by another Unit member joining'
);

select extensions.ok(
  exists (
    select 1 from public.parcel_shares
    where parcels_id=current_setting('cvpms.move.shared_parcel_id')::uuid
      and revoked_at is not null
  )
  and exists (
    select 1 from public.parcel_notifications
    where parcels_id=current_setting('cvpms.move.shared_parcel_id')::uuid
      and profiles_id=current_setting('cvpms.move.owner_profile_id')::uuid
      and notification_type='parcel_share_revoked'
  ),
  'Moving Units revokes the Resident Delegate grant and notifies the Parcel Owner'
);

select extensions.ok(
  exists (
    select 1 from public.parcel_collection_credentials
    where parcels_id=current_setting('cvpms.move.shared_parcel_id')::uuid
      and profiles_id=current_setting('cvpms.move.profile_id')::uuid
      and revoked_at is not null
  )
  and exists (
    select 1 from public.parcel_collection_credentials
    where parcels_id=current_setting('cvpms.move.shared_parcel_id')::uuid
      and profiles_id=current_setting('cvpms.move.owner_profile_id')::uuid
      and revoked_at is null
  ),
  'The departing Delegate credential is revoked without affecting the Parcel Owner credential'
);

select extensions.ok(
  not exists (
    select 1 from public.parcel_recipients
    where parcels_id=current_setting('cvpms.move.owned_pending_parcel_id')::uuid
      and profiles_id=current_setting('cvpms.move.profile_id')::uuid
  )
  and exists (
    select 1 from public.parcels
    where parcels_id=current_setting('cvpms.move.owned_pending_parcel_id')::uuid
      and status='received'::public.parcel_status
      and notified_at is null
      and recipient_name_snapshot='Brandon Lim'
  ),
  'A pending Parcel owned in the source Unit returns to the unassigned staff queue while its name snapshot is preserved'
);

select extensions.ok(
  exists (
    select 1
    from public.visitor_pre_approvals vpa
    join public.visitor_passes vp
      on vp.visitor_pre_approvals_id = vpa.visitor_pre_approvals_id
    where vpa.visitor_pre_approvals_id = current_setting('cvpms.move.visitor_preapproval_id')::uuid
      and vpa.status = 'cancelled'
      and vp.used_at is not null
  ),
  'Unit transfer cancels the departing Resident PreApproval and consumes its QR Pass'
);

select set_config('request.jwt.claim.sub', current_setting('cvpms.move.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select extensions.throws_ok(
  $select public.guard_validate_visitor_qr(current_setting('cvpms.move.visitor_qr_token'))$,
  'P0001', 'preapproval_not_approved',
  'Guard rejects the old QR token after its creator leaves the Unit'
);

reset role;

select * from extensions.finish();
rollback;
