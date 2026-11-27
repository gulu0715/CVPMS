-- Contracts for consistent lock ordering across Parcel ownership, OTP and Unit changes.
-- These source-level database contracts prevent regressions that can reintroduce
-- revocation races or deadlocks between Guard verification and membership changes.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(5);

select extensions.ok(
  position('from public.parcels p' in pg_get_functiondef(
    'public.resident_generate_parcel_collection_otp(uuid)'::regprocedure
  )) <
  position('for update of s' in pg_get_functiondef(
    'public.resident_generate_parcel_collection_otp(uuid)'::regprocedure
  ))
  and position('for update of s' in pg_get_functiondef(
    'public.resident_generate_parcel_collection_otp(uuid)'::regprocedure
  )) <
  position('from app_private.issue_parcel_collection_otp_notification' in pg_get_functiondef(
    'public.resident_generate_parcel_collection_otp(uuid)'::regprocedure
  )),
  'Resident OTP regeneration locks the Parcel, then active Share rows, before issuing/updating credentials'
);

select extensions.ok(
  position('from public.parcels' in pg_get_functiondef(
    'public.guard_verify_parcel_collection_otp(uuid,uuid,text)'::regprocedure
  )) <
  position('for update of s' in pg_get_functiondef(
    'public.guard_verify_parcel_collection_otp(uuid,uuid,text)'::regprocedure
  ))
  and position('for update of s' in pg_get_functiondef(
    'public.guard_verify_parcel_collection_otp(uuid,uuid,text)'::regprocedure
  )) <
  position('from public.parcel_collection_credentials' in pg_get_functiondef(
    'public.guard_verify_parcel_collection_otp(uuid,uuid,text)'::regprocedure
  )),
  'Guard OTP verification locks Parcel, then matching Share history, then the OTP credential'
);

select extensions.ok(
  position('from public.parcels p' in pg_get_functiondef(
    'public.resident_change_unit_after_key(uuid,uuid)'::regprocedure
  )) <
  position('for v_share in' in pg_get_functiondef(
    'public.resident_change_unit_after_key(uuid,uuid)'::regprocedure
  ))
  and position('for v_share in' in pg_get_functiondef(
    'public.resident_change_unit_after_key(uuid,uuid)'::regprocedure
  )) <
  position('update public.parcel_collection_credentials' in pg_get_functiondef(
    'public.resident_change_unit_after_key(uuid,uuid)'::regprocedure
  )),
  'Resident Unit transfer pre-locks affected Parcels before Share and credential revocation'
);

select extensions.ok(
  position('from public.parcels p' in pg_get_functiondef(
    'public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure
  )) <
  position('for v_share in' in pg_get_functiondef(
    'public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure
  ))
  and position('c.profiles_id = p_profiles_id' in pg_get_functiondef(
    'public.admin_remove_resident_from_unit(uuid,uuid)'::regprocedure
  )) > 0,
  'Admin Resident removal pre-locks affected Parcels including unused credentials for the departing Profile'
);

select extensions.ok(
  position('v_share_rows_locked := found' in pg_get_functiondef(
    'public.guard_verify_parcel_collection_otp(uuid,uuid,text)'::regprocedure
  )) <
  position('if v_cred.revoked_at is not null then raise exception ''credential_revoked''' in pg_get_functiondef(
    'public.guard_verify_parcel_collection_otp(uuid,uuid,text)'::regprocedure
  ))
  and position('collector_not_owner_or_active_delegate' in pg_get_functiondef(
    'public.guard_verify_parcel_collection_otp(uuid,uuid,text)'::regprocedure
  )) > 0,
  'Guard locks revoked and active Share history before preserving credential_revoked and active-Delegate error semantics'
);

select * from extensions.finish();
rollback;
