-- CVPMS Phase 3B: retire flattened relationship fields and legacy row-ID aliases.
-- Target FK columns and normalized child entities become the only relationship
-- source of truth. Existing target IDs are preserved but made independent of
-- the previous "id" columns before those columns are removed.

begin;

-- Fail before touching the compatibility layer if any target relationship or
-- child entity is missing, inconsistent, or incomplete.
do $preflight$
declare
  v_bad bigint;
begin
  select count(*) into v_bad
  from public.unit_memberships
  where residential_units_id is null or profiles_id is null;
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % UnitMembership target relationships are incomplete', v_bad;
  end if;

  select count(*) into v_bad
  from public.visitor_pre_approvals
  where residential_units_id is null or profiles_id is null;
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % VisitorPreApproval target relationships are incomplete', v_bad;
  end if;

  select count(*) into v_bad
  from public.visitor_passes
  where visitor_pre_approvals_id is null;
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % VisitorPass target relationships are incomplete', v_bad;
  end if;

  select count(*) into v_bad
  from public.visitor_records
  where (visitor_pre_approvals_id is null and preapproval_id is not null)
     or (residential_units_id is null and unit_id is not null);
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % VisitorRecord optional target relationships are inconsistent', v_bad;
  end if;

  select count(*) into v_bad
  from public.parcels
  where residential_units_id is null;
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % Parcels have no target ResidentialUnits relationship', v_bad;
  end if;

  select count(*) into v_bad
  from public.parcels p
  left join public.parcel_receivers r on r.parcels_id = p.parcels_id
  where r.parcels_id is null;
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % Parcels have no normalized ParcelReceivers row', v_bad;
  end if;

  select count(*) into v_bad
  from public.parcels p
  join public.profiles legacy_receiver on legacy_receiver.id = p.received_by
  join public.parcel_receivers normalized_receiver on normalized_receiver.parcels_id = p.parcels_id
  where normalized_receiver.profiles_id is distinct from legacy_receiver.profiles_id;
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % ParcelReceivers rows do not match historical receiver facts', v_bad;
  end if;

  select count(*) into v_bad
  from public.parcels p
  left join public.profiles legacy_owner on legacy_owner.id = p.recipient_user_id
  left join public.parcel_recipients normalized_owner on normalized_owner.parcels_id = p.parcels_id
  where (p.recipient_user_id is null and normalized_owner.parcels_id is not null)
     or (p.recipient_user_id is not null and normalized_owner.profiles_id is distinct from legacy_owner.profiles_id);
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % ParcelRecipients rows do not match historical Owner facts', v_bad;
  end if;

  select count(*) into v_bad
  from public.visitor_records vr
  left join public.profiles legacy_checkin on legacy_checkin.id = vr.checked_in_by
  left join public.visitor_record_check_ins normalized_checkin
    on normalized_checkin.visitor_records_id = vr.visitor_records_id
  where normalized_checkin.visitor_records_id is null
     or normalized_checkin.profiles_id is distinct from legacy_checkin.profiles_id
     or normalized_checkin.checked_in_at is distinct from vr.checked_in_at;
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % VisitorRecord check-in facts are not normalized', v_bad;
  end if;

  select count(*) into v_bad
  from public.visitor_records vr
  left join public.profiles legacy_checkout on legacy_checkout.id = vr.checked_out_by
  left join public.visitor_record_check_outs normalized_checkout
    on normalized_checkout.visitor_records_id = vr.visitor_records_id
  where (vr.checked_out_by is null and normalized_checkout.visitor_records_id is not null)
     or (vr.checked_out_by is not null and (
       normalized_checkout.visitor_records_id is null
       or normalized_checkout.profiles_id is distinct from legacy_checkout.profiles_id
       or normalized_checkout.checked_out_at is distinct from vr.checked_out_at
     ));
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % VisitorRecord check-out facts are not normalized', v_bad;
  end if;

  select count(*) into v_bad
  from public.parcel_collections c
  left join public.profiles legacy_collector on legacy_collector.id = c.collected_by
  left join public.profiles legacy_verifier on legacy_verifier.id = c.verified_by
  left join public.parcel_collection_collectors normalized_collector
    on normalized_collector.parcel_collections_id = c.parcel_collections_id
  left join public.parcel_collection_verifiers normalized_verifier
    on normalized_verifier.parcel_collections_id = c.parcel_collections_id
  where normalized_collector.parcel_collections_id is null
     or normalized_verifier.parcel_collections_id is null
     or normalized_collector.profiles_id is distinct from legacy_collector.profiles_id
     or normalized_verifier.profiles_id is distinct from legacy_verifier.profiles_id
     or normalized_verifier.verified_at is distinct from c.verified_at;
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % ParcelCollections actor facts are not normalized', v_bad;
  end if;

  select count(*) into v_bad
  from public.parcel_shares s
  left join public.profiles legacy_owner on legacy_owner.id = s.owner_user_id_snapshot
  left join public.profiles legacy_delegate on legacy_delegate.id = s.shared_with_user_id
  left join public.parcel_share_owners normalized_owner
    on normalized_owner.parcel_shares_id = s.parcel_shares_id
  left join public.parcel_share_recipients normalized_delegate
    on normalized_delegate.parcel_shares_id = s.parcel_shares_id
  where normalized_owner.parcel_shares_id is null
     or normalized_delegate.parcel_shares_id is null
     or normalized_owner.profiles_id is distinct from legacy_owner.profiles_id
     or normalized_delegate.profiles_id is distinct from legacy_delegate.profiles_id;
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % ParcelShares party facts are not normalized', v_bad;
  end if;

  select count(*) into v_bad
  from public.parcel_collection_credentials
  where parcels_id is null or profiles_id is null;
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % ParcelCollectionCredentials target relationships are incomplete', v_bad;
  end if;

  select count(*) into v_bad
  from public.parcel_notifications
  where parcels_id is null or profiles_id is null;
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % ParcelNotifications target relationships are incomplete', v_bad;
  end if;

  select count(*) into v_bad
  from public.parcel_shares
  where parcels_id is null;
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % ParcelShares target Parcel relationships are incomplete', v_bad;
  end if;

  select count(*) into v_bad
  from public.audit_logs a
  left join public.profiles p on p.id = a.actor_id
  where (a.actor_id is null and a.profiles_id is not null)
     or (a.actor_id is not null and a.profiles_id is distinct from p.profiles_id);
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % AuditLogs actor relationships are inconsistent', v_bad;
  end if;

  select count(*) into v_bad
  from app_private.registration_access_keys k
  left join public.residential_units u on u.id = k.unit_id
  where (k.unit_id is null and k.residential_units_id is not null)
     or (k.unit_id is not null and k.residential_units_id is distinct from u.residential_units_id);
  if v_bad > 0 then
    raise exception 'Phase 3B stopped: % RegistrationAccessKeys Unit relationships are inconsistent', v_bad;
  end if;
end;
$preflight$;

-- Retire the four old actor-to-child mirroring triggers.
drop trigger if exists trg_sync_visitor_record_relationships on public.visitor_records;
drop trigger if exists trg_sync_parcel_relationships on public.parcels;
drop trigger if exists trg_sync_parcel_collection_relationships on public.parcel_collections;
drop trigger if exists trg_sync_parcel_share_relationships on public.parcel_shares;

-- Retire the eleven old-FK-to-target-FK mirroring triggers.
drop trigger if exists trg_unit_memberships_sync_target_fks on public.unit_memberships;
drop trigger if exists trg_visitor_pre_approvals_sync_target_fks on public.visitor_pre_approvals;
drop trigger if exists trg_visitor_passes_sync_target_fks on public.visitor_passes;
drop trigger if exists trg_visitor_records_sync_target_fks on public.visitor_records;
drop trigger if exists trg_parcels_sync_target_fks on public.parcels;
drop trigger if exists trg_parcel_collection_credentials_sync_target_fks on public.parcel_collection_credentials;
drop trigger if exists trg_parcel_collections_sync_target_fks on public.parcel_collections;
drop trigger if exists trg_parcel_notifications_sync_target_fks on public.parcel_notifications;
drop trigger if exists trg_parcel_shares_sync_target_fks on public.parcel_shares;
drop trigger if exists trg_audit_logs_sync_target_fks on public.audit_logs;
drop trigger if exists trg_registration_access_keys_sync_target_fks on app_private.registration_access_keys;

drop function if exists app_private.sync_visitor_record_relationships();
drop function if exists app_private.sync_parcel_relationships();
drop function if exists app_private.sync_parcel_collection_relationships();
drop function if exists app_private.sync_parcel_share_relationships();
drop function if exists app_private.sync_unit_memberships_target_fks();
drop function if exists app_private.sync_visitor_pre_approvals_target_fks();
drop function if exists app_private.sync_visitor_passes_target_fks();
drop function if exists app_private.sync_visitor_records_target_fks();
drop function if exists app_private.sync_parcels_target_fks();
drop function if exists app_private.sync_parcel_collection_credentials_target_fks();
drop function if exists app_private.sync_parcel_collections_target_fks();
drop function if exists app_private.sync_parcel_notifications_target_fks();
drop function if exists app_private.sync_parcel_shares_target_fks();
drop function if exists app_private.sync_audit_logs_target_fks();
drop function if exists app_private.sync_registration_access_keys_target_fks();

-- Turn generated aliases into independent target identifiers while preserving
-- every existing target UUID and all child/FK references.
alter table public.residential_units alter column residential_units_id drop expression;
alter table public.residential_units alter column residential_units_id set default gen_random_uuid();

alter table public.unit_memberships alter column unit_memberships_id drop expression;
alter table public.unit_memberships alter column unit_memberships_id set default gen_random_uuid();

alter table public.visitor_pre_approvals alter column visitor_pre_approvals_id drop expression;
alter table public.visitor_pre_approvals alter column visitor_pre_approvals_id set default gen_random_uuid();

alter table public.visitor_passes alter column visitor_passes_id drop expression;
alter table public.visitor_passes alter column visitor_passes_id set default gen_random_uuid();

alter table public.visitor_records alter column visitor_records_id drop expression;
alter table public.visitor_records alter column visitor_records_id set default gen_random_uuid();

alter table public.parcels alter column parcels_id drop expression;
alter table public.parcels alter column parcels_id set default gen_random_uuid();

alter table public.parcel_collection_credentials alter column parcel_collection_credentials_id drop expression;
alter table public.parcel_collection_credentials alter column parcel_collection_credentials_id set default gen_random_uuid();

alter table public.parcel_collections alter column parcel_collections_id drop expression;
alter table public.parcel_collections alter column parcel_collections_id set default gen_random_uuid();

alter table public.parcel_notifications alter column parcel_notifications_id drop expression;
alter table public.parcel_notifications alter column parcel_notifications_id set default gen_random_uuid();

alter table public.parcel_shares alter column parcel_shares_id drop expression;
alter table public.parcel_shares alter column parcel_shares_id set default gen_random_uuid();

alter table app_private.registration_access_keys alter column registration_access_keys_id drop expression;
alter table app_private.registration_access_keys alter column registration_access_keys_id set default gen_random_uuid();

-- AuditLogs uses a bigint surrogate. Move identity generation to the target PK.
alter table public.audit_logs alter column audit_logs_id drop expression;
alter table public.audit_logs alter column id drop identity if exists;
alter table public.audit_logs alter column audit_logs_id add generated by default as identity;
select setval(
  pg_get_serial_sequence('public.audit_logs', 'audit_logs_id'),
  coalesce((select max(audit_logs_id) from public.audit_logs), 0) + 1,
  false
);

-- Drop all old relationship and flattened actor/time columns. The normalized
-- child tables and target-named FK columns now hold every relationship fact.
alter table public.unit_memberships
  drop column unit_id,
  drop column user_id;

alter table public.visitor_pre_approvals
  drop column unit_id,
  drop column created_by;

alter table public.visitor_passes
  drop column preapproval_id;

alter table public.visitor_records
  drop column preapproval_id,
  drop column unit_id,
  drop column checked_in_by,
  drop column checked_in_at,
  drop column checked_out_by,
  drop column checked_out_at;

alter table public.parcels
  drop column unit_id,
  drop column received_by,
  drop column recipient_user_id;

alter table public.parcel_collection_credentials
  drop column parcel_id,
  drop column authorized_user_id;

alter table public.parcel_collections
  drop column parcel_id,
  drop column collected_by,
  drop column verified_by,
  drop column verified_at;

alter table public.parcel_notifications
  drop column parcel_id,
  drop column recipient_user_id;

alter table public.parcel_shares
  drop column parcel_id,
  drop column owner_user_id_snapshot,
  drop column shared_with_user_id;

alter table public.audit_logs
  drop column actor_id;

alter table app_private.registration_access_keys
  drop column unit_id;

-- The former "id" aliases are no longer used by any relationship. Profiles.id
-- and UserNotifications.id are deliberately retained as Auth UUID foreign keys.
alter table public.residential_units drop column id;
alter table public.unit_memberships drop column id;
alter table public.visitor_pre_approvals drop column id;
alter table public.visitor_passes drop column id;
alter table public.visitor_records drop column id;
alter table public.parcels drop column id;
alter table public.parcel_collection_credentials drop column id;
alter table public.parcel_collections drop column id;
alter table public.parcel_notifications drop column id;
alter table public.parcel_shares drop column id;
alter table public.audit_logs drop column id;
alter table app_private.registration_access_keys drop column id;

-- Target relationship nullability follows the confirmed model.
alter table public.unit_memberships
  alter column residential_units_id set not null,
  alter column profiles_id set not null;
alter table public.visitor_pre_approvals
  alter column residential_units_id set not null,
  alter column profiles_id set not null;
alter table public.visitor_passes
  alter column visitor_pre_approvals_id set not null;
alter table public.parcels
  alter column residential_units_id set not null;
alter table public.parcel_collection_credentials
  alter column parcels_id set not null,
  alter column profiles_id set not null;
alter table public.parcel_collections
  alter column parcels_id set not null;
alter table public.parcel_notifications
  alter column parcels_id set not null,
  alter column profiles_id set not null;
alter table public.parcel_shares
  alter column parcels_id set not null;

-- No old FK/flattened-actor columns remain on the normalized source tables.
do $assert$
declare
  v_old_count bigint;
begin
  select count(*) into v_old_count
  from information_schema.columns
  where (table_schema, table_name, column_name) in (
    ('public','unit_memberships','unit_id'),
    ('public','unit_memberships','user_id'),
    ('public','visitor_pre_approvals','unit_id'),
    ('public','visitor_pre_approvals','created_by'),
    ('public','visitor_passes','preapproval_id'),
    ('public','visitor_records','preapproval_id'),
    ('public','visitor_records','unit_id'),
    ('public','visitor_records','checked_in_by'),
    ('public','visitor_records','checked_in_at'),
    ('public','visitor_records','checked_out_by'),
    ('public','visitor_records','checked_out_at'),
    ('public','parcels','unit_id'),
    ('public','parcels','received_by'),
    ('public','parcels','recipient_user_id'),
    ('public','parcel_collection_credentials','parcel_id'),
    ('public','parcel_collection_credentials','authorized_user_id'),
    ('public','parcel_collections','parcel_id'),
    ('public','parcel_collections','collected_by'),
    ('public','parcel_collections','verified_by'),
    ('public','parcel_collections','verified_at'),
    ('public','parcel_notifications','parcel_id'),
    ('public','parcel_notifications','recipient_user_id'),
    ('public','parcel_shares','parcel_id'),
    ('public','parcel_shares','owner_user_id_snapshot'),
    ('public','parcel_shares','shared_with_user_id'),
    ('public','audit_logs','actor_id'),
    ('app_private','registration_access_keys','unit_id')
  );
  if v_old_count > 0 then
    raise exception 'Phase 3B incomplete: % legacy relationship columns remain', v_old_count;
  end if;

  if exists (
    select 1
    from pg_trigger
    where not tgisinternal
      and tgname in (
        'trg_sync_visitor_record_relationships',
        'trg_sync_parcel_relationships',
        'trg_sync_parcel_collection_relationships',
        'trg_sync_parcel_share_relationships',
        'trg_unit_memberships_sync_target_fks',
        'trg_visitor_pre_approvals_sync_target_fks',
        'trg_visitor_passes_sync_target_fks',
        'trg_visitor_records_sync_target_fks',
        'trg_parcels_sync_target_fks',
        'trg_parcel_collection_credentials_sync_target_fks',
        'trg_parcel_collections_sync_target_fks',
        'trg_parcel_notifications_sync_target_fks',
        'trg_parcel_shares_sync_target_fks',
        'trg_audit_logs_sync_target_fks',
        'trg_registration_access_keys_sync_target_fks'
      )
  ) then
    raise exception 'Phase 3B incomplete: legacy relationship synchronization triggers remain';
  end if;
end;
$assert$;

-- The old Unit create RPC bypasses generated access-key creation and is not
-- used by the Android API. Keep only the target-aware Unit workflow.
drop function if exists public.admin_create_unit(text, text, text);
drop function if exists public.admin_create_unit(text, text, text, text);

notify pgrst, 'reload schema';
commit;
