-- Restore active-Resident and recipient-only policies after normalized identity cutover.
-- The target-FK cutover replaced the older policies and omitted active-account
-- checks; UserNotifications also now uses id (Auth UUID) instead of the retired
-- recipient_user_id compatibility alias.
begin;

drop policy if exists notifications_read_own on public.parcel_notifications;
create policy notifications_read_own
on public.parcel_notifications
for select
to authenticated
using (
  profiles_id = (select app_private.current_profile_id())
  and (select app_private.is_active_resident())
);

drop policy if exists notifications_update_own on public.parcel_notifications;
create policy notifications_update_own
on public.parcel_notifications
for update
to authenticated
using (
  profiles_id = (select app_private.current_profile_id())
  and (select app_private.is_active_resident())
)
with check (
  profiles_id = (select app_private.current_profile_id())
  and (select app_private.is_active_resident())
);

drop policy if exists user_notifications_read_own on public.user_notifications;
create policy user_notifications_read_own
on public.user_notifications
for select
to authenticated
using (
  id = (select auth.uid())
  and (select app_private.is_active_resident())
);

drop policy if exists user_notifications_update_own on public.user_notifications;
create policy user_notifications_update_own
on public.user_notifications
for update
to authenticated
using (
  id = (select auth.uid())
  and (select app_private.is_active_resident())
)
with check (
  id = (select auth.uid())
  and (select app_private.is_active_resident())
);

notify pgrst, 'reload schema';
commit;
