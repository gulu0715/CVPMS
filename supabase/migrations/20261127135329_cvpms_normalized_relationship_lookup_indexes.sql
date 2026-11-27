-- Indexes for target FK paths and normalized child relationships.
begin;

create index if not exists ix_parcel_shares_parcels_created_at
  on public.parcel_shares(parcels_id, created_at desc);

create index if not exists ix_parcel_share_owners_profiles_shares
  on public.parcel_share_owners(profiles_id, parcel_shares_id);

create index if not exists ix_parcel_share_recipients_profiles_shares
  on public.parcel_share_recipients(profiles_id, parcel_shares_id);

create index if not exists ix_parcel_collection_credentials_profiles_parcels
  on public.parcel_collection_credentials(profiles_id, parcels_id);

create index if not exists ix_registration_access_keys_residential_units_history
  on app_private.registration_access_keys(residential_units_id, created_at desc)
  where residential_units_id is not null;

commit;
