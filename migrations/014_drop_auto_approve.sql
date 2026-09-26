-- 014 · Gỡ tự duyệt hồ sơ. CHƯA CHẠY.
--
-- 013 mục 7b cài một trigger tự duyệt mọi hồ sơ dược sĩ ngay lúc nhận, để thử
-- được phần app sau khi được cấp quyền khi màn Admin duyệt (DFOI-14) chưa có.
-- Trigger đó cho một insert từ client tự cấp PHARMACIST cho chính mình.
--
-- CHẠY FILE NÀY TRƯỚC KHI PHÁT HÀNH. Sau khi chạy, mọi hồ sơ nằm PENDING cho
-- tới khi có người có role ADMIN update status — nên đường duyệt thật
-- (màn admin, hoặc review_pharmacist_application() dựng lại theo cột mới của
-- 013) phải sống trước, nếu không không ai thành dược sĩ được nữa.
--
-- Chạy trong Supabase SQL editor. Chạy lại được.

begin;

drop trigger if exists on_application_auto_approve on public.pharmacist_applications;
drop function if exists public.auto_approve_application();

commit;

-- ---------------------------------------------------------------------------
-- KIỂM TRA
-- Mong đợi: 0 dòng.
--
-- select tgname from pg_trigger where tgname = 'on_application_auto_approve';
