-- 017 · Đường duyệt của Admin
--
-- Ba việc chỉ Admin được làm, mỗi việc một hàm, chỉ service_role gọi được.
-- Trong lúc dev: gọi thẳng từ SQL editor (chạy bằng postgres) — cách dùng ở
-- mục "Việc của Admin trong lúc dev" của CLAUDE.md. Về sau: web Admin qua
-- Spring Boot, sau khi đã xác thực JWT. Vai trò ADMIN của người duyệt được
-- kiểm ở đây, cạnh quyền mà hàm nắm giữ, chứ không ở tầng gọi.
--
--   review_pharmacist_application  · DFOI-14, dựng lại theo cột của 013.
--                                    Chữ ký giữ y nguyên 007: PharmacistService
--                                    của Spring Boot gọi đúng bốn tham số này.
--   review_payout_change           · DFOI-208 AC3/AC4
--   verify_credential              · DFOI-194 AC5
--
-- Trigger tự duyệt của 013 vẫn còn (dev), nên hồ sơ mới không bao giờ đứng
-- PENDING để review_pharmacist_application có việc làm. Có 017 rồi thì chạy
-- 014 lúc nào cũng được mà không khoá cửa vào chế độ dược sĩ.
--
-- Chạy trong Supabase SQL editor. Chạy lại được.

begin;

-- DFOI-208 AC4 · lý do từ chối để dược sĩ đọc trên p32.
alter table public.payout_accounts
  add column if not exists rejection_reason text;

-- ---------------------------------------------------------------------------
-- Hồ sơ dược sĩ. Chỉ đổi status; trigger grant_pharmacist_on_approval (013)
-- cấp role PHARMACIST và tạo hồ sơ, tài khoản nhận tiền, CCHN — một đường duy
-- nhất. reviewed_by phải được ghi TRƯỚC khi trigger chạy: trigger chép nó sang
-- payout_accounts.verified_by.
--
-- 013 drop nhầm chữ ký (uuid, boolean, text, uuid) — hàm của 007 là
-- (uuid, uuid, boolean, text), nên bản 007 có thể vẫn nằm trong DB, hỏng vì
-- ghi cột admin_notes đã mất. Cùng chữ ký, cùng kiểu trả về, cùng tên tham số
-- và default, nên create or replace ghi đè thẳng lên nó.

create or replace function public.review_pharmacist_application(
  p_application uuid,
  p_admin       uuid,
  p_approve     boolean,
  p_notes       text default null
)
returns text
language plpgsql
set search_path = ''
as $fn$
declare
  v_status text;
begin
  if (select role from public.users where id = p_admin) is distinct from 'ADMIN' then
    raise exception 'not an admin';
  end if;

  select status into v_status
    from public.pharmacist_applications where id = p_application
    for update;
  if not found then
    raise exception 'application not found';
  end if;
  if v_status <> 'PENDING' then
    raise exception 'already reviewed';
  end if;
  if p_approve is null then
    raise exception 'approve required';
  end if;
  if not p_approve and coalesce(trim(p_notes), '') = '' then
    raise exception 'reason required';
  end if;

  update public.pharmacist_applications
     set status = case when p_approve then 'APPROVED' else 'REJECTED' end,
         rejection_reason = case when p_approve then null else trim(p_notes) end,
         reviewed_by = p_admin,
         reviewed_at = now()
   where id = p_application;

  return case when p_approve then 'APPROVED' else 'REJECTED' end;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Đề nghị đổi tài khoản nhận tiền (BR-38/BR-74). Bản VERIFIED cũ không bị
-- đụng: "bản đang dùng" là VERIFIED có verified_at mới nhất (index
-- payout_verified_by_user của 013), nên duyệt xong bản mới tự thay chỗ, còn
-- từ chối thì bản cũ vẫn là bản dùng.

create or replace function public.review_payout_change(
  p_payout  uuid,
  p_admin   uuid,
  p_approve boolean,
  p_reason  text default null
)
returns text
language plpgsql
set search_path = ''
as $fn$
declare
  v_status text;
begin
  if (select role from public.users where id = p_admin) is distinct from 'ADMIN' then
    raise exception 'not an admin';
  end if;

  select status into v_status
    from public.payout_accounts where id = p_payout
    for update;
  if not found then
    raise exception 'payout change not found';
  end if;
  if v_status <> 'PENDING' then
    raise exception 'already reviewed';
  end if;
  if p_approve is null then
    raise exception 'approve required';
  end if;
  if not p_approve and coalesce(trim(p_reason), '') = '' then
    raise exception 'reason required';
  end if;

  update public.payout_accounts
     set status = case when p_approve then 'VERIFIED' else 'REJECTED' end,
         rejection_reason = case when p_approve then null else trim(p_reason) end,
         verified_by = case when p_approve then p_admin end,
         verified_at = case when p_approve then now() end
   where id = p_payout;

  return case when p_approve then 'VERIFIED' else 'REJECTED' end;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Chứng chỉ tải lên sau khi đã được duyệt (CME gia hạn…). Không có trạng thái
-- "từ chối": giấy tờ sai thì Admin báo qua khiếu nại, dược sĩ tải lại.

create or replace function public.verify_credential(
  p_credential uuid,
  p_admin      uuid
)
returns void
language plpgsql
set search_path = ''
as $fn$
begin
  if (select role from public.users where id = p_admin) is distinct from 'ADMIN' then
    raise exception 'not an admin';
  end if;

  update public.pharmacist_credentials
     set verified = true
   where id = p_credential and not verified;
  if not found then
    raise exception 'credential not found or already verified';
  end if;
end;
$fn$;

revoke execute on function public.review_pharmacist_application(uuid, uuid, boolean, text) from public, anon, authenticated;
grant  execute on function public.review_pharmacist_application(uuid, uuid, boolean, text) to service_role;
revoke execute on function public.review_payout_change(uuid, uuid, boolean, text) from public, anon, authenticated;
grant  execute on function public.review_payout_change(uuid, uuid, boolean, text) to service_role;
revoke execute on function public.verify_credential(uuid, uuid) from public, anon, authenticated;
grant  execute on function public.verify_credential(uuid, uuid) to service_role;

commit;

-- ---------------------------------------------------------------------------
-- Kiểm tra.
--
-- Ba hàm, mỗi hàm chỉ service_role (và chủ sở hữu postgres) được gọi:
--   select p.proname, r.rolname
--     from pg_proc p
--     join pg_namespace n on n.oid = p.pronamespace
--     cross join lateral aclexplode(p.proacl) a
--     join pg_roles r on r.oid = a.grantee
--    where n.nspname = 'public'
--      and p.proname in ('review_pharmacist_application',
--                        'review_payout_change', 'verify_credential')
--    order by 1, 2;
--   → mỗi hàm: postgres, service_role. Thấy anon hay authenticated là SAI.
--
-- Cột mới:
--   select column_name from information_schema.columns
--    where table_name = 'payout_accounts' and column_name = 'rejection_reason';
--   → 1 dòng
