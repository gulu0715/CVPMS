-- Keep trusted registration RPCs compatible with modern Supabase API keys.
-- Older JWT-based service-role requests populate request.jwt.claim.role;
-- modern PostgREST requests expose claims in request.jwt.claims (JSON).
-- Validate the JWT role itself; do not infer it from authenticator membership.

begin;

do $migration$
declare
  v_signature regprocedure;
  v_definition text;
  v_old_simple_verbose constant text := 'if coalesce(current_setting(''request.jwt.claim.role'', true), '''') <> ''service_role'' then';
  v_old_fallback_verbose constant text := 'if coalesce(current_setting(''request.jwt.claim.role'', true), '''') <> ''service_role'' and not pg_has_role(session_user, ''service_role'', ''member'') then';
  v_new_verbose constant text := 'if coalesce(nullif(current_setting(''request.jwt.claim.role'', true), ''''), (nullif(current_setting(''request.jwt.claims'', true), '''')::jsonb ->> ''role''), '''') <> ''service_role'' then';
  v_old_simple_compact constant text := 'if coalesce(current_setting(''request.jwt.claim.role'',true),'''')<>''service_role''then';
  v_old_fallback_compact constant text := 'if coalesce(current_setting(''request.jwt.claim.role'',true),'''')<>''service_role''and not pg_has_role(session_user,''service_role'',''member'')then';
  v_new_compact constant text := 'if coalesce(nullif(current_setting(''request.jwt.claim.role'',true),''''),(nullif(current_setting(''request.jwt.claims'',true),'''')::jsonb->>''role''),'''')<>''service_role''then';
begin
  foreach v_signature in array array[
    'public.resident_assign_unit_after_registration(uuid,uuid)'::regprocedure,
    'public.resident_change_unit_after_key(uuid,uuid)'::regprocedure
  ]
  loop
    v_definition := pg_catalog.pg_get_functiondef(v_signature);

    if position(v_old_simple_verbose in v_definition) > 0 then
      v_definition := replace(v_definition, v_old_simple_verbose, v_new_verbose);
    elsif position(v_old_fallback_verbose in v_definition) > 0 then
      v_definition := replace(v_definition, v_old_fallback_verbose, v_new_verbose);
    elsif position(v_old_simple_compact in v_definition) > 0 then
      v_definition := replace(v_definition, v_old_simple_compact, v_new_compact);
    elsif position(v_old_fallback_compact in v_definition) > 0 then
      v_definition := replace(v_definition, v_old_fallback_compact, v_new_compact);
    else
      raise exception 'Expected trusted service-role JWT guard not found in %', v_signature;
    end if;

    execute v_definition;
  end loop;
end
$migration$;

comment on function public.resident_assign_unit_after_registration(uuid, uuid) is
'Internal registration RPC. EXECUTE is limited to service_role; authorization checks the legacy or modern PostgREST JWT role claim.';

comment on function public.resident_change_unit_after_key(uuid, uuid) is
'Internal Unit-change RPC. EXECUTE is limited to service_role; authorization checks the legacy or modern PostgREST JWT role claim.';

commit;
