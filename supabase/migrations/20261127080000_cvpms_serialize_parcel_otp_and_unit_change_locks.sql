-- Serialize Parcel ownership/share/OTP workflows under concurrent Unit changes.
-- Lock order is Unit -> Parcel -> Share -> OTP credential for membership changes,
-- and Parcel -> Share -> OTP credential for Resident/Guard OTP operations.

begin;

create or replace function public.resident_change_unit_after_key(
  p_user_id uuid,
  p_residential_units_id uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_profile_id uuid;
  v_source_unit_id uuid;
  v_source_unit public.residential_units%rowtype;
  v_share record;
  v_other_profiles_id uuid;
  v_new_key text;
  v_revoked_shares integer := 0;
  v_revoked_credentials integer := 0;
  v_unassigned_parcels integer := 0;
  v_source_keys_revoked integer := 0;
  v_source_key_rotated boolean := false;
begin
  if coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role'),
    ''
  ) <> 'service_role' then
    raise exception 'service_role_required';
  end if;

  select p.profiles_id into v_profile_id
  from public.profiles p
  where p.id = p_user_id
    and p.app_role = 'resident'::public.app_role
    and p.account_status = 'active'::public.account_status
  for update;
  if v_profile_id is null then raise exception 'active_resident_required'; end if;

  -- The one-active-Unit index guarantees at most one source membership.
  select m.residential_units_id into v_source_unit_id
  from public.unit_memberships m
  where m.profiles_id = v_profile_id and m.is_active
  limit 1;

  -- Lock source and destination Units in a stable order before changing either.
  perform 1
  from public.residential_units u
  where u.residential_units_id = p_residential_units_id
     or u.residential_units_id = v_source_unit_id
  order by u.residential_units_id
  for update;

  perform 1 from public.residential_units
  where residential_units_id = p_residential_units_id and is_active;
  if not found then raise exception 'unit_not_found_or_inactive'; end if;

  if v_source_unit_id = p_residential_units_id then
    return 'member';
  end if;

  if v_source_unit_id is not null then
    select * into v_source_unit
    from public.residential_units
    where residential_units_id = v_source_unit_id;
    if not found then raise exception 'source_unit_not_found'; end if;
  end if;

  -- Global workflow lock order: Unit -> Parcel -> Share -> OTP credential.
  -- Admin removal and OTP verification use the same Parcel-before-Share order.
  perform 1
  from public.parcels p
  where exists (
    select 1 from public.parcel_recipients r
    where r.parcels_id = p.parcels_id and r.profiles_id = v_profile_id
  )
  or exists (
    select 1
    from public.parcel_shares s
    join public.parcel_share_owners o on o.parcel_shares_id = s.parcel_shares_id
    join public.parcel_share_recipients d on d.parcel_shares_id = s.parcel_shares_id
    where s.parcels_id = p.parcels_id and s.revoked_at is null
      and (o.profiles_id = v_profile_id or d.profiles_id = v_profile_id)
  )
  or exists (
    select 1 from public.parcel_collection_credentials c
    where c.parcels_id = p.parcels_id and c.profiles_id = v_profile_id
      and c.used_at is null and c.revoked_at is null
  )
  order by p.parcels_id
  for update;

  -- Revoke every active Owner/Delegate grant involving this Resident and
  -- notify the other participant. Keep the share and its parties as history.
  for v_share in
    select s.parcel_shares_id, s.parcels_id,
           o.profiles_id as owner_profiles_id,
           d.profiles_id as delegate_profiles_id
    from public.parcel_shares s
    join public.parcel_share_owners o on o.parcel_shares_id = s.parcel_shares_id
    join public.parcel_share_recipients d on d.parcel_shares_id = s.parcel_shares_id
    where s.revoked_at is null
      and (o.profiles_id = v_profile_id or d.profiles_id = v_profile_id)
    order by s.parcel_shares_id
    for update of s
  loop
    update public.parcel_shares
    set revoked_at = now()
    where parcel_shares_id = v_share.parcel_shares_id;

    v_other_profiles_id := case
      when v_share.owner_profiles_id = v_profile_id then v_share.delegate_profiles_id
      else v_share.owner_profiles_id
    end;

    insert into public.parcel_notifications(
      parcels_id, profiles_id, notification_type, title, message
    )
    values (
      v_share.parcels_id, v_other_profiles_id, 'parcel_share_revoked',
      'Parcel sharing ended',
      'Parcel access changed because a Resident Unit membership changed. Open CVPMS to review your parcel access.'
    );
    v_revoked_shares := v_revoked_shares + 1;
  end loop;

  -- Revoke the departing Resident's own credentials and every credential
  -- belonging to a Parcel for which this Resident is the Owner.
  update public.parcel_collection_credentials c
  set revoked_at = now()
  where c.revoked_at is null and c.used_at is null
    and (
      c.profiles_id = v_profile_id
      or c.parcels_id in (
        select r.parcels_id from public.parcel_recipients r
        where r.profiles_id = v_profile_id
      )
    );
  get diagnostics v_revoked_credentials = row_count;

  -- A pending Parcel cannot remain assigned to a Resident who has left its
  -- Unit. Remove only the current recipient link; preserve the name snapshot
  -- and all completed/returned Parcel history for audit purposes.
  if v_source_unit_id is not null then
    with unassigned_parcels as (
      delete from public.parcel_recipients r
      using public.parcels p
      where r.parcels_id = p.parcels_id
        and r.profiles_id = v_profile_id
        and p.residential_units_id = v_source_unit_id
        and p.status in ('received'::public.parcel_status, 'notified'::public.parcel_status)
      returning r.parcels_id
    )
    update public.parcels p
    set status = 'received'::public.parcel_status,
        notified_at = null,
        updated_at = now()
    from unassigned_parcels u
    where p.parcels_id = u.parcels_id;
    get diagnostics v_unassigned_parcels = row_count;
  end if;

  update public.unit_memberships
  set is_active = false
  where profiles_id = v_profile_id and is_active;

  insert into public.unit_memberships(residential_units_id, profiles_id, is_active, joined_at)
  values (p_residential_units_id, v_profile_id, true, now())
  on conflict (residential_units_id, profiles_id) do update
    set is_active = true, joined_at = now();

  -- A departing Resident knows the old Unit key. Invalidate it. If the source
  -- Unit is active and had an active key, issue a replacement for the remaining
  -- household members; if the Unit/key was already disabled, do not reactivate it.
  if v_source_unit_id is not null then
    update app_private.registration_access_keys
    set is_active = false
    where residential_units_id = v_source_unit_id and is_active;
    get diagnostics v_source_keys_revoked = row_count;

    if v_source_unit.is_active and v_source_keys_revoked > 0 then
      loop
        v_new_key := encode(extensions.gen_random_bytes(16), 'hex');
        exit when not exists (
          select 1 from app_private.registration_access_keys k
          where k.is_active and extensions.crypt(v_new_key, k.key_hash) = k.key_hash
        );
      end loop;

      insert into app_private.registration_access_keys(
        residential_units_id, key_hash, key_value, label, is_active
      )
      values (
        v_source_unit_id,
        extensions.crypt(v_new_key, extensions.gen_salt('bf')),
        v_new_key,
        concat_ws(' / ', v_source_unit.block_name, v_source_unit.floor_label, v_source_unit.unit_number),
        true
      );
      v_source_key_rotated := true;
    end if;
  end if;

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    v_profile_id, 'resident_unit_changed', 'residential_unit', p_residential_units_id::text,
    jsonb_build_object(
      'previous_residential_units_id', v_source_unit_id,
      'residential_units_id', p_residential_units_id,
      'unassigned_parcels', v_unassigned_parcels,
      'revoked_shares', v_revoked_shares,
      'revoked_credentials', v_revoked_credentials,
      'source_unit_keys_revoked', v_source_keys_revoked,
      'source_unit_key_rotated', v_source_key_rotated
    )
  );

  return 'member';
end;
$function$;

revoke all on function public.resident_change_unit_after_key(uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.resident_change_unit_after_key(uuid, uuid)
  to service_role;

create or replace function public.resident_generate_parcel_collection_otp(p_parcels_id uuid)
returns table(collection_otp text, otp_expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_profile_id uuid := (select app_private.current_profile_id());
  v_unit_id uuid;
  v_owner_profiles_id uuid;
  v_active_share_id uuid;
  v_notification_type text;
  v_notification_title text;
  v_notification_intro text;
begin
  if v_profile_id is null or not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;

  -- Lock the Parcel before its share/credential, matching Unit-transfer and Guard
  -- verification lock order. A concurrent re-assignment cannot change the Owner
  -- underneath this workflow.
  select p.residential_units_id into v_unit_id
  from public.parcels p
  where p.parcels_id = p_parcels_id
    and p.status in ('received'::public.parcel_status, 'notified'::public.parcel_status)
  for update;
  if not found then raise exception 'parcel_not_available_for_collection'; end if;

  select r.profiles_id into v_owner_profiles_id
  from public.parcel_recipients r
  where r.parcels_id = p_parcels_id;
  if not found or v_owner_profiles_id is null then
    raise exception 'parcel_has_no_owner';
  end if;

  if v_profile_id = v_owner_profiles_id then
    v_notification_type := 'parcel_received';
    v_notification_title := 'Parcel received';
    v_notification_intro := 'Your personal Parcel collection code has been refreshed.';
  else
    -- Lock all active matching share grants before writing the Delegate credential.
    -- This serializes OTP generation with Owner revocation and Unit transfer.
    select s.parcel_shares_id into v_active_share_id
    from public.parcel_shares s
    join public.parcel_share_owners so
      on so.parcel_shares_id = s.parcel_shares_id
     and so.profiles_id = v_owner_profiles_id
    join public.parcel_share_recipients sr
      on sr.parcel_shares_id = s.parcel_shares_id
     and sr.profiles_id = v_profile_id
    join public.unit_memberships m
      on m.profiles_id = v_profile_id
     and m.residential_units_id = v_unit_id
     and m.is_active
    where s.parcels_id = p_parcels_id and s.revoked_at is null
    order by s.parcel_shares_id
    for update of s;
    if not found then
      raise exception 'parcel_owner_or_active_delegate_required';
    end if;
    v_notification_type := 'parcel_shared';
    v_notification_title := 'Parcel shared with you';
    v_notification_intro := 'Your personal Delegate collection code has been refreshed.';
  end if;

  return query
  select issued.collection_otp, issued.otp_expires_at
  from app_private.issue_parcel_collection_otp_notification(
    p_parcels_id,
    v_profile_id,
    v_profile_id,
    v_notification_type,
    v_notification_title,
    v_notification_intro
  ) issued;
end;
$function$;

revoke all on function public.resident_generate_parcel_collection_otp(uuid)
  from public, anon;
grant execute on function public.resident_generate_parcel_collection_otp(uuid)
  to authenticated;


create or replace function public.guard_verify_parcel_collection_otp(
  p_parcels_id uuid,
  p_collector_profiles_id uuid,
  p_otp text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_cred public.parcel_collection_credentials%rowtype;
  v_parcel public.parcels%rowtype;
  v_owner_profiles_id uuid;
  v_collection_id uuid;
  v_guard_profiles_id uuid := (select app_private.current_profile_id());
  v_share_rows_locked boolean := false;
  v_next_attempt integer;
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;
  if v_guard_profiles_id is null then
    raise exception 'guard_profile_not_found';
  end if;

  -- Keep the global lock order Parcel -> Share -> OTP credential.
  select * into v_parcel
  from public.parcels
  where parcels_id = p_parcels_id
  for update;
  if not found then raise exception 'parcel_not_found'; end if;
  if v_parcel.status = 'collected'::public.parcel_status then
    raise exception 'parcel_already_collected';
  end if;

  select r.profiles_id into v_owner_profiles_id
  from public.parcel_recipients r
  where r.parcels_id = p_parcels_id;
  if not found or v_owner_profiles_id is null then
    raise exception 'parcel_has_no_owner';
  end if;

  if p_collector_profiles_id <> v_owner_profiles_id then
    -- Lock matching active and revoked share history before locking the credential.
    -- Checking revoked credentials after this lock preserves credential_revoked
    -- semantics while preventing a share-revocation/OTP-verification race.
    perform 1
    from public.parcel_shares s
    join public.parcel_share_owners so
      on so.parcel_shares_id = s.parcel_shares_id
     and so.profiles_id = v_owner_profiles_id
    join public.parcel_share_recipients sr
      on sr.parcel_shares_id = s.parcel_shares_id
     and sr.profiles_id = p_collector_profiles_id
    where s.parcels_id = p_parcels_id
    order by s.parcel_shares_id
    for update of s;
    v_share_rows_locked := found;
  end if;

  select * into v_cred
  from public.parcel_collection_credentials
  where parcels_id = p_parcels_id
    and profiles_id = p_collector_profiles_id
  for update;
  if not found then raise exception 'credential_not_found'; end if;
  if v_cred.revoked_at is not null then raise exception 'credential_revoked'; end if;
  if v_cred.used_at is not null then raise exception 'otp_already_used'; end if;
  if v_cred.expires_at <= now() then raise exception 'otp_expired'; end if;
  if v_cred.locked_until is not null and v_cred.locked_until > now() then
    raise exception 'otp_temporarily_locked';
  end if;

  if not exists (
    select 1 from public.profiles p
    join public.unit_memberships m on m.profiles_id = p.profiles_id
    where p.profiles_id = p_collector_profiles_id
      and p.app_role = 'resident'::public.app_role
      and p.account_status = 'active'::public.account_status
      and m.residential_units_id = v_parcel.residential_units_id
      and m.is_active
  ) then
    raise exception 'collector_not_active_member_of_parcel_unit';
  end if;

  if p_collector_profiles_id <> v_owner_profiles_id
     and (
       not v_share_rows_locked
       or not exists (
         select 1
         from public.parcel_shares s
         join public.parcel_share_owners so
           on so.parcel_shares_id = s.parcel_shares_id
          and so.profiles_id = v_owner_profiles_id
         join public.parcel_share_recipients sr
           on sr.parcel_shares_id = s.parcel_shares_id
          and sr.profiles_id = p_collector_profiles_id
         where s.parcels_id = p_parcels_id
           and s.revoked_at is null
       )
     ) then
    raise exception 'collector_not_owner_or_active_delegate';
  end if;

  if p_otp is null or p_otp !~ '^[0-9]{6}$'
     or extensions.crypt(p_otp, v_cred.otp_hash) <> v_cred.otp_hash then
    v_next_attempt := case
      when v_cred.locked_until is not null and v_cred.locked_until <= now()
        then 1
      else least(v_cred.failed_attempts + 1, 5)
    end;
    update public.parcel_collection_credentials
    set failed_attempts = v_next_attempt,
        locked_until = case
          when v_next_attempt >= 5 then now() + interval '15 minutes'
          else null
        end
    where parcel_collection_credentials_id = v_cred.parcel_collection_credentials_id;
    return null;
  end if;

  update public.parcel_collection_credentials
  set used_at = now()
  where parcel_collection_credentials_id = v_cred.parcel_collection_credentials_id;

  update public.parcel_collection_credentials
  set revoked_at = now()
  where parcels_id = p_parcels_id
    and parcel_collection_credentials_id <> v_cred.parcel_collection_credentials_id
    and used_at is null
    and revoked_at is null;

  update public.parcels
  set status = 'collected'::public.parcel_status,
      updated_at = now()
  where parcels_id = p_parcels_id;

  insert into public.parcel_collections as inserted_collection(parcels_id)
  values (p_parcels_id)
  returning inserted_collection.parcel_collections_id into v_collection_id;

  insert into public.parcel_collection_collectors(parcel_collections_id, profiles_id)
  values (v_collection_id, p_collector_profiles_id);
  insert into public.parcel_collection_verifiers(parcel_collections_id, profiles_id, verified_at)
  values (v_collection_id, v_guard_profiles_id, now());

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    v_guard_profiles_id,
    'parcel_collected_by_authorized_resident',
    'parcel',
    p_parcels_id::text,
    jsonb_build_object('collector_profiles_id', p_collector_profiles_id)
  );

  return v_collection_id;
end;
$function$;

revoke all on function public.guard_verify_parcel_collection_otp(uuid, uuid, text)
  from public, anon;
grant execute on function public.guard_verify_parcel_collection_otp(uuid, uuid, text)
  to authenticated;


notify pgrst, 'reload schema';
commit;
