-- Residents may mark their own notification as read, but cannot rewrite notification content.
revoke update on table public.user_notifications from public, anon, authenticated;
grant update (read_at) on table public.user_notifications to authenticated;
