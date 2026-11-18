-- Restore the Admin Unit Access Key status RPC as an explicit compatibility migration.
-- This also refreshes PostgREST's schema cache after the migration commits.

create or replace function public.admin_list_unit_access_key_status()
returns table(unit_id uuid, has_active_access_key boolean)
language plpgsql
security definer
set search_path = ''
stable
as $function$
begin
  if not (select app_private.is_admin()) then
    raise exception 'admin_required';
  end if;

  return query
  select
    u.id,
    exists (
      select 1
      from app_private.registration_access_keys k
      where k.unit_id = u.id
        and k.is_active
    )
  from public.residential_units u
  order by u.block_name, u.floor_label, u.unit_number;
end;
$function$;

revoke all on function public.admin_list_unit_access_key_status() from public, anon;
grant execute on function public.admin_list_unit_access_key_status() to authenticated;
comment on function public.admin_list_unit_access_key_status() is
  'Admin-only read of Unit Access Key presence; never returns plaintext key material.';

-- PostgREST processes this notification after the migration transaction commits.
notify pgrst, 'reload schema';
