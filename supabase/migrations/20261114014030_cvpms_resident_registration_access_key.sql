-- Recovered baseline for the legacy registration access-key feature.
-- The original version 20261114014030 was applied directly to hosted Supabase
-- but its SQL file was not retained in Git. This reproduces its catalog objects
-- for clean local database replay; the following unified migrations convert the
-- storage to Unit-bound keys. No production key material or records are included.

create schema if not exists app_private;

create table app_private.registration_access_keys (
  id uuid primary key default gen_random_uuid(),
  key_hash text not null,
  label text not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

alter table app_private.registration_access_keys enable row level security;
revoke all on table app_private.registration_access_keys from public, anon, authenticated;
grant select, insert, update, delete on table app_private.registration_access_keys to service_role;

create or replace function public.validate_resident_registration_key(
  p_unit_id uuid,
  p_registration_key text
)
returns boolean
language sql
security definer
set search_path = ''
as $function$
  select
    exists (
      select 1
      from public.residential_units u
      where u.id = p_unit_id
        and u.is_active
    )
    and exists (
      select 1
      from app_private.registration_access_keys k
      where k.is_active
        and extensions.crypt(coalesce(p_registration_key, ''), k.key_hash) = k.key_hash
    );
$function$;

revoke all on function public.validate_resident_registration_key(uuid, text) from public, anon, authenticated;
grant execute on function public.validate_resident_registration_key(uuid, text) to service_role;
