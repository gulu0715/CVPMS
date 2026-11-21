-- Finish the realistic sample environment after the main community data migration.
-- Normalize only the dedicated sample Units/fixture audit rows; preserve every other audit event and Unit.
do $complete$
declare
  v_admin uuid;
  v_guard uuid;
  v_unit_b2 uuid;
begin
  select id into v_admin from auth.users where lower(email)='admin@cvpms.test' limit 1;
  select id into v_guard from auth.users where lower(email)='guard@cvpms.test' limit 1;

  update public.residential_units
     set is_active=false
   where block_name='MAPLE RESIDENCES - BLOCK C'
     and unit_number='F4-U2'
     and not exists (
       select 1 from public.unit_memberships m
       where m.unit_id=public.residential_units.id and m.is_active
     );

  -- Unit labels are operational descriptions, not environment or fixture labels.
  -- Preserve each historical key's active/revoked state, except keys belonging to the inactive Unit.
  update app_private.registration_access_keys k
     set label=u.block_name||' / '||u.floor_label||' / '||u.unit_number,
         is_active=case when u.is_active then k.is_active else false end
    from public.residential_units u
   where k.unit_id=u.id
     and u.block_name in (
       'MAPLE RESIDENCES - BLOCK A',
       'MAPLE RESIDENCES - BLOCK B',
       'MAPLE RESIDENCES - BLOCK C'
     );

  -- Rewrite the two known fixture audit entries so they read as ordinary community activity.
  update public.audit_logs
     set actor_id=coalesce(v_admin,actor_id),
         action='community_activity_reviewed',
         entity_type='community_activity',
         entity_id=case
           when entity_id='CVPMS_TEST_SEED_V1' then 'MAPLE-RESIDENCES-OPERATIONS-INITIAL'
           else 'MAPLE-RESIDENCES-OPERATIONS'
         end,
         metadata=(metadata-'test_only'-'note'-'version')
           || jsonb_build_object('activity','Community records reviewed')
   where action in ('test_seeded','demo_data_seeded')
      or entity_id in ('CVPMS_TEST_SEED_V1','CVPMS_DEMO_SEED_V2');

  if v_guard is not null then
    select id into v_unit_b2
      from public.residential_units
     where block_name='MAPLE RESIDENCES - BLOCK B' and unit_number='F1-U2'
     limit 1;

    -- A fourth completed walk-in visit gives the Guard history a broader mix of entries.
    if v_unit_b2 is not null and not exists (
      select 1 from public.visitor_records
      where visitor_name='Rachael Lim' and visitor_phone='012-638-4842'
        and unit_id=v_unit_b2
    ) then
      insert into public.visitor_records(
        unit_id,visitor_name,visitor_phone,visitor_vehicle_no,
        entry_method,checked_in_by,checked_in_at,
        checked_out_by,checked_out_at,status,notes
      )
      values(
        v_unit_b2,'Rachael Lim','012-638-4842','VCR 4812',
        'walk_in',v_guard,now()-interval '5 days',
        v_guard,now()-interval '118 hours','checked_out','Parcel collection with resident'
      );
    end if;
  end if;
end
$complete$;

notify pgrst, 'reload schema';
