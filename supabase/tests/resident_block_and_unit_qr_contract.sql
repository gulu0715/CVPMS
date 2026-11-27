begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(17);

select extensions.ok(
  position('p.account_status = ''active''::public.account_status' in lower(pg_get_functiondef('app_private.is_unit_member(uuid)'::regprocedure))) > 0
  and position('p.app_role = ''resident''::public.app_role' in lower(pg_get_functiondef('app_private.is_unit_member(uuid)'::regprocedure))) > 0,
  'unit membership helper requires an active Resident account'
);

select extensions.ok(
  position('profiles_id' in lower((select qual from pg_policies where schemaname='public' and tablename='unit_memberships' and policyname='memberships_read_related'))) > 0
  and position('app_private.is_active_resident' in lower((select qual from pg_policies where schemaname='public' and tablename='unit_memberships' and policyname='memberships_read_related'))) > 0
  and position('app_private.is_unit_member' in lower((select qual from pg_policies where schemaname='public' and tablename='unit_memberships' and policyname='memberships_read_related'))) > 0
  and position('app_private.is_admin' in lower((select qual from pg_policies where schemaname='public' and tablename='unit_memberships' and policyname='memberships_read_related'))) > 0
  and position('app_private.is_guard' in lower((select qual from pg_policies where schemaname='public' and tablename='unit_memberships' and policyname='memberships_read_related'))) > 0,
  'membership self-access policy requires an active Resident account'
);

select extensions.ok(
  position('profiles_id' in lower((select qual from pg_policies where schemaname='public' and tablename='visitor_pre_approvals' and policyname='preapprovals_read_related'))) > 0
  and position('app_private.is_active_resident' in lower((select qual from pg_policies where schemaname='public' and tablename='visitor_pre_approvals' and policyname='preapprovals_read_related'))) > 0,
  'pre-approval owner-read policy requires an active Resident account'
);

select extensions.ok(
  position('app_private.is_active_resident' in lower((select qual from pg_policies where schemaname='public' and tablename='visitor_passes' and policyname='passes_read_staff_or_owner'))) > 0,
  'suspended Residents cannot read their own QR pass rows'
);

select extensions.ok(
  position('app_private.is_active_resident' in lower((select qual from pg_policies
    where schemaname='public' and tablename='visitor_pre_approvals'
      and policyname='preapprovals_read_related'))) > 0
  and position('app_private.is_unit_member' in lower((select qual from pg_policies
    where schemaname='public' and tablename='visitor_pre_approvals'
      and policyname='preapprovals_read_related'))) > 0
  and position('app_private.is_admin' in lower((select qual from pg_policies
    where schemaname='public' and tablename='visitor_pre_approvals'
      and policyname='preapprovals_read_related'))) > 0
  and position('app_private.is_guard' in lower((select qual from pg_policies
    where schemaname='public' and tablename='visitor_pre_approvals'
      and policyname='preapprovals_read_related'))) > 0,
  'PreApproval reads require active Resident status for own/same-Unit access while Admin and Guard retain staff visibility'
);

select extensions.ok(
  position('app_private.is_active_resident' in lower((select qual from pg_policies
    where schemaname='public' and tablename='visitor_passes'
      and policyname='passes_read_staff_or_owner'))) > 0
  and position('app_private.is_unit_member' in lower((select qual from pg_policies
    where schemaname='public' and tablename='visitor_passes'
      and policyname='passes_read_staff_or_owner'))) > 0
  and position('app_private.is_admin' in lower((select qual from pg_policies
    where schemaname='public' and tablename='visitor_passes'
      and policyname='passes_read_staff_or_owner'))) > 0
  and position('app_private.is_guard' in lower((select qual from pg_policies
    where schemaname='public' and tablename='visitor_passes'
      and policyname='passes_read_staff_or_owner'))) > 0,
  'Pass reads require an active Resident owner in the Unit while Admin and Guard retain staff visibility'
);

select extensions.ok(
  position('active_resident_required' in lower(pg_get_functiondef('public.resident_cancel_visitor_preapproval(uuid)'::regprocedure))) > 0,
  'resident cancellation RPC rejects suspended or non-Resident accounts'
);

select extensions.ok(
  position('unit_not_found_or_inactive' in lower(pg_get_functiondef('public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text)'::regprocedure))) > 0,
  'Residents cannot create visitor pre-approvals for inactive Units'
);

select extensions.ok(
  position('unit_inactive' in lower(pg_get_functiondef('public.guard_validate_visitor_qr(text)'::regprocedure))) > 0,
  'Guard QR validation re-checks that the destination Unit is active'
);

select extensions.ok(
  position('status in' in lower(pg_get_functiondef('public.admin_update_unit(uuid,text,text,text,boolean)'::regprocedure))) > 0
  and position('cancelled' in lower(pg_get_functiondef('public.admin_update_unit(uuid,text,text,text,boolean)'::regprocedure))) > 0
  and position('unit_visitor_passes_invalidated' in lower(pg_get_functiondef('public.admin_update_unit(uuid,text,text,text,boolean)'::regprocedure))) > 0,
  'deactivating a Unit cancels pending and approved pre-approvals and records an audit event'
);

select extensions.ok(
  position('unit_not_found_or_inactive' in lower(pg_get_functiondef('public.resident_regenerate_visitor_pass(uuid)'::regprocedure))) > 0,
  'Residents cannot reissue a QR pass for an inactive Unit'
);

select extensions.ok(
  has_function_privilege('authenticated','public.guard_validate_visitor_qr(text)','EXECUTE')
  and not has_function_privilege('anon','public.guard_validate_visitor_qr(text)','EXECUTE'),
  'QR validation remains authenticated-only'
);

select extensions.ok(
  position('app_private.is_active_resident' in lower((select qual from pg_policies where schemaname='public' and tablename='parcel_notifications' and policyname='notifications_read_own'))) > 0,
  'blocked Residents cannot read their parcel notifications'
);

select extensions.ok(
  position('app_private.is_active_account' in lower((select qual from pg_policies
    where schemaname='public' and tablename='user_notifications'
      and policyname='user_notifications_read_own'))) > 0,
  'inactive accounts cannot read their own UserNotifications'
);

select extensions.ok(
  position('profiles_id' in lower((select qual from pg_policies
    where schemaname='public' and tablename='parcel_notifications'
      and policyname='notifications_read_own'))) > 0
  and position('app_private.is_active_resident' in lower((select qual from pg_policies
    where schemaname='public' and tablename='parcel_notifications'
      and policyname='notifications_read_own'))) > 0
  and position('profiles_id' in lower((select qual from pg_policies
    where schemaname='public' and tablename='parcel_notifications'
      and policyname='notifications_update_own'))) > 0
  and position('app_private.is_active_resident' in lower((select qual from pg_policies
    where schemaname='public' and tablename='parcel_notifications'
      and policyname='notifications_update_own'))) > 0,
  'Parcel notification read/update policies are recipient-scoped and require active Resident access'
);

select extensions.ok(
  position('auth.uid' in lower((select qual from pg_policies
    where schemaname='public' and tablename='user_notifications'
      and policyname='user_notifications_read_own'))) > 0
  and position('app_private.is_active_account' in lower((select qual from pg_policies
    where schemaname='public' and tablename='user_notifications'
      and policyname='user_notifications_read_own'))) > 0
  and position('auth.uid' in lower((select qual from pg_policies
    where schemaname='public' and tablename='user_notifications'
      and policyname='user_notifications_update_own'))) > 0
  and position('app_private.is_active_account' in lower((select qual from pg_policies
    where schemaname='public' and tablename='user_notifications'
      and policyname='user_notifications_update_own'))) > 0
  and position('auth.uid' in lower((select with_check from pg_policies
    where schemaname='public' and tablename='user_notifications'
      and policyname='user_notifications_update_own'))) > 0
  and exists (
    select 1 from pg_proc
    where oid='app_private.is_active_account()'::regprocedure
      and prosecdef
      and coalesce(array_to_string(proconfig, ','), '') ilike '%search_path=%'
      and position('app_role' in lower(pg_get_functiondef(oid))) = 0
  )
  and has_function_privilege('authenticated','app_private.is_active_account()','EXECUTE')
  and not has_function_privilege('anon','app_private.is_active_account()','EXECUTE'),
  'User notification policies permit only the active account owner and use a role-neutral, fixed-search-path helper'
);

select extensions.ok(
  has_column_privilege('authenticated', 'public.user_notifications', 'read_at', 'UPDATE')
  and not has_column_privilege('authenticated', 'public.user_notifications', 'title', 'UPDATE')
  and not has_column_privilege('authenticated', 'public.user_notifications', 'message', 'UPDATE'),
  'Authenticated account owners can update only the read_at field of their UserNotifications'
);

select * from extensions.finish();
rollback;
