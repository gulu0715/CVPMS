-- Keep exactly one Resident visitor pre-approval RPC.
-- Phone, vehicle plate and notes are optional at the API boundary as well as in storage.
-- Required inputs remain Unit, visitor name, expected time and expiry.
drop function if exists public.resident_create_visitor_preapproval(uuid,text,text,timestamptz,timestamptz,text);
drop function if exists public.resident_create_visitor_preapproval(uuid,text,text,text,timestamptz,timestamptz,text);
drop function if exists public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text);

create function public.resident_create_visitor_preapproval(
  p_unit_id uuid,
  p_visitor_name text,
  p_expected_at timestamptz,
  p_expires_at timestamptz,
  p_visitor_phone text default null,
  p_vehicle_no text default null,
  p_notes text default null
)
returns table(preapproval_id uuid, qr_token text, qr_expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_id uuid;
  v_token text;
begin
  if not (select app_private.is_active_resident())
     or not (select app_private.is_unit_member(p_unit_id)) then
    raise exception 'unit_membership_required';
  end if;

  if p_expires_at <= now() or p_expires_at <= p_expected_at then
    raise exception 'invalid_expiry';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');

  insert into public.visitor_pre_approvals(
    unit_id, created_by, visitor_name, visitor_phone, visitor_vehicle_no,
    expected_at, expires_at, status, notes
  )
  values (
    p_unit_id, (select auth.uid()), trim(p_visitor_name),
    nullif(trim(p_visitor_phone), ''), nullif(trim(p_vehicle_no), ''),
    p_expected_at, p_expires_at, 'approved', p_notes
  )
  returning id into v_id;

  insert into public.visitor_passes(preapproval_id, token_hash, expires_at)
  values (v_id, encode(extensions.digest(v_token, 'sha256'), 'hex'), p_expires_at);

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'visitor_preapproval_created', 'visitor_preapproval', v_id::text);

  return query select v_id, v_token, p_expires_at;
end;
$function$;

revoke all on function public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text) from public;
revoke all on function public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text) from anon;
grant execute on function public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text) to authenticated, service_role;

notify pgrst, 'reload schema';
