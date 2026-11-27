-- Serialize Resident Visitor PreApproval creation with Admin Unit deactivation.
-- Both workflows lock the Unit row before touching VisitorPreApprovals. If a
-- disable wins, a waiting create rechecks is_active and cannot add a live pass.
begin;

create or replace function public.resident_create_visitor_preapproval(
  p_residential_units_id uuid,
  p_visitor_name text,
  p_expected_at timestamptz,
  p_expires_at timestamptz,
  p_visitor_phone text default null,
  p_vehicle_no text default null,
  p_notes text default null
)
returns table(visitor_pre_approvals_id uuid, qr_token text, qr_expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_id uuid;
  v_token text;
  v_profile_id uuid := (select app_private.current_profile_id());
begin
  if v_profile_id is null or not (select app_private.is_active_resident()) then
    raise exception 'unit_membership_required';
  end if;

  -- Profile/Membership locks serialize this operation with Admin removal and
  -- Resident Unit changes. The membership predicate is evaluated again after
  -- any wait, so a departed Resident cannot create a pass using a stale read.
  perform 1
  from public.profiles p
  join public.unit_memberships m on m.profiles_id = p.profiles_id
  where p.profiles_id = v_profile_id
    and p.app_role = 'resident'::public.app_role
    and p.account_status = 'active'::public.account_status
    and m.residential_units_id = p_residential_units_id
    and m.is_active
  for update of p, m;

  if not found then
    raise exception 'unit_membership_required';
  end if;

  -- Match admin_update_unit's Unit-first lock order. FOR UPDATE also forces
  -- PostgreSQL to re-evaluate the is_active predicate after waiting on a
  -- concurrent Unit deactivation.
  perform 1
  from public.residential_units ru
  where ru.residential_units_id = p_residential_units_id
    and ru.is_active
  for update;

  if not found then
    raise exception 'unit_not_found_or_inactive';
  end if;

  if nullif(trim(p_visitor_name), '') is null then
    raise exception 'visitor_name_required';
  end if;
  if p_expected_at is null
     or p_expires_at is null
     or p_expires_at <= now()
     or p_expires_at <= p_expected_at then
    raise exception 'invalid_expiry';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');

  insert into public.visitor_pre_approvals as inserted_preapproval(
    residential_units_id, profiles_id, visitor_name, visitor_phone,
    visitor_vehicle_no, expected_at, expires_at, status, notes
  )
  values (
    p_residential_units_id, v_profile_id, trim(p_visitor_name),
    nullif(trim(p_visitor_phone), ''), nullif(trim(p_vehicle_no), ''),
    p_expected_at, p_expires_at, 'approved', nullif(trim(p_notes), '')
  )
  returning inserted_preapproval.visitor_pre_approvals_id into v_id;

  insert into public.visitor_passes(visitor_pre_approvals_id, token_hash, expires_at)
  values (
    v_id,
    encode(extensions.digest(v_token, 'sha256'), 'hex'),
    p_expires_at
  );

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_profile_id, 'visitor_preapproval_created', 'visitor_pre_approval', v_id::text);

  return query select v_id, v_token, p_expires_at;
end;
$function$;

revoke all on function public.resident_create_visitor_preapproval(uuid, text, timestamptz, timestamptz, text, text, text)
  from public, anon;
grant execute on function public.resident_create_visitor_preapproval(uuid, text, timestamptz, timestamptz, text, text, text)
  to authenticated;

notify pgrst, 'reload schema';
commit;
