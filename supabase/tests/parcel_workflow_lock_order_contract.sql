-- Contracts for consistent lock ordering across Parcel ownership, OTP and Unit changes.
-- These source-level database contracts prevent regressions that can reintroduce
-- revocation races or deadlocks between Guard verification and membership changes.
begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(9);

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

select extensions.ok(
  position('for update of p, m' in pg_get_functiondef(
    'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)'::regprocedure
  )) <
  position('insert into public.parcels' in pg_get_functiondef(
    'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)'::regprocedure
  ))
  and position('for update of p, m' in pg_get_functiondef(
    'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)'::regprocedure
  )) <
  position('from public.residential_units' in pg_get_functiondef(
    'public.guard_register_parcel_for_resident(uuid,uuid,text,text,text,text)'::regprocedure
  )),
  'Guard parcel intake locks the selected Resident and membership before locking the Unit or creating the Parcel'
);

select extensions.ok(
  position('for update of p, m' in pg_get_functiondef(
    'public.guard_assign_parcel_owner(uuid,uuid)'::regprocedure
  )) <
  position('where parcels_id = p_parcels_id' || chr(10) || '  for update' in pg_get_functiondef(
    'public.guard_assign_parcel_owner(uuid,uuid)'::regprocedure
  )),
  'Guard assignment locks the selected Resident membership before locking the unassigned Parcel'
);

select extensions.ok(
  position('order by p.profiles_id' || chr(10) || '  for update' in pg_get_functiondef(
    'public.resident_share_parcel(uuid,uuid)'::regprocedure
  )) <
  position('from public.residential_units' in pg_get_functiondef(
    'public.resident_share_parcel(uuid,uuid)'::regprocedure
  ))
  and position('from public.residential_units' in pg_get_functiondef(
    'public.resident_share_parcel(uuid,uuid)'::regprocedure
  )) <
  position('for update of parcel' in pg_get_functiondef(
    'public.resident_share_parcel(uuid,uuid)'::regprocedure
  )),
  'Resident sharing locks Owner/Delegate Profiles in a deterministic order before Unit and Parcel rows'
);

select extensions.ok(
  position('from public.parcels p' in pg_get_functiondef(
    'public.resident_revoke_parcel_share(uuid)'::regprocedure
  )) <
  position('for update of s' in pg_get_functiondef(
    'public.resident_revoke_parcel_share(uuid)'::regprocedure
  ))
  and position('for update of s' in pg_get_functiondef(
    'public.resident_revoke_parcel_share(uuid)'::regprocedure
  )) <
  position('update public.parcel_collection_credentials' in pg_get_functiondef(
    'public.resident_revoke_parcel_share(uuid)'::regprocedure
  )),
  'Owner share revocation locks the Parcel before the Share and OTP credential'
);

select * from extensions.finish();
rollback;
