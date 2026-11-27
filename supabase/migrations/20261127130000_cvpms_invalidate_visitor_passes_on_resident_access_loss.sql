-- Invalidate outstanding Visitor QR passes when an active Resident loses access.
-- This covers Admin suspension/rejection and role changes away from Resident.
begin;

create or replace function app_private.invalidate_visitor_passes_on_resident_access_loss()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_active_preapprovals integer := 0;
begin
  if old.app_role = 'resident'::public.app_role
     and old.account_status = 'active'::public.account_status
     and (
       new.app_role is distinct from old.app_role
       or new.account_status is distinct from old.account_status
     )
     and (
       new.app_role <> 'resident'::public.app_role
       or new.account_status <> 'active'::public.account_status
     ) then

    -- Match Guard QR validation/reissue/cancellation lock order:
    -- VisitorPreApproval -> VisitorPass.
    perform 1
    from public.visitor_pre_approvals vpa
    where vpa.profiles_id = old.profiles_id
    order by vpa.visitor_pre_approvals_id
    for update;

    perform 1
    from public.visitor_passes vp
    join public.visitor_pre_approvals vpa
      on vpa.visitor_pre_approvals_id = vp.visitor_pre_approvals_id
    where vpa.profiles_id = old.profiles_id
    order by vp.visitor_passes_id
    for update of vp;

    select count(*)::integer into v_active_preapprovals
    from public.visitor_pre_approvals vpa
    where vpa.profiles_id = old.profiles_id
      and vpa.status in (
        'pending'::public.preapproval_status,
        'approved'::public.preapproval_status
      );

    update public.visitor_pre_approvals
    set status = 'cancelled'::public.preapproval_status,
        updated_at = now()
    where profiles_id = old.profiles_id
      and status in (
        'pending'::public.preapproval_status,
        'approved'::public.preapproval_status
      );

    update public.visitor_passes vp
    set used_at = coalesce(vp.used_at, now())
    from public.visitor_pre_approvals vpa
    where vp.visitor_pre_approvals_id = vpa.visitor_pre_approvals_id
      and vpa.profiles_id = old.profiles_id
      and vp.used_at is null;

    if v_active_preapprovals > 0 and old.id is not null then
      insert into public.user_notifications(
        id, notification_type, title, message,
        related_entity_type, related_entity_id
      )
      values (
        old.id,
        'visitor_passes_invalidated',
        'Visitor passes cancelled',
        'Your outstanding Visitor PreApprovals and QR passes were cancelled because your Resident account was suspended or its role changed. Previously issued QR codes can no longer be used.',
        'profile',
        old.profiles_id
      );
    end if;
  end if;

  return new;
end;
$function$;

revoke all on function app_private.invalidate_visitor_passes_on_resident_access_loss()
  from public, anon, authenticated, service_role;

drop trigger if exists trg_invalidate_visitor_passes_on_resident_access_loss
  on public.profiles;
create trigger trg_invalidate_visitor_passes_on_resident_access_loss
after update of app_role, account_status on public.profiles
for each row
when (
  old.app_role = 'resident'::public.app_role
  and old.account_status = 'active'::public.account_status
  and (
    new.app_role <> 'resident'::public.app_role
    or new.account_status <> 'active'::public.account_status
  )
)
execute function app_private.invalidate_visitor_passes_on_resident_access_loss();

commit;
