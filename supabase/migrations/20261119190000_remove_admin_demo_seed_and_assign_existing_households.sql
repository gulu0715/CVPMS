-- Retire the in-app hosted demo seeding RPC.
-- Existing Auth users and business history are retained.

drop function if exists public.admin_seed_demo_fixture_data(uuid);

-- These four already-existing, email-confirmed Resident accounts were left
-- pending by the legacy approval flow. The current CVPMS registration model
-- activates Residents directly; place them into existing households without
-- creating or renaming Auth users.
with pending_residents as (
  select p.id, lower(u.email) as email
  from public.profiles p
  join auth.users u on u.id = p.id
  where p.app_role = 'resident'::public.app_role
    and p.account_status = 'pending'::public.account_status
    and u.email_confirmed_at is not null
    and lower(u.email) in (
      'ghostin@gmail.com',
      'zzzzzz3212123@gmail.com',
      'hao@gmail.com',
      'member@urbannest.com'
    )
)
update public.profiles p
set account_status = 'active'::public.account_status,
    updated_at = now()
from pending_residents r
where p.id = r.id;

insert into public.unit_memberships (unit_id, user_id, membership_role, is_active)
select u.id, p.id, 'member'::public.membership_role, true
from public.profiles p
join auth.users a on a.id = p.id
join (
  values
    ('ghostin@gmail.com', 'MAPLE RESIDENCES - BLOCK A', 'F1-U2'),
    ('member@urbannest.com', 'MAPLE RESIDENCES - BLOCK A', 'F1-U2'),
    ('hao@gmail.com', 'MAPLE RESIDENCES - BLOCK B', 'F1-U1'),
    ('zzzzzz3212123@gmail.com', 'MAPLE RESIDENCES - BLOCK B', 'F1-U2')
) as assignment(email, block_name, unit_number)
  on lower(a.email) = assignment.email
join public.residential_units u
  on u.block_name = assignment.block_name
 and u.unit_number = assignment.unit_number
where p.app_role = 'resident'::public.app_role
  and p.account_status = 'active'::public.account_status
  and a.email_confirmed_at is not null
  and not exists (
    select 1
    from public.unit_memberships existing
    where existing.user_id = p.id
      and existing.is_active
  )
on conflict (unit_id, user_id) do update
set membership_role = excluded.membership_role,
    is_active = true;
