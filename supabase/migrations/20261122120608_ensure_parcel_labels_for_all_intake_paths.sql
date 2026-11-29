-- Keep parcel identification names populated for every intake path,
-- including local demo fixtures and older clients which insert parcels directly.

create or replace function app_private.populate_parcel_label()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.parcel_label is null or btrim(new.parcel_label) = '' then
    new.parcel_label := left(coalesce(
      nullif(btrim(new.description), ''),
      nullif(concat_ws(
        ' · ',
        nullif(btrim(new.courier_name), ''),
        nullif(right(nullif(btrim(new.tracking_reference), ''), 6), '')
      ), ''),
      nullif(btrim(new.courier_name), ''),
      'Parcel ' || left(new.id::text, 8)
    ), 80);
  end if;
  return new;
end;
$function$;

revoke all on function app_private.populate_parcel_label() from public, anon, authenticated, service_role;

drop trigger if exists trg_parcels_populate_parcel_label on public.parcels;
create trigger trg_parcels_populate_parcel_label
before insert or update of parcel_label, description, courier_name, tracking_reference
on public.parcels
for each row execute function app_private.populate_parcel_label();

update public.parcels
set parcel_label = null
where nullif(trim(parcel_label), '') is null;

notify pgrst, 'reload schema';
