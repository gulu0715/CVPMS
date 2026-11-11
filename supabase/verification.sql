-- Read-only checks for Supabase SQL Editor.
select 'public_tables' as check_name, count(*)::text as result
from information_schema.tables where table_schema='public' and table_type='BASE TABLE'
union all
select 'rls_enabled_tables', count(*)::text
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relkind='r' and c.relrowsecurity
union all
select 'rls_policies', count(*)::text from pg_policies where schemaname='public'
union all
select 'anon_table_grants', count(*)::text
from information_schema.role_table_grants where table_schema='public' and grantee='anon';

-- List current roles/status without exposing passwords or auth tokens.
select app_role, account_status, count(*)
from public.profiles group by app_role, account_status order by app_role, account_status;
