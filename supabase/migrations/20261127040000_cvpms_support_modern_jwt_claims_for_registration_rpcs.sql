-- Keep trusted registration RPCs compatible with modern Supabase API keys.
-- Supabase sb_secret_* requests may expose their role through request.jwt.claims,
-- while older JWT-based service-role keys populate request.jwt.claim.role.
-- Retain the existing session_user membership fallback and service_role-only grants.

begin;

do $migration$
declare
  v_signature regprocedure;
  v_definition text;
  v_old_verbose constant text := $old$
if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role'
     and not pg_has_role(session_user, 'service_role', 'member') then
$old$;
  v_new_verbose constant text := $new$
if coalesce(
       nullif(current_setting('request.jwt.claim.role', true), ''),
       (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role'),
       ''
     ) <> 'service_role'
     and not pg_catalog.pg_has_role(session_user, 'service_role', 'member') then
$new$;
  v_old_compact constant text := 'if coalesce(current_setting(''request.jwt.claim.role'',true),'''')<>''service_role''and not pg_has_role(session_user,''service_role'',''member'')then';
  v_new_compact constant text := 'if coalesce(nullif(current_setting(''request.jwt.claim.role'',true),''''),(nullif(current_setting(''request.jwt.claims'',true),'''')::jsonb->>''role''),'''')<>''service_role''and not pg_catalog.pg_has_role(session_user,''service_role'',''member'')then';
begin
  foreach v_signature in array array[
    'public.resident_assign_unit_after_registration(uuid,uuid)'::regprocedure,
    'public.resident_change_unit_after_key(uuid,uuid)'::regprocedure
  ]
  loop
    v_definition := pg_catalog.pg_get_functiondef(v_signature);

    if position(v_old_verbose in v_definition) > 0 then
      v_definition := replace(v_definition, v_old_verbose, v_new_verbose);
    elsif position(v_old_compact in v_definition) > 0 then
      v_definition := replace(v_definition, v_old_compact, v_new_compact);
    else
      raise exception 'Expected existing trusted service-role guard not found in %', v_signature;
    end if;

    execute v_definition;
  end loop;
end
$migration$;

comment on function public.resident_assign_unit_after_registration(uuid, uuid) is
'Internal registration RPC. EXECUTE is limited to service_role; accepts legacy and modern PostgREST service-role claims, with the existing session role-membership fallback.';

comment on function public.resident_change_unit_after_key(uuid, uuid) is
'Internal Unit-change RPC. EXECUTE is limited to service_role; accepts legacy and modern PostgREST service-role claims, with the existing session role-membership fallback.';

commit;
