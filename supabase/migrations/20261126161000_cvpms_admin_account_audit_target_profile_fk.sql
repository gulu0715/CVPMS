-- Admin account changes retain Auth UUID as the target account identifier,
-- while AuditLogs always records the actor through Profiles.profiles_id.
begin;

create or replace function public.admin_set_user_access(
  p_user_id uuid,
  p_role public.app_role,
  p_status public.account_status
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor_profiles_id uuid := (select app_private.current_profile_id());
begin
  if not (select app_private.is_admin()) or v_actor_profiles_id is null then
    raise exception 'admin_required';
  end if;

  update public.profiles
  set app_role = p_role,
      account_status = p_status,
      updated_at = now()
  where id = p_user_id;

  if not found then
    raise exception 'profile_not_found';
  end if;

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    v_actor_profiles_id,
    'user_access_updated',
    'profile',
    p_user_id::text,
    jsonb_build_object('role', p_role, 'status', p_status)
  );
end;
$function$;

notify pgrst, 'reload schema';
commit;
