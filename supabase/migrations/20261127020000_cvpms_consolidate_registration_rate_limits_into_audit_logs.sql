-- Consolidate Unit Access Key attempt throttling into the existing AuditLogs entity.
-- This is a forward-only source migration; historical migrations remain immutable.

begin;

create index if not exists idx_audit_logs_unit_access_key_attempts
  on public.audit_logs (entity_id, created_at desc)
  where action = 'unit_access_key_attempt'
    and entity_type = 'registration_rate_limit';

create index if not exists idx_audit_logs_unit_access_key_attempts_expiry
  on public.audit_logs (created_at)
  where action = 'unit_access_key_attempt'
    and entity_type = 'registration_rate_limit';

create or replace function public.consume_unit_access_key_attempt(
  p_ip_fingerprint text,
  p_max_attempts integer default 60,
  p_window_seconds integer default 900
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_now timestamptz;
  v_window integer := greatest(60, least(coalesce(p_window_seconds, 900), 3600));
  v_limit integer := greatest(1, least(coalesce(p_max_attempts, 60), 100));
  v_window_started_at timestamptz;
  v_attempts integer := 0;
begin
  if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'service_role_required';
  end if;

  if p_ip_fingerprint is null or p_ip_fingerprint !~ '^[0-9a-f]{64}$' then
    raise exception 'ip_fingerprint_invalid';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('cvpms:unit-access-key:' || p_ip_fingerprint, 0)
  );

  v_now := pg_catalog.clock_timestamp();

  -- Preserve the previous 24-hour operational-state retention. Only these
  -- transient rate-limit entries are pruned; business audit history is untouched.
  delete from public.audit_logs
  where action = 'unit_access_key_attempt'
    and entity_type = 'registration_rate_limit'
    and created_at < v_now - interval '1 day';

  select
    nullif(l.metadata ->> 'window_started_at', '')::timestamptz
  into
    v_window_started_at
  from public.audit_logs l
  where l.action = 'unit_access_key_attempt'
    and l.entity_type = 'registration_rate_limit'
    and l.entity_id = p_ip_fingerprint
  order by l.created_at desc, l.audit_logs_id desc
  limit 1;

  if not found
     or v_window_started_at is null
     or v_window_started_at < v_now - make_interval(secs => v_window) then
    v_window_started_at := v_now;
    v_attempts := 0;
  else
    select count(*)::integer
      into v_attempts
    from public.audit_logs l
    where l.action = 'unit_access_key_attempt'
      and l.entity_type = 'registration_rate_limit'
      and l.entity_id = p_ip_fingerprint
      and l.created_at >= v_window_started_at;
  end if;

  if v_attempts >= v_limit then
    return false;
  end if;

  insert into public.audit_logs (
    profiles_id, action, entity_type, entity_id, metadata, created_at
  )
  values (
    null,
    'unit_access_key_attempt',
    'registration_rate_limit',
    p_ip_fingerprint,
    jsonb_build_object(
      'window_started_at', v_window_started_at,
      'max_attempts', v_limit,
      'window_seconds', v_window
    ),
    v_now
  );

  return true;
end;
$function$;

revoke all on function public.consume_unit_access_key_attempt(text, integer, integer)
  from public, anon, authenticated;
grant execute on function public.consume_unit_access_key_attempt(text, integer, integer)
  to service_role;

-- Preserve any still-active fixed-window counters before the legacy state
-- table is removed. One AuditLogs row is created per already-counted attempt,
-- capped at the current 60-attempt Edge Function limit. Expired windows are
-- intentionally discarded because they no longer affect request admission.
do $migration$
declare
  v_migrated_at timestamptz := pg_catalog.clock_timestamp();
begin
  insert into public.audit_logs (
    profiles_id, action, entity_type, entity_id, metadata, created_at
  )
  select
    null,
    'unit_access_key_attempt',
    'registration_rate_limit',
    old_state.ip_fingerprint,
    jsonb_build_object(
      'window_started_at', old_state.window_started_at,
      'max_attempts', 60,
      'window_seconds', 900,
      'migrated_from_legacy_rate_limit_table', true
    ),
    greatest(v_migrated_at, old_state.window_started_at)
  from app_private.unit_access_key_rate_limits as old_state
  cross join lateral pg_catalog.generate_series(
    1,
    least(greatest(old_state.attempt_count, 0), 60)
  ) as attempts(attempt_no)
  where old_state.attempt_count > 0
    and old_state.window_started_at >= v_migrated_at - interval '15 minutes';
end;
$migration$;

drop table if exists app_private.unit_access_key_rate_limits;

commit;
