-- 090 · DFOI-341 · Bỏ bảng bậc giá và base_fee_vnd của 082.
-- CHẠY KHI: BE của DFOI-339 đã lên (GET/PUT /admin/consultation-pricing không còn đọc tiers)
-- và câu kiểm dưới ra 0 dòng.
--   select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
--    where n.nspname in ('public','private','dfoi_consultation')
--      and p.proname not in ('admin_update_pricing','lifecycle_base_admin_update_pricing')
--      and (p.prosrc ilike '%consultation_price_tiers%' or p.prosrc ilike '%base_fee_vnd%');
begin;
drop function if exists public.admin_update_pricing(uuid, integer, numeric, jsonb);
drop function if exists public.lifecycle_base_admin_update_pricing(uuid, integer, numeric, jsonb);
drop table if exists public.consultation_price_tiers;
alter table public.platform_settings drop column if exists base_fee_vnd;
commit;
-- Kiểm: select to_regclass('public.consultation_price_tiers');  -- NULL
