-- Profile self-service edits remain available only while the account is active.
-- Column grants already limit the caller to full_name and phone; this policy
-- additionally prevents a suspended/rejected/pending account using an old token.
begin;

drop policy if exists profiles_update_self on public.profiles;
create policy profiles_update_self
on public.profiles
for update
to authenticated
using (
  id = (select auth.uid())
  and account_status = 'active'::public.account_status
)
with check (
  id = (select auth.uid())
  and account_status = 'active'::public.account_status
);

notify pgrst, 'reload schema';
commit;
