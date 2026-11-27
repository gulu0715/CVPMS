-- Generic UserNotifications are recipient-scoped for every active account role.
-- ParcelNotifications remain Resident-only because they can contain private OTPs.
begin;

create or replace function app_private.is_active_account()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1
    from public.profiles p
    where p.id = (select auth.uid())
      and p.account_status = 'active'::public.account_status
  );
$function$;

revoke all on function app_private.is_active_account()
  from public, anon, authenticated, service_role;
grant execute on function app_private.is_active_account()
  to authenticated;

drop policy if exists user_notifications_read_own on public.user_notifications;
create policy user_notifications_read_own
on public.user_notifications
for select
to authenticated
using (
  id = (select auth.uid())
  and (select app_private.is_active_account())
);

drop policy if exists user_notifications_update_own on public.user_notifications;
create policy user_notifications_update_own
on public.user_notifications
for update
to authenticated
using (
  id = (select auth.uid())
  and (select app_private.is_active_account())
)
with check (
  id = (select auth.uid())
  and (select app_private.is_active_account())
);

notify pgrst, 'reload schema';
commit;
