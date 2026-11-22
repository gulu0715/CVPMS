create or replace function public.resident_regenerate_visitor_pass(p_preapproval_id uuid)
returns table(preapproval_id uuid, qr_token text, qr_expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_pre public.visitor_pre_approvals%rowtype;
  v_pass public.visitor_passes%rowtype;
  v_token text;
begin
  if not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;

  select * into v_pre
  from public.visitor_pre_approvals
  where id = p_preapproval_id
    and created_by = (select auth.uid())
  for update;

  if not found or v_pre.status <> 'approved' or v_pre.expires_at <= now() then
    raise exception 'preapproval_not_reissuable';
  end if;

  select vp.* into v_pass
  from public.visitor_passes as vp
  where vp.preapproval_id = p_preapproval_id
  for update;

  if not found or v_pass.used_at is not null or v_pass.expires_at <= now() then
    raise exception 'pass_not_reissuable';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');

  update public.visitor_passes
  set token_hash = encode(extensions.digest(v_token, 'sha256'), 'hex'),
      expires_at = v_pre.expires_at,
      created_at = now()
  where id = v_pass.id;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'visitor_qr_reissued', 'visitor_pre_approval', p_preapproval_id::text);

  insert into public.user_notifications(
    recipient_user_id, notification_type, title, message,
    related_entity_type, related_entity_id
  )
  values (
    (select auth.uid()),
    'visitor_pass_reissued',
    'Visitor QR refreshed',
    'A new QR code was issued for ' || v_pre.visitor_name ||
      '. The previous QR code has been invalidated.',
    'visitor_pre_approval',
    p_preapproval_id
  );

  return query select p_preapproval_id, v_token, v_pre.expires_at;
end;
$function$;


notify pgrst, 'reload schema';
