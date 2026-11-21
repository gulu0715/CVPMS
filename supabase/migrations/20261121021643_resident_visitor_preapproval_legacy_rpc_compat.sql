-- Backwards compatibility for Android builds that predate the vehicle-number RPC argument.
-- Authorization remains in the original seven-argument SECURITY DEFINER function.
create or replace function public.resident_create_visitor_preapproval(
  p_unit_id uuid,
  p_visitor_name text,
  p_visitor_phone text,
  p_expected_at timestamptz,
  p_expires_at timestamptz,
  p_notes text default null
)
returns table(preapproval_id uuid, qr_token text, qr_expires_at timestamptz)
language sql
security invoker
set search_path = ''
as $function$
  select *
  from public.resident_create_visitor_preapproval(
    p_unit_id,
    p_visitor_name,
    p_visitor_phone,
    null::text,
    p_expected_at,
    p_expires_at,
    p_notes
  );
$function$;

revoke all on function public.resident_create_visitor_preapproval(
  uuid, text, text, timestamptz, timestamptz, text
) from public, anon;

grant execute on function public.resident_create_visitor_preapproval(
  uuid, text, text, timestamptz, timestamptz, text
) to authenticated, service_role;

notify pgrst, 'reload schema';
