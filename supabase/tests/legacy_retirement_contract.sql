begin;
create extension if not exists pgtap with schema extensions;
select extensions.plan(26);
select extensions.ok(to_regclass('public.household_invitations') is null,'household invitation table absent');
select extensions.ok(to_regclass('public.parcel_credentials') is null and to_regclass('public.parcel_collection_credentials') is not null,'expired unit-wide OTP hashes are removed while personal credentials remain');
select extensions.ok(to_regtype('public.invitation_status') is null,'invitation enum absent');
select extensions.ok(not exists(select 1 from information_schema.columns where table_schema='public' and table_name='unit_memberships' and column_name='membership_role'),'membership has no rank column');
select extensions.ok(to_regtype('public.membership_role') is null,'membership rank enum absent');
select extensions.ok(to_regprocedure('public.resident_invite_household_member(uuid,text,integer)') is null
 and to_regprocedure('public.resident_accept_household_invitation(text)') is null
 and to_regprocedure('public.resident_revoke_household_invitation(uuid)') is null
 and to_regprocedure('public.resident_revoke_household_member(uuid,uuid)') is null,'invitation and Resident member-management RPCs absent');
select extensions.ok(to_regprocedure('public.admin_approve_existing_household_member(uuid)') is null
 and to_regprocedure('public.admin_approve_resident_to_unit(uuid,uuid)') is null
 and to_regprocedure('public.admin_assign_primary_resident(uuid,uuid)') is null
 and to_regprocedure('public.admin_change_primary_resident(uuid,uuid)') is null,'Primary and approval RPCs absent');
select extensions.ok(to_regprocedure('app_private.is_unit_primary(uuid)') is null,'Primary authorization helper absent');
select extensions.ok(to_regprocedure('public.guard_list_unit_residents(uuid)') is not null and pg_get_function_result('public.guard_list_unit_residents(uuid)'::regprocedure) = 'TABLE(profiles_id uuid, full_name text, authorization_type text)','Guard unit resident picker has no membership-rank output field');
select extensions.ok(
  not exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='admin_create_unit'
  ),
  'all legacy Unit create RPC overloads are physically removed'
);
select extensions.ok(to_regprocedure('public.validate_resident_registration_key(uuid,text)') is null,'legacy key validator absent');
select extensions.ok(to_regprocedure('public.resident_create_visitor_preapproval(uuid,text,text,timestamptz,timestamptz,text)') is null,'six-argument visitor compatibility RPC absent');
select extensions.ok(to_regprocedure('public.resident_create_visitor_preapproval(uuid,text,text,text,timestamptz,timestamptz,text)') is null
 and to_regprocedure('public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text)') is not null,'one canonical visitor RPC signature remains');
select extensions.ok((select pronargdefaults = 3 from pg_proc where oid = to_regprocedure('public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text)')),'visitor phone, vehicle and notes can be omitted');
select extensions.ok((select count(*) = 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'resident_create_visitor_preapproval'),'only one visitor pre-approval RPC overload exists');
select extensions.ok(has_function_privilege('authenticated','public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text)','EXECUTE')
 and has_function_privilege('service_role','public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text)','EXECUTE')
 and not has_function_privilege('anon','public.resident_create_visitor_preapproval(uuid,text,timestamptz,timestamptz,text,text,text)','EXECUTE'),'visitor pre-approval RPC has restricted execute grants');
select extensions.ok(to_regprocedure('public.resolve_unit_access_key(text)') is not null
 and to_regprocedure('public.resident_assign_unit_after_registration(uuid,uuid)') is not null
 and to_regprocedure('public.resident_change_unit_after_key(uuid,uuid)') is not null,'Unit Key registration functions remain');
select extensions.ok(to_regprocedure('public.resident_get_household_overview()') is not null
 and position('invitations' in lower(pg_get_functiondef('public.resident_get_household_overview()'::regprocedure)))=0
 and position('can_accept_household_invitation' in lower(pg_get_functiondef('public.resident_get_household_overview()'::regprocedure)))=0,'Household read model has no invitation contract');
select extensions.ok(has_function_privilege('authenticated','public.resident_get_household_overview()','EXECUTE')
 and not has_function_privilege('anon','public.resident_get_household_overview()','EXECUTE'),'Household overview authenticated-only');
select extensions.ok(to_regclass('public.user_notifications') is not null,'general in-app notifications table exists');
select extensions.ok(to_regprocedure('public.resident_regenerate_visitor_pass(uuid)') is not null
 and has_function_privilege('authenticated','public.resident_regenerate_visitor_pass(uuid)','EXECUTE')
 and not has_function_privilege('anon','public.resident_regenerate_visitor_pass(uuid)','EXECUTE'),'visitor QR reissue is authenticated-only');
select extensions.ok(exists(select 1 from pg_trigger where tgname='visitor_preapproval_created_notification' and not tgisinternal),'visitor pass creation emits an in-app notification');
select extensions.ok((select count(*) = 2 from pg_policies where schemaname='public' and tablename='user_notifications'),'user notifications have owner-scoped read and update policies');
select extensions.ok((select count(*) = 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='app_private' and p.proname='notify_visitor_preapproval_created'),'visitor notification trigger function is singular');
select extensions.ok(has_column_privilege('authenticated','public.user_notifications','read_at','UPDATE')
 and not has_table_privilege('authenticated','public.user_notifications','UPDATE'),'residents can update read status but not notification content');
select extensions.ok(position('vp.visitor_pre_approvals_id = p_visitor_pre_approvals_id' in pg_get_functiondef('public.resident_regenerate_visitor_pass(uuid)'::regprocedure)) > 0,'visitor QR reissue qualifies the pass foreign-key column');
select * from extensions.finish();
rollback;
