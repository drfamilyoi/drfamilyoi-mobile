-- 020 · Chỉ chủ hồ sơ đọc được suspension_reason.
--
-- VÌ SAO CẦN
-- Policy profiles_read (013) mở mọi hàng pharmacist_profiles cho mọi người đã
-- đăng nhập — đúng, vì người bệnh cần xem hồ sơ dược sĩ. Nhưng policy lọc theo
-- HÀNG, nên nó mở cả cột suspension_reason: ai cũng đọc được lý do Admin tạm
-- ngưng một dược sĩ (có thể là khiếu nại, vi phạm).
--
-- Cùng cách với 004/018: grant theo CỘT. authenticated được SELECT mọi cột trừ
-- suspension_reason; chủ hồ sơ đọc lý do của chính mình qua my_suspension_reason().
--
-- HỆ QUẢ CHO CODE
-- `select=*` trên pharmacist_profiles giờ bị từ chối ("permission denied"),
-- vì `*` gồm cả cột bị giấu. Liệt kê cột ra. Thêm cột mới vào bảng thì phải
-- thêm vào grant dưới đây, không thì không ai đọc được cột đó.
--
-- Không ảnh hưởng: service_role (Spring Boot, BE Render), SQL editor, các
-- trigger/hàm security definer.
--
-- Chạy trong Supabase SQL editor. Chạy lại được.

begin;

revoke select on public.pharmacist_profiles from anon, authenticated;
grant select (user_id, application_id, licence_number, licence_issuer,
              licence_expires_on, workplace, years_experience, bio,
              specialties, languages, on_duty, suspended,
              booking_slot_minutes, created_at, updated_at)
  on public.pharmacist_profiles to authenticated;

create or replace function public.my_suspension_reason()
returns text
language sql stable
security definer set search_path = public
as $$
  select suspension_reason from public.pharmacist_profiles
   where user_id = auth.uid();
$$;

revoke execute on function public.my_suspension_reason() from public, anon;
grant  execute on function public.my_suspension_reason() to authenticated;

commit;

-- ---------------------------------------------------------------------------
-- Kiểm tra.
--
-- 1. Mọi cột trừ suspension_reason:
--   select column_name from information_schema.column_privileges
--    where table_name = 'pharmacist_profiles' and grantee = 'authenticated'
--      and privilege_type = 'SELECT'
--    order by 1;
--   → 15 dòng, không có suspension_reason
--
-- 2. Thử như một người dùng bất kỳ (thay <uid>):
--   begin;
--   set local role authenticated;
--   set local request.jwt.claims = '{"sub": "<uid>", "role": "authenticated"}';
--   select suspension_reason from public.pharmacist_profiles limit 1;
--   → ERROR: permission denied for table pharmacist_profiles
--   select public.my_suspension_reason();
--   → lý do của chính <uid>, hoặc null
--   rollback;
