-- Revoke all outstanding Visitor QR passes when a Resident leaves a Unit.
-- This trigger covers both self-service Unit transfers and Admin membership
-- removal because both workflows deactivate the UnitMembership row.
begin;

create or replace function app_private.invalidate_visitor_passes_on_unit_membership_exit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_active_preapprovals integer := 0;
  v_recipient_auth_user_id uuid;
begin
  if old.is_active is true and new.is_active is false then
    -- Match QR validation/reissue/cancellation lock order:
    -- VisitorPreApproval -> VisitorPass.
    perform 1
    from public.visitor_pre_approvals vpa
    where vpa.profiles_id = old.profiles_id
      and vpa.residential_units_id = old.residential_units_id
    order by vpa.visitor_pre_approvals_id
    for update;

    perform 1
    from public.visitor_passes vp
    join public.visitor_pre_approvals vpa
      on vpa.visitor_pre_approvals_id = vp.visitor_pre_approvals_id
    where vpa.profiles_id = old.profiles_id
      and vpa.residential_units_id = old.residential_units_id
    order by vp.visitor_passes_id
    for update of vp;

    select count(*)::integer into v_active_preapprovals
    from public.visitor_pre_approvals vpa
    where vpa.profiles_id = old.profiles_id
      and vpa.residential_units_id = old.residential_units_id
      and vpa.status in (
        'pending'::public.preapproval_status,
        'approved'::public.preapproval_status
      );

    update public.visitor_pre_approvals
    set status = 'cancelled'::public.preapproval_status,
        updated_at = now()
    where profiles_id = old.profiles_id
      and residential_units_id = old.residential_units_id
      and status in (
        'pending'::public.preapproval_status,
        'approved'::public.preapproval_status
      );

    -- Mark every associated pass unusable, including any already-cancelled
    -- historical PreApproval whose old pass row has not yet been consumed.
    update public.visitor_passes vp
    set used_at = coalesce(vp.used_at, now())
    from public.visitor_pre_approvals vpa
    where vp.visitor_pre_approvals_id = vpa.visitor_pre_approvals_id
      and vpa.profiles_id = old.profiles_id
      and vpa.residential_units_id = old.residential_units_id
      and vp.used_at is null;

    if v_active_preapprovals > 0 then
      select p.id into v_recipient_auth_user_id
      from public.profiles p
      where p.profiles_id = old.profiles_id;

      if v_recipient_auth_user_id is not null then
        insert into public.user_notifications(
          id, notification_type, title, message,
          related_entity_type, related_entity_id
        )
        values (
          v_recipient_auth_user_id,
          'visitor_passes_invalidated',
          'Visitor passes cancelled',
          'Your outstanding Visitor PreApprovals and QR passes were cancelled because your Unit membership ended. Previously issued QR codes can no longer be used.',
          'residential_unit',
          old.residential_units_id
        );
      end if;
    end if;
  end if;

  return new;
end;
$function$;

revoke all on function app_private.invalidate_visitor_passes_on_unit_membership_exit()
  from public, anon, authenticated, service_role;

drop trigger if exists trg_invalidate_visitor_passes_on_unit_membership_exit
  on public.unit_memberships;
create trigger trg_invalidate_visitor_passes_on_unit_membership_exit
after update of is_active on public.unit_memberships
for each row
when (old.is_active is true and new.is_active is false)
execute function app_private.invalidate_visitor_passes_on_unit_membership_exit();

commit;
