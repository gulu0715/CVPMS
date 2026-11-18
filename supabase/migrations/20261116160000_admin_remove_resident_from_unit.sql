-- Safely remove one Resident's membership from one Unit without deleting
-- the Resident Auth account or historical records.
--
-- Pending parcels owned by the removed Resident are returned to the staff-only
-- unassigned queue. Active shares and unused collection credentials tied to
-- the removed Resident / Unit are revoked. The Unit Access Key is rotated in
-- the same transaction so the removed Resident cannot rejoin with the old key.

create or replace function public.admin_remove_resident_from_unit(
  p_user_id uuid,
  p_unit_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_role public.app_role;
  v_unit_active boolean;
  v_share record;
  v_notice_user uuid;
  v_new_key text;
  v_revoked_shares integer := 0;
  v_revoked_credentials integer := 0;
  v_unassigned_parcels integer := 0;
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  select p.app_role
    into v_role
  from public.profiles p
  where p.id = p_user_id
  for update;

  if not found then
    raise exception 'resident_profile_not_found';
  end if;
  if v_role <> 'resident'::public.app_role then
    raise exception 'resident_account_required';
  end if;

  select u.is_active
    into v_unit_active
  from public.residential_units u
  where u.id = p_unit_id
  for update;

  if not found then
    raise exception 'unit_not_found';
  end if;

  perform 1
  from public.unit_memberships m
  where m.user_id = p_user_id
    and m.unit_id = p_unit_id
    and m.is_active
  for update;

  if not found then
    raise exception 'active_unit_membership_not_found';
  end if;

  -- Lock affected parcels first so share / collection operations cannot race
  -- with this membership removal.
  perform 1
  from public.parcels p
  where p.unit_id = p_unit_id
    and (
      p.recipient_user_id = p_user_id
      or exists (
        select 1
        from public.parcel_shares s
        where s.parcel_id = p.id
          and s.status = 'active'
          and (s.owner_user_id = p_user_id or s.shared_with_user_id = p_user_id)
      )
    )
  order by p.id
  for update;

  -- Revoke all active shares on this Unit involving the removed Resident and
  -- notify the other participant. The share rows remain as audit history.
  for v_share in
    select s.id, s.parcel_id, s.owner_user_id, s.shared_with_user_id
    from public.parcel_shares s
    join public.parcels p on p.id = s.parcel_id
    where p.unit_id = p_unit_id
      and s.status = 'active'
      and (s.owner_user_id = p_user_id or s.shared_with_user_id = p_user_id)
    order by s.id
    for update of s
  loop
    update public.parcel_shares
       set status = 'revoked',
           revoked_at = now()
     where id = v_share.id;

    v_notice_user := case
      when v_share.owner_user_id = p_user_id then v_share.shared_with_user_id
      else v_share.owner_user_id
    end;

    insert into public.parcel_notifications(
      parcel_id, recipient_user_id, notification_type, title, message
    )
    values (
      v_share.parcel_id,
      v_notice_user,
      'parcel_share_revoked',
      'Parcel sharing ended',
      'Parcel access changed because a Resident Unit membership changed. Open CVPMS to review your parcel access.'
    );

    v_revoked_shares := v_revoked_shares + 1;
  end loop;

  -- Revoke every unused credential issued to this Resident in this Unit and
  -- every unused credential on parcels they own in this Unit, regardless of
  -- current parcel status. Used credentials remain as collection history.
  update public.parcel_collection_credentials c
     set revoked_at = now()
   where c.revoked_at is null
     and c.used_at is null
     and (
       (
         c.authorized_user_id = p_user_id
         and c.parcel_id in (
           select p.id
           from public.parcels p
           where p.unit_id = p_unit_id
         )
       )
       or c.parcel_id in (
         select p.id
         from public.parcels p
         where p.unit_id = p_unit_id
           and p.recipient_user_id = p_user_id
       )
     );
  get diagnostics v_revoked_credentials = row_count;

  -- Pending parcels are not deleted: they return to the staff-only queue for
  -- explicit reassignment. The non-null recipient_name column uses this
  -- canonical unassigned label while recipient_user_id becomes NULL.
  update public.parcels
     set recipient_user_id = null,
         recipient_name = 'Unassigned',
         status = 'received'::public.parcel_status,
         notified_at = null,
         updated_at = now()
   where unit_id = p_unit_id
     and recipient_user_id = p_user_id
     and status in ('received'::public.parcel_status, 'notified'::public.parcel_status);
  get diagnostics v_unassigned_parcels = row_count;

  update public.unit_memberships
     set is_active = false
   where user_id = p_user_id
     and unit_id = p_unit_id
     and is_active;

  if not found then
    raise exception 'active_unit_membership_not_found';
  end if;

  -- A removed member may already know the shared Unit key. Rotate it for an
  -- active Unit; an inactive Unit's key is simply revoked until reactivation.
  if v_unit_active then
    v_new_key := public.admin_rotate_unit_access_key(p_unit_id);
  else
    update app_private.registration_access_keys
       set is_active = false
     where unit_id = p_unit_id
       and is_active;
    v_new_key := null;
  end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    (select auth.uid()),
    'resident_removed_from_unit',
    'unit_membership',
    p_user_id::text,
    jsonb_build_object(
      'unit_id', p_unit_id,
      'resident_user_id', p_user_id,
      'unassigned_parcels', v_unassigned_parcels,
      'revoked_shares', v_revoked_shares,
      'revoked_credentials', v_revoked_credentials,
      'unit_key_rotated', v_new_key is not null,
      'unit_key_revoked', not v_unit_active
    )
  );

  return jsonb_build_object(
    'unit_access_key', v_new_key,
    'unit_key_revoked', not v_unit_active,
    'unassigned_parcels', v_unassigned_parcels,
    'revoked_shares', v_revoked_shares,
    'revoked_credentials', v_revoked_credentials,
    'membership_status', 'inactive'
  );
end;
$function$;

revoke all on function public.admin_remove_resident_from_unit(uuid, uuid) from public, anon;
grant execute on function public.admin_remove_resident_from_unit(uuid, uuid) to authenticated;
