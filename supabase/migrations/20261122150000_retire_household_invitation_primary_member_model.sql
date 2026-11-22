-- Retire obsolete Primary/Invitation household model and compatibility shims.
-- Preserve all real accounts, Units, memberships, visitors, parcels, notifications and audit history.
begin;
set local lock_timeout='5s';
do $preflight$
begin
  if exists(select 1 from public.unit_memberships where membership_role::text<>'member') then
    raise exception 'Retirement blocked: non-equal Unit membership requires manual review';
  end if;
  if exists(select 1 from public.household_invitations) then
    raise exception 'Retirement blocked: invitation rows require manual review';
  end if;
end
$preflight$;

drop function if exists public.admin_approve_existing_household_member(uuid);
drop function if exists public.admin_approve_resident_to_unit(uuid,uuid);
drop function if exists public.admin_assign_primary_resident(uuid,uuid);
drop function if exists public.admin_change_primary_resident(uuid,uuid);
drop function if exists public.admin_create_unit(text,text,text);
drop function if exists public.resident_invite_household_member(uuid,text,integer);
drop function if exists public.resident_accept_household_invitation(text);
drop function if exists public.resident_revoke_household_invitation(uuid);
drop function if exists public.resident_revoke_household_member(uuid,uuid);
drop function if exists app_private.is_unit_primary(uuid);
drop function if exists public.validate_resident_registration_key(uuid,text);
drop function if exists public.guard_register_parcel(uuid,text,text,text,text);
drop function if exists public.guard_verify_parcel_otp(uuid,text);
drop function if exists public.guard_list_unit_residents(uuid);
drop function if exists public.resident_create_visitor_preapproval(uuid,text,text,timestamptz,timestamptz,text);
drop table if exists public.household_invitations;
drop type if exists public.invitation_status;

-- Expired legacy unit-wide OTP hashes are credentials, not collection history.
-- Current personal Owner/Delegate credentials are stored in parcel_collection_credentials.
drop table if exists public.parcel_credentials;

create or replace function public.resident_assign_unit_after_registration(p_user_id uuid,p_unit_id uuid)
returns text language plpgsql security definer set search_path=''
as $function$
begin
  if coalesce(current_setting('request.jwt.claim.role',true),'')<>'service_role' then raise exception 'service_role_required'; end if;
  perform 1 from public.residential_units where id=p_unit_id and is_active for update;
  if not found then raise exception 'unit_not_found_or_inactive'; end if;
  if not exists(select 1 from public.profiles where id=p_user_id and app_role='resident' and account_status='active') then raise exception 'active_resident_required'; end if;
  update public.unit_memberships set is_active=true where unit_id=p_unit_id and user_id=p_user_id;
  if not found then insert into public.unit_memberships(unit_id,user_id,is_active) values(p_unit_id,p_user_id,true); end if;
  return 'active';
end;
$function$;
revoke all on function public.resident_assign_unit_after_registration(uuid,uuid) from public,anon,authenticated;
grant execute on function public.resident_assign_unit_after_registration(uuid,uuid) to service_role;

create or replace function public.resident_change_unit_after_key(p_user_id uuid,p_unit_id uuid)
returns text language plpgsql security definer set search_path=''
as $function$
declare v_share record; v_notice_user uuid;
begin
  if coalesce(current_setting('request.jwt.claim.role',true),'')<>'service_role' then raise exception 'service_role_required'; end if;
  perform 1 from public.profiles where id=p_user_id for update;
  if not found or not exists(select 1 from public.profiles where id=p_user_id and app_role='resident' and account_status='active') then raise exception 'active_resident_required'; end if;
  if not exists(select 1 from public.residential_units where id=p_unit_id and is_active) then raise exception 'unit_not_found_or_inactive'; end if;
  if exists(select 1 from public.unit_memberships where user_id=p_user_id and unit_id=p_unit_id and is_active) then return 'active'; end if;
  perform 1 from public.residential_units u
  where u.id=p_unit_id or u.id in(select m.unit_id from public.unit_memberships m where m.user_id=p_user_id and m.is_active)
  order by u.id for update;

  for v_share in
    update public.parcel_shares s set revoked_at=now()
    where s.revoked_at is null and (s.owner_user_id_snapshot=p_user_id or s.shared_with_user_id=p_user_id)
    returning s.parcel_id,s.owner_user_id_snapshot,s.shared_with_user_id
  loop
    v_notice_user:=case when v_share.owner_user_id_snapshot=p_user_id then v_share.shared_with_user_id else v_share.owner_user_id_snapshot end;
    insert into public.parcel_notifications(parcel_id,recipient_user_id,notification_type,title,message)
    values(v_share.parcel_id,v_notice_user,'parcel_share_revoked','Parcel sharing ended',
      'Parcel access changed because a Resident Unit membership changed. Open CVPMS to review your parcel access.');
  end loop;

  update public.parcel_collection_credentials set revoked_at=now()
  where revoked_at is null and used_at is null
    and (authorized_user_id=p_user_id or parcel_id in(select p.id from public.parcels p where p.recipient_user_id=p_user_id));
  update public.unit_memberships set is_active=false where user_id=p_user_id and is_active;
  update public.unit_memberships set is_active=true where unit_id=p_unit_id and user_id=p_user_id;
  if not found then insert into public.unit_memberships(unit_id,user_id,is_active) values(p_unit_id,p_user_id,true); end if;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id) values(p_user_id,'resident_unit_changed','residential_unit',p_unit_id::text);
  return 'active';
end;
$function$;
revoke all on function public.resident_change_unit_after_key(uuid,uuid) from public,anon,authenticated;
grant execute on function public.resident_change_unit_after_key(uuid,uuid) to service_role;

create or replace function public.resident_get_household_overview()
returns jsonb language plpgsql security definer set search_path='' stable
as $function$
declare v_uid uuid:=(select auth.uid()); v_role public.app_role; v_status public.account_status; v_result jsonb;
begin
  if v_uid is null then raise exception 'authentication_required'; end if;
  select p.app_role,p.account_status into v_role,v_status from public.profiles p where p.id=v_uid;
  if v_role<>'resident' or v_status<>'active' then raise exception 'active_resident_account_required'; end if;
  select jsonb_build_object(
    'units',coalesce((select jsonb_agg(jsonb_build_object('id',u.id,'unit_code',u.block_name||' / '||u.floor_label||' / '||u.unit_number,
      'status',case when u.is_active then 'ACTIVE' else 'INACTIVE' end) order by u.block_name,u.floor_label,u.unit_number)
      from public.unit_memberships m join public.residential_units u on u.id=m.unit_id where m.user_id=v_uid and m.is_active),'[]'::jsonb),
    'members',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'display_name',p.full_name,'role','Resident','unit_id',m.unit_id,
      'unit_code',u.block_name||' / '||u.floor_label||' / '||u.unit_number) order by p.full_name)
      from public.unit_memberships m join public.profiles p on p.id=m.user_id join public.residential_units u on u.id=m.unit_id
      where m.is_active and p.app_role='resident' and p.account_status='active' and p.id <> v_uid
       and m.unit_id in(select mine.unit_id from public.unit_memberships mine where mine.user_id=v_uid and mine.is_active)),'[]'::jsonb)
  ) into v_result;
  return v_result;
end;
$function$;
revoke all on function public.resident_get_household_overview() from public,anon,authenticated;
grant execute on function public.resident_get_household_overview() to authenticated;

create function public.guard_list_unit_residents(p_unit_id uuid)
returns table(user_id uuid, full_name text)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if not (select app_private.is_guard()) and not (select app_private.is_admin()) then
    raise exception 'staff_required';
  end if;
  if not exists (
    select 1 from public.residential_units where id = p_unit_id and is_active
  ) then
    raise exception 'unit_not_found_or_inactive';
  end if;
  return query
  select p.id, p.full_name
  from public.unit_memberships m
  join public.profiles p on p.id = m.user_id
  where m.unit_id = p_unit_id
    and m.is_active
    and p.app_role = 'resident'
    and p.account_status = 'active'
  order by p.full_name;
end;
$function$;
revoke all on function public.guard_list_unit_residents(uuid) from public, anon, authenticated;
grant execute on function public.guard_list_unit_residents(uuid) to authenticated;

alter table public.unit_memberships drop column membership_role;
drop type public.membership_role;
notify pgrst,'reload schema';
commit;
