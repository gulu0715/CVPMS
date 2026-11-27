-- Fix PL/pgSQL name resolution in the normalized Visitor QR reissue RPC.
-- The RETURNS TABLE output column shares its name with the parent table column,
-- so the SELECT must qualify every column reference with the table alias.
create or replace function public.resident_regenerate_visitor_pass(p_visitor_pre_approvals_id uuid)
returns table(visitor_pre_approvals_id uuid, qr_token text, qr_expires_at timestamptz)
language plpgsql security definer set search_path = ''
as $function$
declare
  v_pre public.visitor_pre_approvals%rowtype;
  v_pass public.visitor_passes%rowtype;
  v_token text;
  v_profile_id uuid := (select app_private.current_profile_id());
begin
  if v_profile_id is null or not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;

  select vpa.* into v_pre
  from public.visitor_pre_approvals as vpa
  where vpa.visitor_pre_approvals_id = p_visitor_pre_approvals_id
    and vpa.profiles_id = v_profile_id
  for update;

  if not found then
    raise exception 'preapproval_not_reissuable';
  end if;

  if not exists (
    select 1
    from public.residential_units as ru
    where ru.residential_units_id = v_pre.residential_units_id
      and ru.is_active
  ) then
    raise exception 'unit_not_found_or_inactive';
  end if;

  if v_pre.status <> 'approved' or v_pre.expires_at <= now() then
    raise exception 'preapproval_not_reissuable';
  end if;

  select vp.* into v_pass
  from public.visitor_passes as vp
  where vp.visitor_pre_approvals_id = p_visitor_pre_approvals_id
  for update;

  if not found or v_pass.used_at is not null or v_pass.expires_at <= now() then
    raise exception 'pass_not_reissuable';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');

  update public.visitor_passes as vp
  set token_hash = encode(extensions.digest(v_token, 'sha256'), 'hex'),
      expires_at = v_pre.expires_at,
      created_at = now()
  where vp.visitor_passes_id = v_pass.visitor_passes_id;

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id)
  values (
    v_profile_id,
    'visitor_qr_reissued',
    'visitor_pre_approval',
    p_visitor_pre_approvals_id::text
  );

  insert into public.user_notifications(
    id, notification_type, title, message, related_entity_type, related_entity_id
  )
  select
    p.id,
    'visitor_pass_reissued',
    'Visitor QR refreshed',
    'A new QR code was issued for ' || v_pre.visitor_name ||
      '. The previous QR code has been invalidated.',
    'visitor_pre_approval',
    p_visitor_pre_approvals_id
  from public.profiles as p
  where p.profiles_id = v_profile_id;

  return query
  select p_visitor_pre_approvals_id, v_token, v_pre.expires_at;
end;
$function$;

revoke all on function public.resident_regenerate_visitor_pass(uuid) from public, anon;
grant execute on function public.resident_regenerate_visitor_pass(uuid) to authenticated;

notify pgrst, 'reload schema';
