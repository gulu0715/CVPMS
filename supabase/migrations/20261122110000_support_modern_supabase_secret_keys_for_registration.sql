-- Modern Supabase sb_secret_* keys are not JWTs, so PostgREST does not
-- populate request.jwt.claim.role for these trusted server-side requests.
-- Keep the RPCs restricted to service_role by EXECUTE grants, and accept either
-- the legacy service-role JWT claim or the PostgREST authenticator's explicit
-- membership in service_role. anon/authenticated retain no EXECUTE privilege.

do $migration$
declare
  v_signature regprocedure;
  v_definition text;
  v_old_verbose text := 'if coalesce(current_setting(''request.jwt.claim.role'', true), '''') <> ''service_role'' then';
  v_new_verbose text := 'if coalesce(current_setting(''request.jwt.claim.role'', true), '''') <> ''service_role'' and not pg_has_role(session_user, ''service_role'', ''member'') then';
  v_old_compact text := 'if coalesce(current_setting(''request.jwt.claim.role'',true),'''')<>''service_role'' then';
  v_new_compact text := 'if coalesce(current_setting(''request.jwt.claim.role'',true),'''')<>''service_role'' and not pg_has_role(session_user, ''service_role'', ''member'') then';
begin
  foreach v_signature in array array[
    'public.consume_unit_access_key_attempt(text,integer,integer)'::regprocedure,
    'public.resident_assign_unit_after_registration(uuid,uuid)'::regprocedure,
    'public.resident_change_unit_after_key(uuid,uuid)'::regprocedure
  ]
  loop
    v_definition := pg_get_functiondef(v_signature);
    if position(v_old_verbose in v_definition) > 0 then
      v_definition := replace(v_definition, v_old_verbose, v_new_verbose);
    elsif position(v_old_compact in v_definition) > 0 then
      v_definition := replace(v_definition, v_old_compact, v_new_compact);
    else
      raise exception 'Expected service-role guard not found in %', v_signature;
    end if;
    execute v_definition;
  end loop;
end
$migration$;
