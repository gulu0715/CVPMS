-- Keep the private unit access-key rate-limit table inaccessible to API roles.
-- The table is owned by postgres; its only application access path is the
-- postgres-owned SECURITY DEFINER function consume_unit_access_key_attempt().
-- No client-facing policies are intentional.
alter table app_private.unit_access_key_rate_limits enable row level security;

comment on table app_private.unit_access_key_rate_limits is
'Private server-side rate-limit state. No client-facing RLS policies are intentional; direct anon/authenticated grants are absent. Access is through the postgres-owned SECURITY DEFINER rate-limit function, whose owner has BYPASSRLS.';
