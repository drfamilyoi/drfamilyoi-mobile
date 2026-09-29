-- 023 · Số người dùng hoạt động trong 30 ngày (MAU), cho app hiển thị.
--
-- "Hoạt động" = có phiên được làm mới token trong 30 ngày (mở app là làm mới),
-- hoặc đăng nhập trong 30 ngày. Không cần client ghi gì thêm: Supabase Auth đã
-- ghi sẵn cả hai. Đăng xuất rồi không quay lại thì rơi khỏi số sau 30 ngày.
--
-- Chỉ trả về một con số, không lộ ai là ai. Mở cho `authenticated` (màn sau
-- đăng nhập, vd S14). Muốn hiện ở S02 (chưa đăng nhập) thì thêm `anon` vào
-- dòng grant — ai cầm publishable key cũng đọc được con số này.
--
-- Chạy trong Supabase SQL editor. Chạy lại được.

create or replace function public.monthly_active_users()
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  -- ponytail: đếm thẳng trên auth, đủ nhanh tới vài chục nghìn user; nhiều hơn thì cache vào một bảng bằng cron
  select count(*) from (
    select user_id from auth.sessions
     where updated_at > now() - interval '30 days'
        or refreshed_at > (now() at time zone 'utc') - interval '30 days'  -- cột này không có tz, GoTrue ghi UTC
    union
    select id from auth.users
     where last_sign_in_at > now() - interval '30 days'
  ) active;
$$;

revoke all on function public.monthly_active_users() from public, anon;
grant execute on function public.monthly_active_users() to authenticated;

-- Kiểm tra:
--   select public.monthly_active_users();                    -- một số >= 1 (chính bạn, nếu vừa dùng app)
--   select count(*) from auth.users
--    where last_sign_in_at > now() - interval '30 days';      -- phải <= số ở trên
--   select has_function_privilege('anon', 'public.monthly_active_users()', 'execute');  -- false
