-- CVPMS 23-entity RLS hardening and read-model cleanup.
-- Suspended/non-Resident accounts cannot read Resident-private data.
-- Parcel-share visibility is Owner history or the current Delegate's active grant.

begin;

drop policy if exists memberships_read_related on public.unit_memberships;
create policy memberships_read_related on public.unit_memberships
for select to authenticated
using (
  (
    (select app_private.is_active_resident())
    and profiles_id = (select app_private.current_profile_id())
  )
  or (select app_private.is_admin())
  or (select app_private.is_guard())
  or (
    (select app_private.is_active_resident())
    and (select app_private.is_unit_member(residential_units_id))
  )
);

drop policy if exists preapprovals_read_related on public.visitor_pre_approvals;
create policy preapprovals_read_related on public.visitor_pre_approvals
for select to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or (
    (select app_private.is_active_resident())
    and (
      profiles_id = (select app_private.current_profile_id())
      or (select app_private.is_unit_member(residential_units_id))
    )
  )
);

drop policy if exists passes_read_staff_or_owner on public.visitor_passes;
create policy passes_read_staff_or_owner on public.visitor_passes
for select to authenticated
using (
  (select app_private.is_admin())
  or (select app_private.is_guard())
  or (
    (select app_private.is_active_resident())
    and exists (
      select 1
      from public.visitor_pre_approvals v
      where v.visitor_pre_approvals_id = visitor_passes.visitor_pre_approvals_id
        and v.profiles_id = (select app_private.current_profile_id())
    )
  )
);

drop policy if exists parcel_shares_read_related on public.parcel_shares;
create policy parcel_shares_read_related on public.parcel_shares
for select to authenticated
using (
  (select app_private.is_active_resident())
  and (select app_private.can_access_parcel(parcel_shares.parcels_id, (select auth.uid())))
  and (
    exists (
      select 1
      from public.parcel_share_owners owner_link
      where owner_link.parcel_shares_id = parcel_shares.parcel_shares_id
        and owner_link.profiles_id = (select app_private.current_profile_id())
    )
    or (
      parcel_shares.revoked_at is null
      and exists (
        select 1
        from public.parcel_share_recipients delegate_link
        where delegate_link.parcel_shares_id = parcel_shares.parcel_shares_id
          and delegate_link.profiles_id = (select app_private.current_profile_id())
      )
    )
  )
);

drop policy if exists notifications_read_own on public.parcel_notifications;
create policy notifications_read_own on public.parcel_notifications
for select to authenticated
using (
  (select app_private.is_active_resident())
  and profiles_id = (select app_private.current_profile_id())
);

drop policy if exists notifications_update_own on public.parcel_notifications;
create policy notifications_update_own on public.parcel_notifications
for update to authenticated
using (
  (select app_private.is_active_resident())
  and profiles_id = (select app_private.current_profile_id())
)
with check (
  (select app_private.is_active_resident())
  and profiles_id = (select app_private.current_profile_id())
);

-- Unit deactivation cancels active visitor passes and records a dedicated audit event.
drop function if exists public.admin_update_unit(uuid, text, text, text, boolean);
create function public.admin_update_unit(
  p_residential_units_id uuid,
  p_block_name text,
  p_unit_number text,
  p_floor_label text,
  p_is_active boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_was_active boolean;
  v_cancelled_preapprovals integer := 0;
  v_admin_profiles_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_admin()) then raise exception 'admin_required'; end if;

  select is_active into v_was_active
  from public.residential_units
  where residential_units_id = p_residential_units_id
  for update;
  if not found then raise exception 'unit_not_found'; end if;

  update public.residential_units
  set block_name = trim(p_block_name),
      unit_number = trim(p_unit_number),
      floor_label = nullif(trim(p_floor_label), ''),
      is_active = p_is_active,
      updated_at = now()
  where residential_units_id = p_residential_units_id;

  if v_was_active and not p_is_active then
    update public.visitor_pre_approvals
    set status = 'cancelled', updated_at = now()
    where residential_units_id = p_residential_units_id
      and status in ('pending'::public.preapproval_status, 'approved'::public.preapproval_status);
    get diagnostics v_cancelled_preapprovals = row_count;

    insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
    values (
      v_admin_profiles_id,
      'unit_visitor_passes_invalidated',
      'residential_unit',
      p_residential_units_id::text,
      jsonb_build_object('cancelled_preapprovals', v_cancelled_preapprovals)
    );
  end if;

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    v_admin_profiles_id,
    'unit_updated',
    'residential_unit',
    p_residential_units_id::text,
    jsonb_build_object('is_active', p_is_active, 'cancelled_preapprovals', v_cancelled_preapprovals)
  );
end;
$function$;
revoke all on function public.admin_update_unit(uuid, text, text, text, boolean) from public, anon;
grant execute on function public.admin_update_unit(uuid, text, text, text, boolean) to authenticated;

-- The Household module has independent accounts and shared Unit access, not invitations.
create or replace function public.resident_get_household_overview()
returns jsonb
language plpgsql
security definer
set search_path = ''
stable
as $function$
declare
  v_profile_id uuid := (select app_private.current_profile_id());
  v_auth_id uuid := (select auth.uid());
  v_units jsonb;
  v_members jsonb;
begin
  if v_profile_id is null or not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', u.residential_units_id,
        'residential_units_id', u.residential_units_id,
        'block_name', u.block_name,
        'unit_number', u.unit_number,
        'floor_label', u.floor_label,
        'unit_code', concat_ws('-', u.block_name, u.floor_label, u.unit_number),
        'is_active', u.is_active
      ) order by u.block_name, u.floor_label, u.unit_number
    ),
    '[]'::jsonb
  )
  into v_units
  from public.unit_memberships m
  join public.residential_units u on u.residential_units_id = m.residential_units_id
  where m.profiles_id = v_profile_id and m.is_active;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'user_id', p.id,
        'profiles_id', p.profiles_id,
        'unit_id', m.residential_units_id,
        'residential_units_id', m.residential_units_id,
        'display_name', p.full_name,
        'full_name', p.full_name
      ) order by p.full_name
    ),
    '[]'::jsonb
  )
  into v_members
  from public.unit_memberships mine
  join public.unit_memberships m
    on m.residential_units_id = mine.residential_units_id and m.is_active
  join public.profiles p on p.profiles_id = m.profiles_id
  where mine.profiles_id = v_profile_id
    and mine.is_active
    and m.profiles_id <> v_profile_id
    and p.app_role = 'resident'
    and p.account_status = 'active';

  return jsonb_build_object(
    'user_id', v_auth_id,
    'profiles_id', v_profile_id,
    'units', v_units,
    'members', v_members
  );
end;
$function$;
revoke all on function public.resident_get_household_overview() from public, anon;
grant execute on function public.resident_get_household_overview() to authenticated;

notify pgrst, 'reload schema';
commit;
