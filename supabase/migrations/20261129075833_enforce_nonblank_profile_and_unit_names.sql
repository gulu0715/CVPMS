-- Require a non-whitespace Profile Display Name for every account.
-- Existing records were checked and contain a nonblank full_name.
alter table public.profiles
  add constraint profiles_full_name_not_blank_check
  check (nullif(btrim(full_name), '') is not null);

-- Enforce the Unit identity fields in the Admin update RPC as well as the
-- Android API client. Floor Label remains optional.
create or replace function public.admin_update_unit(
  p_residential_units_id uuid,
  p_block_name text,
  p_unit_number text,
  p_floor_label text,
  p_is_active boolean
)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_was_active boolean;
  v_cancelled_preapprovals integer := 0;
  v_admin_profiles_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  if nullif(trim(p_block_name), '') is null
     or nullif(trim(p_unit_number), '') is null then
    raise exception 'unit_details_required';
  end if;

  select is_active into v_was_active
  from public.residential_units
  where residential_units_id = p_residential_units_id
  for update;
  if not found then
    raise exception 'unit_not_found';
  end if;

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
      and status in (
        'pending'::public.preapproval_status,
        'approved'::public.preapproval_status
      );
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
    jsonb_build_object(
      'is_active', p_is_active,
      'cancelled_preapprovals', v_cancelled_preapprovals
    )
  );
end;
$function$;
