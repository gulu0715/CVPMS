-- Serialize Guard QR validation with Resident reissue/cancellation.
-- All three lifecycle operations lock VisitorPreApproval -> VisitorPass.
-- The initial token lookup is intentionally non-locking; the token is checked
-- again after both lifecycle rows have been locked to reject a stale QR after
-- a concurrent reissue.

begin;

create or replace function public.guard_validate_visitor_qr(p_qr_token text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_preapproval_id uuid;
  v_pre public.visitor_pre_approvals%rowtype;
  v_pass public.visitor_passes%rowtype;
  v_record uuid;
  v_guard_profile_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;
  if v_guard_profile_id is null then
    raise exception 'guard_profile_not_found';
  end if;

  -- Resolve the parent identity without taking a Pass lock. Reissue and cancel
  -- both lock the parent PreApproval before the child Pass, so validation must
  -- acquire those same locks in the same order.
  select vp.visitor_pre_approvals_id
  into v_preapproval_id
  from public.visitor_passes vp
  where vp.token_hash = encode(extensions.digest(p_qr_token, 'sha256'), 'hex');

  if v_preapproval_id is null then
    raise exception 'qr_invalid_expired_or_used';
  end if;

  select vpa.*
  into v_pre
  from public.visitor_pre_approvals vpa
  where vpa.visitor_pre_approvals_id = v_preapproval_id
  for update;

  if not found
     or v_pre.status <> 'approved'
     or v_pre.expires_at <= now() then
    raise exception 'preapproval_not_approved';
  end if;

  if not exists (
    select 1
    from public.residential_units ru
    where ru.residential_units_id = v_pre.residential_units_id
      and ru.is_active
  ) then
    raise exception 'unit_inactive';
  end if;

  -- Lock the Pass only after its parent. Recheck the supplied token because
  -- another transaction may have reissued it after the initial lookup.
  select vp.*
  into v_pass
  from public.visitor_passes vp
  where vp.visitor_pre_approvals_id = v_preapproval_id
  for update;

  if not found
     or v_pass.token_hash <> encode(extensions.digest(p_qr_token, 'sha256'), 'hex')
     or v_pass.used_at is not null
     or v_pass.expires_at <= now() then
    raise exception 'qr_invalid_expired_or_used';
  end if;

  update public.visitor_passes
  set used_at = now()
  where visitor_passes_id = v_pass.visitor_passes_id;

  insert into public.visitor_records as inserted_record(
    visitor_pre_approvals_id, residential_units_id, visitor_name, visitor_phone,
    visitor_vehicle_no, entry_method, status, notes
  )
  values (
    v_pre.visitor_pre_approvals_id, v_pre.residential_units_id, v_pre.visitor_name,
    v_pre.visitor_phone, v_pre.visitor_vehicle_no, 'qr', 'checked_in', v_pre.notes
  )
  returning inserted_record.visitor_records_id into v_record;

  insert into public.visitor_record_check_ins(visitor_records_id, profiles_id, checked_in_at)
  values (v_record, v_guard_profile_id, now());

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (v_guard_profile_id, 'visitor_qr_validated', 'visitor_record', v_record::text);

  return v_record;
end;
$function$;

revoke all on function public.guard_validate_visitor_qr(text) from public, anon;
grant execute on function public.guard_validate_visitor_qr(text) to authenticated;

notify pgrst, 'reload schema';
commit;
