-- 113_pharmacist_multiple_sessions.sql — Huy, 12/11/2026 (fix #2).
--
-- Đổi luật của 112: một BỆNH NHÂN chỉ tư vấn với một dược sĩ một lúc (giữ nguyên), nhưng một DƯỢC SĨ được tư vấn
-- nhiều bệnh nhân cùng lúc (bỏ chặn của 112).
--   - Bỏ unique index `consultation_sessions_one_active_pharmacist`.
--   - Trigger `consultation_sessions_one_active` chỉ còn kiểm bệnh nhân: khoá cố vấn theo bệnh nhân, báo
--     `conflict: patient already in another session`. `plan_call_create` vẫn báo
--     `conflict: you already have an active session` (112, không đổi).
--
-- Chạy sau 112. Không cần deploy BE, không cần bản app mới (app cũ chỉ không còn gặp lỗi "dược sĩ đang có phiên khác").
-- **Đừng chạy lại 112 sau 113** (112 tạo lại chặn dược sĩ) — lỡ chạy thì chạy lại 113.

begin;

drop index if exists public.consultation_sessions_one_active_pharmacist;

create or replace function private.one_active_session()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status <> 'ACTIVE' or (tg_op = 'UPDATE' and old.status = 'ACTIVE') then
    return new;
  end if;
  -- Khoá theo bệnh nhân tới hết giao dịch: hai lần nhận / vào phiên cùng lúc của cùng một bệnh nhân chạy lần lượt,
  -- lần sau thấy phiên của lần trước. Dược sĩ không bị giới hạn số phiên.
  if new.patient_id is not null then
    perform pg_advisory_xact_lock(hashtextextended('active-session:' || new.patient_id::text, 0));
    if exists (select 1 from public.consultation_sessions s
                where s.patient_id = new.patient_id and s.status = 'ACTIVE' and s.id <> new.id) then
      raise exception 'conflict: patient already in another session';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function private.one_active_session() from public, anon, authenticated;

-- Trigger của 112 giữ nguyên (gọi lại đúng hàm này); tạo lại để chạy được cả khi 112 thiếu trigger.
drop trigger if exists consultation_sessions_one_active on public.consultation_sessions;
create trigger consultation_sessions_one_active
  before insert or update of status on public.consultation_sessions
  for each row execute function private.one_active_session();

create unique index if not exists consultation_sessions_one_active_patient
  on public.consultation_sessions (patient_id) where status = 'ACTIVE';

commit;

-- Kiểm (SQL editor):
--   select indexname from pg_indexes where indexname like 'consultation_sessions_one_active_%';
--     → chỉ còn consultation_sessions_one_active_patient
--   select pg_get_functiondef('private.one_active_session()'::regprocedure) like '%pharmacist already%';  → false
-- Gỡ (trả về luật 112): chạy lại 112.
