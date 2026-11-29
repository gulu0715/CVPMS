-- Enforce active Resident access centrally and invalidate Visitor QR passes when a Unit is deactivated.
-- This keeps the block rule in PostgreSQL/RLS/RPC boundaries; the client is not a security boundary.

create or replace function app_private.is_unit_member(p_unit_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1
    from public.unit_memberships m
    join public.profiles p on p.id = m.user_id
    where m.unit_id = p_unit_id
      and m.user_id = (select auth.uid())
      and m.is_active
      and p.app_role = 'resident'::public.app_role
      and p.account_status = 'active'::public.account_status
  )
$function$;

create or replace function public.resident_create_visitor_preapproval(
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

  if not exists (
    select 1 from public.residential_units
    where id = p_unit_id and is_active
  ) then
    raise exception 'unit_not_found_or_inactive';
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

create or replace function public.resident_cancel_visitor_preapproval(p_preapproval_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not (select app_private.is_active_resident()) then
    raise exception 'active_resident_required';
  end if;

  update public.visitor_pre_approvals
  set status = 'cancelled', updated_at = now()
  where id = p_preapproval_id
    and created_by = (select auth.uid())
    and status = 'approved';

  if not found then
    raise exception 'preapproval_not_found_or_not_cancellable';
  end if;

  update public.visitor_passes
  set used_at = coalesce(used_at, now())
  where preapproval_id = p_preapproval_id;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'visitor_preapproval_cancelled', 'visitor_preapproval', p_preapproval_id::text);
end;
$function$;

create or replace function public.guard_validate_visitor_qr(p_qr_token text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_pass public.visitor_passes%rowtype;
  v_pre public.visitor_pre_approvals%rowtype;
  v_record uuid;
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'guard_required';
  end if;

  select * into v_pass
  from public.visitor_passes
  where token_hash = encode(extensions.digest(p_qr_token, 'sha256'), 'hex')
  for update;

  if not found or v_pass.used_at is not null or v_pass.expires_at <= now() then
    raise exception 'qr_invalid_expired_or_used';
  end if;

  select * into v_pre
  from public.visitor_pre_approvals
  where id = v_pass.preapproval_id;

  if not found then
    raise exception 'preapproval_not_approved';
  end if;

  if not exists (
    select 1 from public.residential_units
    where id = v_pre.unit_id and is_active
  ) then
    raise exception 'unit_inactive';
  end if;

  if v_pre.status <> 'approved' then
    raise exception 'preapproval_not_approved';
  end if;

  update public.visitor_passes set used_at = now() where id = v_pass.id;

  insert into public.visitor_records(
    preapproval_id, unit_id, visitor_name, visitor_phone, visitor_vehicle_no,
    entry_method, checked_in_by
  )
  values (
    v_pre.id, v_pre.unit_id, v_pre.visitor_name, v_pre.visitor_phone,
    v_pre.visitor_vehicle_no, 'qr', (select auth.uid())
  )
  returning id into v_record;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id)
  values ((select auth.uid()), 'visitor_qr_validated', 'visitor_record', v_record::text);

  return v_record;
end;
$function$;

create or replace function public.admin_update_unit(
  p_unit_id uuid,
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
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  select is_active into v_was_active
  from public.residential_units
  where id = p_unit_id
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
  where id = p_unit_id;

  if v_was_active and not p_is_active then
    update public.visitor_pre_approvals
    set status = 'cancelled', updated_at = now()
    where unit_id = p_unit_id
      and status in ('pending'::public.preapproval_status, 'approved'::public.preapproval_status);

    get diagnostics v_cancelled_preapprovals = row_count;

    insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
    values (
      (select auth.uid()),
      'unit_visitor_passes_invalidated',
      'residential_unit',
      p_unit_id::text,
      jsonb_build_object('cancelled_preapprovals', v_cancelled_preapprovals)
    );
  end if;

  insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
  values (
    (select auth.uid()), 'unit_updated', 'residential_unit', p_unit_id::text,
    jsonb_build_object('is_active', p_is_active)
  );
end;
$function$;

drop policy if exists memberships_read_related on public.unit_memberships;
create policy memberships_read_related on public.unit_memberships
for select to authenticated
using (
  (user_id = (select auth.uid()) and (select app_private.is_active_resident()))
  or (select app_private.is_admin())
  or (select app_private.is_guard())
  or (select app_private.is_unit_member(unit_id))
);

drop policy if exists preapprovals_read_related on public.visitor_pre_approvals;
create policy preapprovals_read_related on public.visitor_pre_approvals
for select to authenticated
using (
  (created_by = (select auth.uid()) and (select app_private.is_active_resident()))
  or (select app_private.is_admin())
  or (select app_private.is_guard())
  or (select app_private.is_unit_member(unit_id))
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
      select 1 from public.visitor_pre_approvals v
      where v.id = visitor_passes.preapproval_id
        and v.created_by = (select auth.uid())
    )
  )
);

drop policy if exists notifications_read_own on public.parcel_notifications;
create policy notifications_read_own on public.parcel_notifications
for select to authenticated
using (
  recipient_user_id = (select auth.uid())
  and (select app_private.is_active_resident())
);

drop policy if exists notifications_update_own on public.parcel_notifications;
create policy notifications_update_own on public.parcel_notifications
for update to authenticated
using (
  recipient_user_id = (select auth.uid())
  and (select app_private.is_active_resident())
)
with check (
  recipient_user_id = (select auth.uid())
  and (select app_private.is_active_resident())
);

drop policy if exists user_notifications_read_own on public.user_notifications;
create policy user_notifications_read_own on public.user_notifications
for select to authenticated
using (
  recipient_user_id = (select auth.uid())
  and (select app_private.is_active_resident())
);

drop policy if exists user_notifications_update_own on public.user_notifications;
create policy user_notifications_update_own on public.user_notifications
for update to authenticated
using (
  recipient_user_id = (select auth.uid())
  and (select app_private.is_active_resident())
)
with check (
  recipient_user_id = (select auth.uid())
  and (select app_private.is_active_resident())
);

revoke all on function app_private.is_unit_member(uuid) from public, anon;
grant execute on function app_private.is_unit_member(uuid) to authenticated;

revoke all on function public.resident_create_visitor_preapproval(uuid, text, timestamptz, timestamptz, text, text, text) from public, anon;
grant execute on function public.resident_create_visitor_preapproval(uuid, text, timestamptz, timestamptz, text, text, text) to authenticated;

revoke all on function public.resident_regenerate_visitor_pass(uuid) from public, anon;
grant execute on function public.resident_regenerate_visitor_pass(uuid) to authenticated;

revoke all on function public.resident_cancel_visitor_preapproval(uuid) from public, anon;
grant execute on function public.resident_cancel_visitor_preapproval(uuid) to authenticated;

revoke all on function public.guard_validate_visitor_qr(text) from public, anon;
grant execute on function public.guard_validate_visitor_qr(text) to authenticated;

revoke all on function public.admin_update_unit(uuid, text, text, text, boolean) from public, anon;
grant execute on function public.admin_update_unit(uuid, text, text, text, boolean) to authenticated;

notify pgrst, 'reload schema';
