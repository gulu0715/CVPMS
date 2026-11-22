-- Backward compatibility for installed Guard APKs that still send four named RPC arguments.
-- Delegate to the current six-argument implementation so all Guard checks,
-- resident membership validation, parcel labelling, notifications and audit logging stay centralized.
create or replace function public.guard_register_parcel_for_resident(
  p_unit_id uuid,
  p_recipient_user_id uuid,
  p_courier_name text,
  p_parcel_label text
)
returns table(parcel_id uuid, collection_otp text, otp_expires_at timestamptz)
language sql
security invoker
set search_path = ''
as $function$
  select intake.parcel_id, intake.collection_otp, intake.otp_expires_at
  from public.guard_register_parcel_for_resident(
    p_unit_id,
    p_recipient_user_id,
    p_courier_name,
    null::text,
    null::text,
    p_parcel_label
  ) as intake;
$function$;

revoke all on function public.guard_register_parcel_for_resident(uuid, uuid, text, text) from public, anon;
grant execute on function public.guard_register_parcel_for_resident(uuid, uuid, text, text) to authenticated, service_role;

notify pgrst, 'reload schema';
