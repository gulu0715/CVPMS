-- PostgREST newer releases expose JWT claims through request.jwt.claims (JSON).
-- Keep compatibility with the legacy request.jwt.claim.role setting while ensuring
-- the service-role-only rate limiter recognizes modern service-role requests.

begin;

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
  v_request_role text;
begin
  v_request_role := coalesce(
    nullif(pg_catalog.current_setting('request.jwt.claim.role', true), ''),
    (
      nullif(pg_catalog.current_setting('request.jwt.claims', true), '')::jsonb
      ->> 'role'
    ),
    ''
  );

  if v_request_role <> 'service_role' then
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

comment on function public.consume_unit_access_key_attempt(text, integer, integer) is
'Service-role-only fixed-window throttle for Unit Access Key operations. Accepts both legacy request.jwt.claim.role and modern PostgREST request.jwt.claims role settings. Stores short-lived counters in AuditLogs without exposing them to client roles.';

commit;
