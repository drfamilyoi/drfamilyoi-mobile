-- Booking compatibility repair found while testing DFOI-368/369.
-- Huy-manual schema change. Run after 086/090; independent of 092/093.
-- Negotiated fees intentionally return NULL tier/multiplier. The old 082 shape
-- rejected every new consultation payment after that change. Preserve historical
-- values; only remove obsolete non-null requirements. No data backfill or price change.
begin;
alter table public.payments drop constraint if exists payments_consultation_shape;
alter table public.payments add constraint payments_consultation_shape
  check (purpose <> 'CONSULTATION' or
    (pharmacist_id is not null and request is not null and list_price_vnd is not null)) not valid;
-- NOT VALID preserves the original treatment of legacy rows; new writes are checked.
commit;
