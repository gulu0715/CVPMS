-- Negative workflow coverage for per-Resident Parcel collection OTPs.
-- Uses deterministic local demo accounts and a transaction-scoped parcel fixture.
-- All generated records are rolled back; hosted Supabase is never accessed.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(7);

select set_config('cvpms.otp.guard_auth_id',
  (select id::text from auth.users where lower(email) = 'guard@cvpms.test'), true);
select set_config('cvpms.otp.owner_auth_id',
  (select id::text from auth.users where lower(email) = 'chloe.ng@cvpms.test'), true);
select set_config('cvpms.otp.delegate_auth_id',
  (select id::text from auth.users where lower(email) = 'brandon.lim@cvpms.test'), true);
select set_config('cvpms.otp.unauthorized_auth_id',
  (select id::text from auth.users where lower(email) = 'alicia.tan@cvpms.test'), true);

select set_config('cvpms.otp.guard_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id = p.id
   where lower(u.email) = 'guard@cvpms.test'), true);
select set_config('cvpms.otp.owner_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id = p.id
   where lower(u.email) = 'chloe.ng@cvpms.test'), true);
select set_config('cvpms.otp.delegate_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id = p.id
   where lower(u.email) = 'brandon.lim@cvpms.test'), true);
select set_config('cvpms.otp.unauthorized_profiles_id',
  (select profiles_id::text from public.profiles p join auth.users u on u.id = p.id
   where lower(u.email) = 'alicia.tan@cvpms.test'), true);
select set_config('cvpms.otp.unit_id',
  (select residential_units_id::text from public.residential_units
   where block_name = 'MAPLE RESIDENCES - BLOCK A' and unit_number = 'F1-U1'), true);

-- Guard receives one parcel for Chloe. No plaintext OTP is returned to Guard.
select set_config('request.jwt.claim.sub', current_setting('cvpms.otp.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.otp.parcels_id', p.parcels_id::text, true)
from public.guard_register_parcel_for_resident(
  current_setting('cvpms.otp.unit_id')::uuid,
  current_setting('cvpms.otp.owner_profiles_id')::uuid,
  'CI Courier', 'CVPMS-OTP-NEGATIVE-001',
  'OTP negative workflow fixture', 'OTP Negative Test Parcel'
) p;

reset role;

-- Owner creates a personal OTP, then shares with Brandon. Revoking the share
-- must revoke Brandon's credential without affecting the parcel lifecycle.
select set_config('request.jwt.claim.sub', current_setting('cvpms.otp.owner_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.otp.owner_otp', c.collection_otp, true)
from public.resident_generate_parcel_collection_otp(
  current_setting('cvpms.otp.parcels_id')::uuid
) c;

select set_config('cvpms.otp.share_id', s.share_id::text, true)
from public.resident_share_parcel(
  current_setting('cvpms.otp.parcels_id')::uuid,
  current_setting('cvpms.otp.delegate_profiles_id')::uuid
) s;

reset role;

select set_config('request.jwt.claim.sub', current_setting('cvpms.otp.delegate_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select set_config('cvpms.otp.delegate_otp', c.collection_otp, true)
from public.resident_generate_parcel_collection_otp(
  current_setting('cvpms.otp.parcels_id')::uuid
) c;

reset role;

select set_config('request.jwt.claim.sub', current_setting('cvpms.otp.owner_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;
select public.resident_revoke_parcel_share(current_setting('cvpms.otp.share_id')::uuid);
reset role;

-- Mutate only the Owner credential state to independently exercise expiry and
-- reuse rejection while keeping the Parcel itself awaiting collection.
update public.parcel_collection_credentials
set expires_at = now() - interval '1 second'
where parcels_id = current_setting('cvpms.otp.parcels_id')::uuid
  and profiles_id = current_setting('cvpms.otp.owner_profiles_id')::uuid;

select set_config('request.jwt.claim.sub', current_setting('cvpms.otp.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select extensions.throws_ok(
  $$select public.guard_verify_parcel_collection_otp(
    current_setting('cvpms.otp.parcels_id')::uuid,
    current_setting('cvpms.otp.owner_profiles_id')::uuid,
    current_setting('cvpms.otp.owner_otp')
  )$$,
  'P0001', 'otp_expired',
  'Guard rejects an expired Owner collection OTP'
);

reset role;

update public.parcel_collection_credentials
set expires_at = now() + interval '10 minutes', used_at = now()
where parcels_id = current_setting('cvpms.otp.parcels_id')::uuid
  and profiles_id = current_setting('cvpms.otp.owner_profiles_id')::uuid;

select set_config('request.jwt.claim.sub', current_setting('cvpms.otp.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select extensions.throws_ok(
  $$select public.guard_verify_parcel_collection_otp(
    current_setting('cvpms.otp.parcels_id')::uuid,
    current_setting('cvpms.otp.owner_profiles_id')::uuid,
    current_setting('cvpms.otp.owner_otp')
  )$$,
  'P0001', 'otp_already_used',
  'Guard rejects an already-used collection OTP'
);

select extensions.throws_ok(
  $$select public.guard_verify_parcel_collection_otp(
    current_setting('cvpms.otp.parcels_id')::uuid,
    current_setting('cvpms.otp.delegate_profiles_id')::uuid,
    current_setting('cvpms.otp.delegate_otp')
  )$$,
  'P0001', 'credential_revoked',
  'Guard rejects the Delegate OTP immediately after the Owner revokes the share'
);

reset role;

-- Five incorrect attempts must set a 15-minute lock; the next attempt is rejected.
update public.parcel_collection_credentials
set otp_hash = extensions.crypt('654321', extensions.gen_salt('bf')),
    expires_at = now() + interval '10 minutes',
    failed_attempts = 0, locked_until = null, used_at = null, revoked_at = null
where parcels_id = current_setting('cvpms.otp.parcels_id')::uuid
  and profiles_id = current_setting('cvpms.otp.owner_profiles_id')::uuid;

select set_config('request.jwt.claim.sub', current_setting('cvpms.otp.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select public.guard_verify_parcel_collection_otp(
  current_setting('cvpms.otp.parcels_id')::uuid,
  current_setting('cvpms.otp.owner_profiles_id')::uuid, '000000'
);
select public.guard_verify_parcel_collection_otp(
  current_setting('cvpms.otp.parcels_id')::uuid,
  current_setting('cvpms.otp.owner_profiles_id')::uuid, '000000'
);
select public.guard_verify_parcel_collection_otp(
  current_setting('cvpms.otp.parcels_id')::uuid,
  current_setting('cvpms.otp.owner_profiles_id')::uuid, '000000'
);
select public.guard_verify_parcel_collection_otp(
  current_setting('cvpms.otp.parcels_id')::uuid,
  current_setting('cvpms.otp.owner_profiles_id')::uuid, '000000'
);
select public.guard_verify_parcel_collection_otp(
  current_setting('cvpms.otp.parcels_id')::uuid,
  current_setting('cvpms.otp.owner_profiles_id')::uuid, '000000'
);

reset role;

select extensions.ok(
  exists (
    select 1 from public.parcel_collection_credentials
    where parcels_id = current_setting('cvpms.otp.parcels_id')::uuid
      and profiles_id = current_setting('cvpms.otp.owner_profiles_id')::uuid
      and failed_attempts = 5
      and locked_until > now()
      and locked_until <= now() + interval '15 minutes'
  ),
  'Five incorrect OTP attempts increment the counter and apply a 15-minute lock'
);

select set_config('request.jwt.claim.sub', current_setting('cvpms.otp.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select extensions.throws_ok(
  $otp_lock$select public.guard_verify_parcel_collection_otp(
    current_setting('cvpms.otp.parcels_id')::uuid,
    current_setting('cvpms.otp.owner_profiles_id')::uuid,
    '654321'
  )$otp_lock$,
  'P0001', 'otp_temporarily_locked',
  'A correct OTP is still rejected while the credential is locked'
);

reset role;

-- Insert a validly hashed credential for an unrelated same-Unit Resident.
-- Having a credential row alone must not grant Owner/Delegate collection rights.
insert into public.parcel_collection_credentials(
  parcels_id, profiles_id, otp_hash, expires_at, failed_attempts,
  locked_until, used_at, revoked_at
)
values (
  current_setting('cvpms.otp.parcels_id')::uuid,
  current_setting('cvpms.otp.unauthorized_profiles_id')::uuid,
  extensions.crypt('123456', extensions.gen_salt('bf')),
  now() + interval '10 minutes', 0, null, null, null
);

select set_config('request.jwt.claim.sub', current_setting('cvpms.otp.guard_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select extensions.throws_ok(
  $$select public.guard_verify_parcel_collection_otp(
    current_setting('cvpms.otp.parcels_id')::uuid,
    current_setting('cvpms.otp.unauthorized_profiles_id')::uuid,
    '123456'
  )$$,
  'P0001', 'collector_not_owner_or_active_delegate',
  'A same-Unit Resident without an active share cannot collect another Resident parcel'
);

reset role;

select set_config('request.jwt.claim.sub', current_setting('cvpms.otp.unauthorized_auth_id'), true);
select set_config('request.jwt.claim.role', 'authenticated', true);
set local role authenticated;

select extensions.throws_ok(
  $$select public.guard_verify_parcel_collection_otp(
    current_setting('cvpms.otp.parcels_id')::uuid,
    current_setting('cvpms.otp.owner_profiles_id')::uuid,
    current_setting('cvpms.otp.owner_otp')
  )$$,
  'P0001', 'guard_required',
  'A Resident cannot invoke the Guard OTP verification workflow'
);

select * from extensions.finish();
rollback;
