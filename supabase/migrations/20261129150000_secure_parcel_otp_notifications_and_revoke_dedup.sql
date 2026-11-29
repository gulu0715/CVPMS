-- Keep parcel arrival/share notices free of OTP plaintext.
-- Only the authenticated Resident who requests an OTP receives a newly generated code.
-- Remove the legacy share-revocation trigger because every supported revoke workflow
-- already creates its own dedicated parcel_share_revoked notification.

begin;

create or replace function app_private.issue_parcel_collection_otp_notification(
  p_parcels_id uuid,
  p_profiles_id uuid,
  p_actor_profiles_id uuid,
  p_notification_type text,
  p_notification_title text,
  p_notification_intro text
)
returns table(collection_otp text, otp_expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_otp text;
  v_random bytea;
  v_number bigint;
  v_expires_at timestamptz := now() + interval '15 minutes';
  v_message text;
  v_updated_rows bigint;
  v_self_request boolean := p_actor_profiles_id = p_profiles_id;
begin
  if p_notification_type not in ('parcel_received', 'parcel_shared') then
    raise exception 'parcel_otp_notification_type_invalid';
  end if;
  if p_parcels_id is null or p_profiles_id is null or p_actor_profiles_id is null then
    raise exception 'parcel_otp_notification_target_required';
  end if;

  -- A Guard/Owner action creates a notice only. It must never pre-generate
  -- somebody else's credential. A Resident's own OTP RPC is the only path
  -- where actor and recipient IDs are equal and an OTP is generated.
  if v_self_request then
    v_random := extensions.gen_random_bytes(4);
    v_number := get_byte(v_random, 0)::bigint * 16777216
              + get_byte(v_random, 1)::bigint * 65536
              + get_byte(v_random, 2)::bigint * 256
              + get_byte(v_random, 3)::bigint;
    v_otp := lpad((100000 + (v_number % 900000))::text, 6, '0');

    insert into public.parcel_collection_credentials(
      parcels_id, profiles_id, otp_hash, expires_at,
      failed_attempts, locked_until, used_at, revoked_at
    )
    values (
      p_parcels_id, p_profiles_id,
      extensions.crypt(v_otp, extensions.gen_salt('bf')),
      v_expires_at, 0, null, null, null
    )
    on conflict (parcels_id, profiles_id) do update
      set otp_hash = excluded.otp_hash,
          expires_at = excluded.expires_at,
          failed_attempts = 0,
          locked_until = null,
          used_at = null,
          revoked_at = null;
  end if;

  -- Kept in the function signature for compatibility. Notification copy is
  -- intentionally selected here so an old caller cannot insert OTP plaintext.
  if v_self_request then
    if p_notification_type = 'parcel_received' then
      v_message := 'Your personal collection code has been refreshed. It is shown only in this active CVPMS App session and is never included in notifications.';
    else
      v_message := 'Your personal Delegate collection code has been refreshed. It is shown only in this active CVPMS App session and is never included in notifications.';
    end if;
  elsif p_notification_type = 'parcel_received' then
    v_message := 'A parcel has been assigned to you. Open My Parcels and generate your personal collection code when you are ready to collect it.';
  else
    v_message := 'A household member shared a parcel with you. Open Shared With Me and generate your own collection code when you are ready to collect it.';
  end if;

  update public.parcel_notifications n
  set title = p_notification_title,
      message = v_message,
      read_at = null,
      created_at = now()
  where n.parcel_notifications_id = (
    select prior.parcel_notifications_id
    from public.parcel_notifications prior
    where prior.parcels_id = p_parcels_id
      and prior.profiles_id = p_profiles_id
      and prior.notification_type = p_notification_type
    order by prior.created_at desc, prior.parcel_notifications_id desc
    limit 1
  );
  get diagnostics v_updated_rows = row_count;

  if v_updated_rows = 0 then
    insert into public.parcel_notifications(
      parcels_id, profiles_id, notification_type, title, message
    )
    values (
      p_parcels_id, p_profiles_id, p_notification_type,
      p_notification_title, v_message
    );
  end if;

  -- Only the Resident's own OTP request is audited as an OTP generation.
  if not v_self_request then
    return;
  end if;

  insert into public.audit_logs(profiles_id, action, entity_type, entity_id, metadata)
  values (
    p_actor_profiles_id, 'parcel_collection_otp_generated', 'parcel', p_parcels_id::text,
    jsonb_build_object(
      'recipient_profiles_id', p_profiles_id,
      'expires_at', v_expires_at,
      'notification_type', p_notification_type
    )
  );

  return query select v_otp, v_expires_at;
end;
$function$;

revoke all on function app_private.issue_parcel_collection_otp_notification(uuid, uuid, uuid, text, text, text)
  from public, anon, authenticated, service_role;

-- All supported revocation paths (Resident revoke, Admin membership removal,
-- Resident Unit change) already insert exactly one notification for the
-- affected party. The old trigger rewrote the grant notice as well, causing
-- a duplicate. Retire that second notification source.
drop trigger if exists trg_invalidate_revoked_parcel_share_notification on public.parcel_shares;
drop function if exists app_private.invalidate_revoked_parcel_share_notification();

-- Revoke unused credentials whose plaintext was previously persisted in an
-- inbox message. Users must explicitly generate a fresh OTP in their own session.
update public.parcel_collection_credentials c
set revoked_at = now()
where c.used_at is null
  and c.revoked_at is null
  and exists (
    select 1
    from public.parcel_notifications n
    where n.parcels_id = c.parcels_id
      and n.profiles_id = c.profiles_id
      and n.message ~* 'collection code:'
  );

-- Redact legacy plaintext without deleting the notification or changing its
-- read state/timestamp. The replacement directs the recipient to generate a
-- fresh code in the correct Resident parcel list.
update public.parcel_notifications n
set message = case
  when n.notification_type = 'parcel_shared' then
    'Your previous collection code has been removed from notifications for security. Open Shared With Me and generate a new personal code before collecting.'
  else
    'Your previous collection code has been removed from notifications for security. Open My Parcels and generate a new personal code before collecting.'
end
where n.message ~* 'collection code:';

-- Remove only the duplicate row produced by the old trigger, and only when
-- its dedicated replacement arrived in the same transaction/time window.
delete from public.parcel_notifications legacy
where legacy.notification_type = 'parcel_shared'
  and legacy.title = 'Parcel access revoked'
  and legacy.message ilike '%previously delivered collection code is invalidated%'
  and exists (
    select 1
    from public.parcel_notifications dedicated
    where dedicated.parcels_id = legacy.parcels_id
      and dedicated.profiles_id = legacy.profiles_id
      and dedicated.notification_type = 'parcel_share_revoked'
      and dedicated.created_at between legacy.created_at - interval '1 minute'
                                   and legacy.created_at + interval '1 minute'
  );

commit;
