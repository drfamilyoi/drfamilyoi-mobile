-- 118_application_precheck.sql — DFOI-336: hệ thống kiểm trước hồ sơ dược sĩ trước khi Admin duyệt.
--
-- BE (`POST /jobs/application-prechecks`, cron mỗi phút) nhận hồ sơ PENDING chưa kiểm bằng
-- claim_application_prechecks(), tải tệp từ pharmacist-docs, đọc CCHN + CCCD bằng Gemini và ghi
-- precheck_status (PASSED / NEEDS_REVIEW / FAILED) + precheck_detail (từng mục: đã nhập ↔ đọc được).
-- Admin chạy lại bằng `POST /admin/pharmacist-applications/{id}/precheck`.
--
--   * Nộp (INSERT) và nộp lại (→ PENDING) luôn xếp hàng kiểm lại: kết quả + xác nhận cũ bị xoá.
--   * Đổi precheck_status (chạy lại, kết quả mới) thì xác nhận cũ bị xoá; Admin xác nhận không đổi
--     precheck_status nên PATCH xác nhận của BE vẫn chạy.
--   * Client (anon/authenticated) không ghi được cột precheck_* — chỉ service_role / SQL editor.
--   * Cổng duyệt: chuyển sang APPROVED chỉ khi PASSED, hoặc NEEDS_REVIEW đã có Admin xác nhận
--     (precheck_acknowledged_by, BE ghi khi Admin tích ô). Áp cho MỌI đường duyệt, kể cả
--     review_pharmacist_application() trong SQL editor. Hồ sơ test dùng giấy tờ giả: đặt tay
--     `update pharmacist_applications set precheck_status = 'PASSED' where id = '<id>';` trong SQL editor.
--   * RUNNING quá 10 phút (BE chết giữa chừng) được nhận lại.
--
-- Chạy TRƯỚC khi deploy BE có DFOI-336 (BE đó đọc cột precheck_*). Từ lúc chạy tới lúc BE lên, mọi hồ sơ
-- PENDING không duyệt được (chưa kiểm) và cron gọi vào 404 mỗi phút — vô hại. Chạy lại được.

alter table public.pharmacist_applications
  add column if not exists precheck_status text,
  add column if not exists precheck_detail jsonb,
  add column if not exists precheck_at timestamptz,
  add column if not exists precheck_claimed_at timestamptz,
  add column if not exists precheck_acknowledged_by uuid references public.users(id);

alter table public.pharmacist_applications drop constraint if exists pharmacist_applications_precheck_status_check;
alter table public.pharmacist_applications add constraint pharmacist_applications_precheck_status_check
  check (precheck_status is null or precheck_status in ('RUNNING', 'PASSED', 'NEEDS_REVIEW', 'FAILED'));

-- Trigger 1 (tên sắp trước trigger 2): client không chấm điểm hồ sơ của mình; nộp / nộp lại thì kiểm lại.
create or replace function public.application_precheck_guard()
returns trigger language plpgsql set search_path = '' as $$
begin
  -- current_user: role của request PostgREST. Trong hàm security definer (resubmit_...) là chủ hàm,
  -- nên chỉ phần "→ PENDING" bên dưới áp dụng — đúng ý.
  if current_user in ('anon', 'authenticated') then
    if tg_op = 'INSERT' then
      new.precheck_status := null; new.precheck_detail := null; new.precheck_at := null;
      new.precheck_claimed_at := null; new.precheck_acknowledged_by := null;
    else
      new.precheck_status := old.precheck_status; new.precheck_detail := old.precheck_detail;
      new.precheck_at := old.precheck_at; new.precheck_claimed_at := old.precheck_claimed_at;
      new.precheck_acknowledged_by := old.precheck_acknowledged_by;
    end if;
  end if;
  -- Kết quả mới (chạy lại, hoặc job ghi kết quả) thì xác nhận cũ hết hiệu lực.
  if tg_op = 'UPDATE' and new.precheck_status is distinct from old.precheck_status then
    new.precheck_acknowledged_by := null;
  end if;
  if tg_op = 'UPDATE' and new.status = 'PENDING' and old.status is distinct from 'PENDING' then
    new.precheck_status := null; new.precheck_detail := null; new.precheck_at := null;
    new.precheck_claimed_at := null; new.precheck_acknowledged_by := null;
  end if;
  return new;
end $$;
revoke all on function public.application_precheck_guard() from public, anon, authenticated;

drop trigger if exists application_precheck_1_guard on public.pharmacist_applications;
create trigger application_precheck_1_guard
  before insert or update on public.pharmacist_applications
  for each row execute function public.application_precheck_guard();

-- Trigger 2: cổng duyệt.
create or replace function public.application_approval_gate()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.status = 'APPROVED' and old.status is distinct from 'APPROVED'
     and not (new.precheck_status = 'PASSED'
              or (new.precheck_status = 'NEEDS_REVIEW' and new.precheck_acknowledged_by is not null)) then
    raise exception 'conflict: precheck not passed (%)', coalesce(new.precheck_status, 'NOT_RUN');
  end if;
  return new;
end $$;
revoke all on function public.application_approval_gate() from public, anon, authenticated;

drop trigger if exists application_precheck_2_gate on public.pharmacist_applications;
create trigger application_precheck_2_gate
  before update on public.pharmacist_applications
  for each row execute function public.application_approval_gate();

-- Job: nhận tối đa p_limit hồ sơ PENDING chưa kiểm (hoặc RUNNING kẹt > 10 phút), cũ nhất trước.
create or replace function public.claim_application_prechecks(p_limit integer default 5)
returns setof public.pharmacist_applications
language sql security definer set search_path = '' as $$
  update public.pharmacist_applications a
     set precheck_status = 'RUNNING', precheck_claimed_at = now()
   where a.id in (
     select b.id from public.pharmacist_applications b
      where b.status = 'PENDING'
        and (b.precheck_status is null
             or (b.precheck_status = 'RUNNING' and b.precheck_claimed_at < now() - interval '10 minutes'))
      order by b.created_at
      limit p_limit
      for update skip locked)
  returning a.*;
$$;
revoke all on function public.claim_application_prechecks(integer) from public, anon, authenticated;
grant execute on function public.claim_application_prechecks(integer) to service_role;

-- Cron mỗi phút, chép lệnh của bookings-due (cùng BE, cùng X-Cron-Secret) như 109/117.
do $$
declare
  v_cmd text;
begin
  if not exists (select 1 from pg_namespace where nspname = 'cron') then
    raise notice 'không có pg_cron (môi trường test) — bỏ qua cron application-prechecks';
    return;
  end if;
  execute $q$select replace(command, '/jobs/bookings/due', '/jobs/application-prechecks') from cron.job where jobname = 'bookings-due'$q$
    into v_cmd;
  if v_cmd is null or v_cmd not like '%/jobs/application-prechecks%' then
    raise exception 'không tìm thấy job bookings-due để chép lệnh — đặt cron application-prechecks bằng tay';
  end if;
  perform cron.schedule('application-prechecks', '* * * * *', v_cmd);
end $$;

-- Kiểm (SQL editor, sau khi chạy):
--   select tgname from pg_trigger where tgrelid = 'public.pharmacist_applications'::regclass
--      and tgname like 'application_precheck_%' order by 1;                           → 2 dòng (_1_guard, _2_gate)
--   select count(*) from pharmacist_applications where status = 'PENDING' and precheck_status is null;
--                                                                                        → số hồ sơ chờ; về 0 sau 1–2 phút khi BE đã lên
--   select jobname, schedule from cron.job where jobname = 'application-prechecks';      → '* * * * *'
--   select has_function_privilege('authenticated', 'public.claim_application_prechecks(integer)', 'EXECUTE'); → false
-- Gỡ: select cron.unschedule('application-prechecks');
--     drop trigger application_precheck_2_gate on public.pharmacist_applications;   (mở lại duyệt không cần kiểm)
