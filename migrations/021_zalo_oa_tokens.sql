-- 021 · Chỗ giữ token Zalo OA cho Edge Function send-sms-zns.
--
-- Access token OA sống 25 giờ, refresh token dùng một lần và mỗi lần làm mới
-- lại ra cặp mới — nên không để được trong biến môi trường, phải có chỗ ghi.
-- Một hàng duy nhất (id = 1).
--
-- RLS bật, KHÔNG policy nào, và thu hồi mọi quyền của anon/authenticated:
-- chỉ service_role (Edge Function) và SQL editor chạm được. Đây là một trong
-- số ít bảng mà "RLS bật + 0 policy" là cố ý.
--
-- Chạy trong Supabase SQL editor. Chạy lại được. Nạp token đầu tiên: xem
-- docs/zns-setup.md, bước 4.

begin;

create table if not exists public.zalo_oa_tokens (
  id smallint primary key default 1 check (id = 1),
  access_token text not null default '',
  refresh_token text not null,
  expires_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.zalo_oa_tokens enable row level security;
revoke all on public.zalo_oa_tokens from anon, authenticated;

commit;

-- ---------------------------------------------------------------------------
-- Kiểm tra.
--
--   select policyname from pg_policies where tablename = 'zalo_oa_tokens';
--   → 0 dòng (cố ý)
--
--   select id, expires_at, updated_at from public.zalo_oa_tokens;
--   → sau lần gửi OTP đầu tiên, expires_at nhảy lên ~25 giờ tới
