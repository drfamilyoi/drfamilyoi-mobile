-- 107 · Token của phiên đã bị thu hồi bị từ chối ngay (DFOI-388).
--
-- VÌ SAO CẦN
-- Đổi mật khẩu ở máy A thì app gọi signOut(scope: others): GoTrue xoá các phiên khác khỏi
-- auth.sessions, máy B không làm mới token được nữa. Nhưng access token B đang cầm còn sống tới
-- 1 giờ, và PostgREST chỉ kiểm chữ ký + hạn — đo trên live 10/11/2026 sau logout?scope=others:
-- /auth/v1/user của B 403 session_not_found, /rest/v1 của B vẫn 200.
--
-- CÁCH LÀM
-- Hàm pre-request của PostgREST (chạy trước mọi request REST/RPC): token `authenticated` có
-- `session_id` mà phiên đó không còn trong auth.sessions → 401, header `X-Session-Revoked: 1`.
-- App thấy header là đăng xuất trên máy đó và về S02 (SessionGuardClient). BE (Spring Boot) tự
-- kiểm phiên bằng GoTrue trong RevokedSessionFilter — PostgREST của BE chạy bằng service_role.
-- anon, service_role và token không có session_id đi qua như cũ. Storage và Realtime không qua
-- PostgREST nên không được kiểm ở đây.
-- Cũng áp cho đăng xuất thường: token của máy vừa đăng xuất chết luôn, không chờ hết hạn.
--
-- RỦI RO: hàm này chạy trên MỌI request REST. Lỗi trong hàm = cả app lỗi. Gỡ ngay:
--   alter role authenticator reset pgrst.db_pre_request; notify pgrst, 'reload config';
--
-- Chạy lại được. Không cần chạy sau migration nào; app cũ vẫn chạy (chỉ nhận 401 thay vì
-- tự đăng xuất).

create or replace function public.reject_revoked_session()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  claims jsonb := nullif(current_setting('request.jwt.claims', true), '')::jsonb;
  sid uuid := (claims ->> 'session_id')::uuid;
begin
  if sid is null or claims ->> 'role' is distinct from 'authenticated' then
    return;
  end if;
  if not exists (select 1 from auth.sessions where id = sid) then
    raise sqlstate 'PGRST' using
      message = '{"code":"SESSION_REVOKED","message":"session revoked"}',
      detail = '{"status":401,"headers":{"X-Session-Revoked":"1"}}';
  end if;
end;
$$;

-- PostgREST gọi hàm bằng role của request, nên cả ba role phải gọi được.
revoke all on function public.reject_revoked_session() from public;
grant execute on function public.reject_revoked_session() to anon, authenticated, service_role;

alter role authenticator set pgrst.db_pre_request = 'public.reject_revoked_session';
notify pgrst, 'reload config';

-- ---------------------------------------------------------------------------
-- Kiểm tra.
--
-- 1. Đã gắn:  select rolconfig from pg_roles where rolname = 'authenticator';
--    → có pgrst.db_pre_request=public.reject_revoked_session
-- 2. Tài khoản QA (qa.member2): đăng nhập hai lần lấy token A, B; POST
--    /auth/v1/logout?scope=others bằng A; GET /rest/v1/users?select=id&limit=1 bằng B
--    → 401, header x-session-revoked: 1. Cùng câu bằng A → 200. Không token (anon) → như cũ.
-- 3. BE còn chạy: GET https://drfamilyoi-backend.onrender.com/me bằng A → 200.
