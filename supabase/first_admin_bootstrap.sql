-- Run once in Supabase SQL Editor AFTER creating your first account in Supabase Auth.
-- Replace the email below with the exact email address used for that first account.
-- This does not create a password or expose a secret. It only grants the initial Admin role.

update public.profiles p
set app_role = 'admin',
    account_status = 'active',
    updated_at = now()
from auth.users u
where p.id = u.id
  and lower(u.email) = lower('REPLACE_WITH_YOUR_LOGIN_EMAIL')
returning p.id, p.full_name, p.app_role, p.account_status;

-- Expected: exactly one row returned. If zero rows are returned, verify the email and
-- confirm that the Auth signup trigger created a matching public.profiles row.
