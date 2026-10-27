-- 018 · Khoá cột pharmacist_profiles: dược sĩ chỉ sửa được phần hồ sơ của mình.
--
-- VÌ SAO CẦN
-- Policy `profiles_own_update` (013) lọc theo HÀNG — `user_id = auth.uid()` —
-- nên nó mở MỌI cột của hàng đó. Supabase cấp sẵn UPDATE cả bảng cho
-- `authenticated`, nên một dược sĩ PATCH thẳng REST được:
--
--   suspended = false          tự gỡ tạm ngưng (BR-07/BR-11/BR-12)
--   suspension_reason          sửa lý do Admin ghi
--   licence_number / _issuer   đổi số CCHN mà bệnh nhân thấy như "đã thẩm định"
--   licence_expires_on         tự gia hạn CCHN
--   application_id = null      p32 mất tên trên CCHN, rơi về users.full_name
--                              (tự sửa được) → kiểm BR-14 ở client vô nghĩa
--
-- Cùng lỗi với users.role trước 004, cùng cách sửa: grant theo CỘT. Grant cột
-- AND với RLS, nên bộ lọc hàng của profiles_own_update vẫn giữ nguyên.
--
-- Bảy cột được mở là đúng những cột app ghi (lib/pharmacist/data/pharmacist_repo.dart):
--   saveProfile   → bio, specialties, languages, workplace, years_experience
--   setDuty       → on_duty
--   savePeriods   → booking_slot_minutes
-- updated_at không có trong danh sách: trigger touch_profiles (013) tự ghi nó,
-- và cột do trigger sửa không cần quyền UPDATE của người gọi.
--
-- Không ảnh hưởng: trigger grant_pharmacist_on_approval (security definer),
-- các hàm Admin của 017 (chạy bằng service_role/postgres), SQL editor.
-- Admin đặt `suspended` vẫn qua SQL editor như trước.
--
-- Chạy trong Supabase SQL editor. Chạy lại được.

begin;

revoke update on public.pharmacist_profiles from anon, authenticated;
-- years_experience đã bị 082 lấy lại (Admin đổi qua admin_set_years_experience): không cấp lại ở đây.
grant update (bio, specialties, languages, workplace,
              on_duty, booking_slot_minutes)
  on public.pharmacist_profiles to authenticated;

commit;

-- ---------------------------------------------------------------------------
-- Kiểm tra.
--
-- 1. Đúng bảy cột, không hơn (và không còn quyền UPDATE cả bảng):
--   select column_name from information_schema.column_privileges
--    where table_name = 'pharmacist_profiles' and grantee = 'authenticated'
--      and privilege_type = 'UPDATE'
--    order by 1;
--   → bio, booking_slot_minutes, languages, on_duty, specialties, workplace,
--     years_experience
--
--   select privilege_type from information_schema.table_privileges
--    where table_name = 'pharmacist_profiles' and grantee = 'authenticated'
--      and privilege_type = 'UPDATE';
--   → 0 dòng
--
-- 2. Thử như một dược sĩ (thay <uid> bằng user_id của một dược sĩ thật):
--   begin;
--   set local role authenticated;
--   set local request.jwt.claims = '{"sub": "<uid>", "role": "authenticated"}';
--   update public.pharmacist_profiles set on_duty = true where user_id = '<uid>';
--   -- → UPDATE 1
--   update public.pharmacist_profiles set suspended = false where user_id = '<uid>';
--   -- → ERROR: permission denied for table pharmacist_profiles
--   rollback;
