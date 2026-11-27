-- Finalize UserNotifications field semantics to the confirmed 23-entity model.
-- user_notifications_id is the notification-row PK; id is the sole Auth user FK.
-- This removes the temporary recipient_user_id compatibility alias.

begin;

create or replace function app_private.notify_visitor_preapproval_created()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  insert into public.user_notifications(
    id, notification_type, title, message,
    related_entity_type, related_entity_id
  )
  values (
    new.created_by,
    'visitor_pass_created',
    'Visitor pass created',
    'Your visitor pass for ' || new.visitor_name ||
      ' has been created. Show the QR code at the security gate before ' ||
      to_char(new.expires_at at time zone 'Asia/Kuala_Lumpur', 'YYYY-MM-DD HH24:MI') || '.',
    'visitor_pre_approval',
    new.id
  );
  return new;
end;
$function$;

revoke all on function app_private.notify_visitor_preapproval_created()
  from public, anon, authenticated;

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

  if not found then
    raise exception 'preapproval_not_reissuable';
  end if;

  if not exists (
    select 1 from public.residential_units
    where id = v_pre.unit_id and is_active
  ) then
    raise exception 'unit_not_found_or_inactive';
  end if;

  if v_pre.status <> 'approved' or v_pre.expires_at <= now() then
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
    id, notification_type, title, message,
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

revoke all on function public.resident_regenerate_visitor_pass(uuid)
  from public, anon;
grant execute on function public.resident_regenerate_visitor_pass(uuid)
  to authenticated;

drop trigger if exists trg_sync_user_notifications_identity
  on public.user_notifications;
drop function if exists app_private.sync_user_notifications_identity();

drop index if exists public.user_notifications_recipient_created_idx;
drop index if exists public.user_notifications_unread_idx;

alter table public.user_notifications
  drop column recipient_user_id;

create index user_notifications_id_created_idx
  on public.user_notifications(id, created_at desc);

create index user_notifications_unread_idx
  on public.user_notifications(id, created_at desc)
  where read_at is null;

comment on column public.user_notifications.user_notifications_id is
  'Notification row primary key.';
comment on column public.user_notifications.id is
  'Foreign key to auth.users(id), identifying the notification recipient.';

notify pgrst, 'reload schema';

commit;
