-- Keep Guard parcel metadata optional after the 3NF primary-key cutover.
-- The parcel label is generated from any available metadata, or from parcels_id.
create or replace function app_private.populate_parcel_label()
returns trigger
language plpgsql
security definer
set search_path to ''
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
      'Parcel ' || left(new.parcels_id::text, 8)
    ), 80);
  end if;
  return new;
end;
$function$;
