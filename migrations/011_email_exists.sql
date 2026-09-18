-- 011 · email_taken() — hỏi "email này đã có tài khoản chưa" mà không đọc auth.users.
--
-- VÌ SAO CẦN
-- Luồng đăng ký là OTP-trước (xem CLAUDE.md), nên S05 không thể dựa vào lỗi
-- "already registered" của signUp() — signInWithOtp() không bao giờ báo lỗi đó.
-- Không có hàm này thì gõ một email đã đăng ký vào S05 sẽ lặng lẽ gửi mã và
-- S03 đẩy thẳng về trang chủ; người dùng tưởng mình vừa tạo tài khoản mới.
-- Chiều ngược lại ở S04: gửi mã reset cho email chưa có tài khoản cũng không
-- báo gì, người dùng ngồi chờ một mã không bao giờ tới.
--
-- "ĐÃ CÓ TÀI KHOẢN" NGHĨA LÀ users.full_name CÓ GIÁ TRỊ
-- Giống hasCompletedSignUp() ở client. Một auth user bỏ dở giữa wizard (có
-- trong auth.users, chưa có full_name) phải trả về false, nếu không người đó
-- bị khoá ngoài chính email của mình — không đăng ký tiếp được, mà cũng chưa
-- có mật khẩu để đăng nhập.
--
-- ĐÁNH ĐỔI ĐÃ BIẾT
-- Đây là một oracle dò email: ai cũng hỏi được "địa chỉ X có tài khoản không".
-- Chấp nhận, vì màn đăng nhập/đăng ký nào cũng lộ chuyện đó qua thông báo lỗi,
-- và không có nó thì hai luồng trên đều hỏng im lặng. Hàm chỉ trả về boolean,
-- không trả bất kỳ cột nào của auth.users.

create or replace function public.email_taken(p_email text)
returns boolean
language sql
security definer
set search_path = public, auth
as $$
  select exists (
    select 1
      from auth.users au
      join public.users u on u.id = au.id
     where lower(au.email) = lower(trim(p_email))
       and coalesce(btrim(u.full_name), '') <> ''
  );
$$;

revoke all on function public.email_taken(text) from public;
grant execute on function public.email_taken(text) to anon, authenticated;

-- Kiểm tra: dòng đầu phải là true nếu email đó đã đăng ký xong, dòng sau false.
--   select public.email_taken('<email đã đăng ký>');
--   select public.email_taken('khong-ton-tai@example.com');
