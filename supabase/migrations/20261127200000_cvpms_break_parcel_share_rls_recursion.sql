-- Break recursive RLS evaluation between ParcelShares and its normalized party rows.
-- The policy helper reads the share-party links as its owner (SECURITY DEFINER),
-- while still binding every request to the caller's own active Resident profile.

begin;

create or replace function app_private.can_access_parcel_share(
  p_parcel_shares_id uuid,
  p_user_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select p_user_id is not null
    and p_user_id = (select auth.uid())
    and exists (
      select 1
      from public.profiles viewer
      join public.parcel_shares share_row
        on share_row.parcel_shares_id = p_parcel_shares_id
      where viewer.id = p_user_id
        and viewer.app_role = 'resident'::public.app_role
        and viewer.account_status = 'active'::public.account_status
        and (
          exists (
            select 1
            from public.parcel_share_owners owner_link
            where owner_link.parcel_shares_id = share_row.parcel_shares_id
              and owner_link.profiles_id = viewer.profiles_id
          )
          or (
            share_row.revoked_at is null
            and exists (
              select 1
              from public.parcel_share_recipients delegate_link
              where delegate_link.parcel_shares_id = share_row.parcel_shares_id
                and delegate_link.profiles_id = viewer.profiles_id
            )
          )
        )
    )
$function$;

revoke all on function app_private.can_access_parcel_share(uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function app_private.can_access_parcel_share(uuid, uuid)
  to authenticated;

-- Keep the existing parcel-level authorization boundary, but do not query
-- RLS-protected child tables directly from this parent-table policy.
drop policy if exists parcel_shares_read_related on public.parcel_shares;
create policy parcel_shares_read_related
on public.parcel_shares
for select
to authenticated
using (
  (select app_private.is_active_resident())
  and (select app_private.can_access_parcel(
    parcel_shares.parcels_id,
    (select auth.uid())
  ))
  and (select app_private.can_access_parcel_share(
    parcel_shares.parcel_shares_id,
    (select auth.uid())
  ))
);

notify pgrst, 'reload schema';
commit;
