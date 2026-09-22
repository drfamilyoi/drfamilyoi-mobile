-- 015 · Trả lại khoá ngoại pharmacist_profiles.application_id → pharmacist_applications.
--
-- VÌ SAO MẤT
-- Mục 0 của 013 mở đầu bằng `drop table public.pharmacist_applications cascade`.
-- CASCADE cuốn theo mọi khoá ngoại trỏ vào nó — trong đó có
-- pharmacist_profiles_application_id_fkey. Lần chạy 013 đầu tiên không sao
-- (pharmacist_profiles chưa tồn tại, được tạo sau đó kèm khoá ngoại), nhưng
-- 013 được quảng cáo là chạy lại được: lần chạy thứ hai drop khoá ngoại, rồi
-- `create table if not exists pharmacist_profiles` là no-op nên không dựng lại.
--
-- HẬU QUẢ
-- PostgREST không còn quan hệ để embed, nên p07/p08 (`PharmacistRepo.profile()`,
-- select `pharmacist_profiles` kèm `pharmacist_applications(certificate_name)`)
-- fail bằng PGRST200 → guard() dịch thành 'Máy chủ từ chối yêu cầu.'
--
-- Chạy trong Supabase SQL editor. Chạy lại được.

begin;

alter table public.pharmacist_profiles
  drop constraint if exists pharmacist_profiles_application_id_fkey;

alter table public.pharmacist_profiles
  add constraint pharmacist_profiles_application_id_fkey
  foreign key (application_id) references public.pharmacist_applications (id);

commit;

-- PostgREST cache schema; không reload thì embed vẫn báo PGRST200.
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- KIỂM TRA — mong đợi 1 dòng:
--
-- select conname from pg_constraint
--  where conrelid = 'public.pharmacist_profiles'::regclass and contype = 'f'
--    and conname = 'pharmacist_profiles_application_id_fkey';
