-- UserNotifications is an in-app inbox: authenticated clients may only
-- mark their own notification as read. Content/recipient fields are server-owned.
begin;

revoke update on table public.user_notifications
  from public, anon, authenticated;
grant update (read_at) on table public.user_notifications
  to authenticated;

commit;
