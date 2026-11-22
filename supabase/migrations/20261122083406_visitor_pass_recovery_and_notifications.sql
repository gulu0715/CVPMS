-- General in-app notifications for non-parcel events, plus secure Visitor QR reissue.
create table public.user_notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_user_id uuid not null references auth.users(id) on delete cascade,
  notification_type text not null,
  title text not null,
  message text not null,
  related_entity_type text,
  related_entity_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create index user_notifications_recipient_created_idx
  on public.user_notifications(recipient_user_id, created_at desc);
create index user_notifications_unread_idx
  on public.user_notifications(recipient_user_id, created_at desc)
  where read_at is null;

alter table public.user_notifications enable row level security;
revoke all on public.user_notifications from public, anon;
grant select, update on public.user_notifications to authenticated;

create policy user_notifications_read_own
  on public.user_notifications for select to authenticated
  using (recipient_user_id = (select auth.uid()));

create policy user_notifications_update_own
  on public.user_notifications for update to authenticated
  using (recipient_user_id = (select auth.uid()))
  with check (recipient_user_id = (select auth.uid()));

create or replace function app_private.notify_visitor_preapproval_created()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  insert into public.user_notifications(
    recipient_user_id, notification_type, title, message,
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

revoke all on function app_private.notify_visitor_preapproval_created() from public, anon, authenticated;

drop trigger if exists visitor_preapproval_created_notification on public.visitor_pre_approvals;
create trigger visitor_preapproval_created_notification
after insert on public.visitor_pre_approvals
for each row execute function app_private.notify_visitor_preapproval_created();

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

revoke all on function public.resident_regenerate_visitor_pass(uuid) from public, anon;
grant execute on function public.resident_regenerate_visitor_pass(uuid) to authenticated;

notify pgrst, 'reload schema';
