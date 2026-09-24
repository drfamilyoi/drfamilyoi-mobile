-- 016 · "Đăng ký xong" = có terms_accepted_at trong metadata auth, không phải full_name.
--
-- VÌ SAO CẦN
-- 012 lấy raw_user_meta_data ->> 'full_name' làm cờ, với giả định "Google là tài
-- khoản hoàn chỉnh ngay từ đầu". Không đúng: Google điền full_name/name ngay lần
-- đăng nhập đầu, nên tài khoản Google mới bị coi là xong và bỏ qua hẳn S46 (hồ
-- sơ) và S47 (điều khoản) — cả p51/p41 bên dược sĩ.
--
-- Giờ createAccount() (bước cuối, cả luồng email lẫn Google) ghi
-- terms_accepted_at vào metadata, và hasCompletedSignUp() ở client đọc đúng cờ
-- đó. File này làm cho email_taken() (S05/S04/p50) đồng ý với client.
--
-- BACKFILL
-- Tài khoản đã đi hết wizard trước khi có cờ này chưa có nó. Ai có mật khẩu là
-- đã tới bước cuối (mật khẩu chỉ được ghi ở createAccount(), và S04 không gửi mã
-- đặt lại cho email chưa đăng ký xong), nên được gắn cờ theo created_at.
-- Tài khoản chỉ có Google thì KHÔNG được gắn: họ chưa từng thấy S46/S47, lần
-- đăng nhập kế tiếp sẽ đi qua đúng một lần.
--
-- Chạy trong Supabase SQL editor. Chạy lại được. Chưa chạy thì người đăng ký
-- bằng email trước đây, lần đầu đăng nhập Google, bị bắt đi lại S46/S47.

begin;

update auth.users
   set raw_user_meta_data = coalesce(raw_user_meta_data, '{}'::jsonb)
         || jsonb_build_object('terms_accepted_at',
              to_char(created_at at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
 where coalesce(encrypted_password, '') <> ''
   and coalesce(btrim(raw_user_meta_data ->> 'terms_accepted_at'), '') = '';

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
       and coalesce(btrim(au.raw_user_meta_data ->> 'terms_accepted_at'), '') <> ''
  );
$$;

revoke all on function public.email_taken(text) from public;
grant execute on function public.email_taken(text) to anon, authenticated;

commit;

-- Kiểm tra:
--   select count(*) filter (where raw_user_meta_data ? 'terms_accepted_at') as xong,
--          count(*) filter (where not raw_user_meta_data ? 'terms_accepted_at') as chua
--     from auth.users;
--   select public.email_taken('<email đã đăng ký xong>');          -- true
--   select public.email_taken('<email Google mới, chưa qua S47>');  -- false
