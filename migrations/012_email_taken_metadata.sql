-- 012 · email_taken() đọc full_name từ metadata của auth user, không đọc users.full_name.
--
-- VÌ SAO CẦN
-- 011 định nghĩa "đã có tài khoản" = users.full_name có giá trị. Nhưng trigger
-- on_auth_user_created (001) điền cột đó bằng phần trước '@' của email khi
-- metadata trống, vì cột NOT NULL — nên nó không bao giờ rỗng, kể cả ngay sau
-- bước OTP. Hệ quả:
--   * hasCompletedSignUp() ở client trả về true cho người vừa xác thực OTP →
--     S03 đẩy thẳng về S14, bỏ qua đặt mật khẩu (S45) và hồ sơ (S46, S47).
--   * email_taken() trả về true cho người bỏ dở wizard → quay lại S05 bị báo
--     "email đã tồn tại", không đăng ký tiếp được mà cũng chưa có mật khẩu.
--
-- CỜ ĐÚNG LÀ raw_user_meta_data ->> 'full_name'
-- Chỉ createAccount() (updateUser ở bước cuối) và Google (tài khoản hoàn chỉnh
-- ngay từ đầu, metadata có cả full_name lẫn name) mới ghi vào đó. Client đã đổi
-- hasCompletedSignUp() sang cùng quy tắc; file này làm cho S05/S04 đồng ý với S03.

create or replace function public.email_taken(p_email text)
returns boolean
language sql
security definer
set search_path = public, auth
as $$
  select exists (
    select 1
      from auth.users au
     where lower(au.email) = lower(trim(p_email))
       and coalesce(
             nullif(btrim(au.raw_user_meta_data ->> 'full_name'), ''),
             nullif(btrim(au.raw_user_meta_data ->> 'name'), '')
           ) is not null
  );
$$;

revoke all on function public.email_taken(text) from public;
grant execute on function public.email_taken(text) to anon, authenticated;

-- Kiểm tra:
--   select public.email_taken('<email đã đăng ký xong>');        -- true
--   select public.email_taken('<email mới xác thực OTP, chưa đặt mật khẩu>'); -- false
--   select public.email_taken('khong-ton-tai@example.com');        -- false
