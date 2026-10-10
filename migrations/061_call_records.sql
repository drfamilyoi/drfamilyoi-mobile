-- 061 · Cuộc gọi thoại/video trong phiên tư vấn — bản hợp đồng giữa DFOI-56
-- (Thịnh, ghi cuộc gọi) và DFOI-32/17/33 (Khoa, tính tiền dược sĩ).
--
-- Tiền dược sĩ (quyết định 09/10/2026): 30.000₫ cho mỗi PHIÊN tư vấn có một cuộc
-- gọi đã kết nối ít nhất 60 giây. Một phiên gọi lại nhiều lần vẫn chỉ tính một —
-- hai bên đều bấm gọi được, tính theo cuộc thì gác máy rồi gọi lại là ra tiền.
-- Phiên chỉ nhắn tin: 0₫. Đơn giá nằm ở 062 (payout_rate_per_call()).
--
-- Chỉ BE (service_role) ghi bảng này, và chỉ từ sự kiện phía máy chủ (SDK gọi
-- về / BE xác nhận hai bên đã vào): insert khi bắt đầu gọi, đặt connected_at khi
-- cả hai đã vào, ended_at khi gác máy hoặc kết thúc phiên. App không bao giờ
-- báo thời lượng.
--
--   * pharmacist_id / patient_id lấy từ consultation_sessions bằng trigger —
--     không ghi tay được, nên không thể gán cuộc gọi cho dược sĩ khác.
--   * connected_seconds là cột sinh: không ai ghi sai được.
--   * View payable_calls là nơi duy nhất định nghĩa "cuộc được trả tiền".
--
-- Chạy lại được.

begin;

create table if not exists public.call_records (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.consultation_sessions (id),
  pharmacist_id uuid not null references public.users (id),
  patient_id uuid not null references public.users (id),
  type text not null check (type in ('VOICE', 'VIDEO')),
  started_at timestamptz not null default now(),
  connected_at timestamptz,
  ended_at timestamptz,
  connected_seconds integer generated always as (
    case when connected_at is null or ended_at is null then 0
         else floor(extract(epoch from (ended_at - connected_at)))::integer end
  ) stored,
  created_at timestamptz not null default now(),
  constraint call_connected_after_start check (connected_at is null or connected_at >= started_at),
  constraint call_ended_after_connect check (ended_at is null or ended_at >= coalesce(connected_at, started_at))
);

create index if not exists call_records_by_session on public.call_records (session_id);
create index if not exists call_records_by_pharmacist on public.call_records (pharmacist_id, ended_at);
create index if not exists call_records_by_patient on public.call_records (patient_id);

-- Người tham gia luôn là người của phiên.
create or replace function public.call_records_participants()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  select s.pharmacist_id, s.patient_id
    into new.pharmacist_id, new.patient_id
    from public.consultation_sessions s
   where s.id = new.session_id;
  if new.pharmacist_id is null or new.patient_id is null then
    raise exception 'session % has no pharmacist or patient', new.session_id;
  end if;
  return new;
end;
$fn$;

drop trigger if exists call_records_participants on public.call_records;
create trigger call_records_participants
  before insert or update of session_id, pharmacist_id, patient_id on public.call_records
  for each row execute function public.call_records_participants();

alter table public.call_records enable row level security;
drop policy if exists "calls read participant" on public.call_records;
create policy "calls read participant" on public.call_records
  for select to authenticated using (auth.uid() in (pharmacist_id, patient_id));

-- Một dòng cho mỗi phiên có cuộc gọi kết nối từ 60 giây: cuộc sớm nhất đạt ngưỡng.
-- Tháng của nó là tháng của ended_at (giờ VN) — 062 chốt kỳ theo cột này.
create or replace view public.payable_calls
with (security_invoker = true) as
select distinct on (c.session_id)
       c.session_id, c.pharmacist_id, c.patient_id, c.id as call_id, c.type,
       c.connected_seconds, c.connected_at, c.ended_at
  from public.call_records c
 where c.connected_seconds >= 60
 order by c.session_id, c.ended_at, c.id;

commit;

-- ---------------------------------------------------------------------------
-- Kiểm tra.
--
--   select policyname, cmd from pg_policies where tablename = 'call_records';
--   -- 1 dòng, SELECT
--
-- Cột sinh hoạt động (31 phút 25 giây → 1885):
--   select floor(extract(epoch from (interval '31 minutes 25 seconds')))::int;
--
-- Mỗi phiên tối đa một dòng:
--   select session_id, count(*) from public.payable_calls group by 1 having count(*) > 1;
--   -- 0 dòng
