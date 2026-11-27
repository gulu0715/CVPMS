-- Secure Resident self-service Unit changes.
-- Leaving a Unit invalidates its old registration key, revokes individual Parcel
-- grants, and returns any still-pending parcels owned by the departing Resident
-- to the Guard's unassigned queue. Completed Parcel history remains intact.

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

comment on function public.resident_change_unit_after_key(uuid, uuid) is
'Service-role-only Resident Unit change. Invalidates the source Unit registration key, revokes active Parcel shares and unused credentials, unassigns pending Parcels owned in the source Unit, preserves completed history, and assigns the Resident to the destination Unit.';

notify pgrst, 'reload schema';
commit;
