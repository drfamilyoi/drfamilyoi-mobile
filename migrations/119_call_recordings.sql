-- 119_call_recordings.sql — fix #3 (Huy 13/11/2026). CHƯA CHẠY.
--
-- Ghi âm cuộc gọi tư vấn để Admin nghe lại khi xử lý khiếu nại. Chỉ âm thanh, trộn hai bên thành một tệp mp3 mono
-- 32 kbps (~240 KB/phút) — ZegoCloud Cloud Recording ghi rồi tải thẳng lên bucket riêng tư `call-recordings` qua cổng
-- S3 của Supabase Storage. Không client nào đọc/ghi được: bảng RLS bật 0 policy, bucket private, BE dùng service_role.
--
-- Vòng đời một bản ghi:
--   1. BE `join` (bên được gọi nghe máy) → `call_recording_start(call, actor)` chiếm một dòng STARTING cho cuộc gọi (gọi lại
--      khi xin lại token không tạo dòng thứ hai) → gọi ZegoCloud StartRecord → `call_recording_started(call, task)`;
--      Zego lỗi → `call_recording_failed(call, lỗi)`.
--   2. ZegoCloud tải tệp xong (callback event_type 1) → `call_recording_uploaded(task, path, bytes, ms)` → READY.
--   3. Cron BE `POST /jobs/recordings/purge` (mỗi ngày) → `claim_expired_call_recordings()` trả các tệp quá 30 ngày mà
--      phiên KHÔNG gắn với khiếu nại đang mở (OPEN / IN_PROGRESS), đánh dấu DELETED; BE xoá tệp trong Storage.
--      Khiếu nại đóng xong thì lần chạy sau xoá.
--   4. Admin mở khiếu nại → BE `GET /admin/reports/{id}/recordings` → `report_call_recordings(report)` → URL ký 1 giờ.
--
-- Chạy sau 061/072 (call_records) và 065 (reports). Chạy trước khi deploy BE có ghi âm (BE thiếu bảng thì bỏ qua ghi
-- âm, cuộc gọi vẫn chạy).

begin;

create table if not exists public.call_recordings (
  id            uuid primary key default gen_random_uuid(),
  call_id       uuid not null unique references public.call_records(id) on delete cascade,
  session_id    uuid not null references public.consultation_sessions(id) on delete cascade,
  status        text not null default 'STARTING'
                check (status in ('STARTING', 'RECORDING', 'READY', 'FAILED', 'DELETED')),
  task_id       text unique,
  storage_path  text,
  size_bytes    bigint,
  duration_ms   bigint,
  error         text,
  created_at    timestamptz not null default now(),
  uploaded_at   timestamptz,
  deleted_at    timestamptz
);
create index if not exists call_recordings_session_idx on public.call_recordings(session_id);
create index if not exists call_recordings_expiry_idx on public.call_recordings(created_at) where status <> 'DELETED';

alter table public.call_recordings enable row level security;
-- Cố ý 0 policy: chỉ service_role (BE).
revoke all on public.call_recordings from anon, authenticated;

-- Bucket riêng tư; chỉ âm thanh, ≤ 50 MB (1 giờ mp3 32 kbps ≈ 14 MB).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('call-recordings', 'call-recordings', false, 52428800,
        array['audio/mpeg', 'audio/mp3', 'audio/aac', 'audio/ogg', 'application/octet-stream'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
                               allowed_mime_types = excluded.allowed_mime_types;

-- 1. Chiếm dòng cho cuộc gọi khi BÊN ĐƯỢC GỌI vào (người gọi xin lại token thì null — phòng còn trống, Zego sẽ tự dừng
--    sau 15 giây và không ghi lại được nữa). Trả null khi cuộc gọi đã có dòng — BE không gọi Zego lần hai.
create or replace function public.call_recording_start(p_call uuid, p_actor uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_session uuid; v_caller uuid;
begin
  select c.session_id, c.caller_id into v_session, v_caller from public.call_records c where c.id = p_call;
  if v_session is null then raise exception 'not found: call'; end if;
  if v_caller is not null and p_actor = v_caller then return null; end if;
  insert into public.call_recordings (call_id, session_id) values (p_call, v_session)
  on conflict (call_id) do nothing
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.call_recording_started(p_call uuid, p_task text)
returns void language sql security definer set search_path = '' as $$
  update public.call_recordings set status = 'RECORDING', task_id = p_task
   where call_id = p_call and status = 'STARTING';
$$;

create or replace function public.call_recording_failed(p_call uuid, p_error text)
returns void language sql security definer set search_path = '' as $$
  update public.call_recordings set status = 'FAILED', error = left(p_error, 500)
   where call_id = p_call and status in ('STARTING', 'RECORDING');
$$;

-- 2. Tệp đã lên Storage. Nhiều tệp cho một task (hiếm — Zego cắt tệp) thì giữ tệp đầu, cộng dồn dung lượng/thời lượng.
create or replace function public.call_recording_uploaded(p_task text, p_path text, p_bytes bigint, p_duration_ms bigint)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  update public.call_recordings
     set status = 'READY',
         storage_path = coalesce(storage_path, p_path),
         size_bytes = coalesce(size_bytes, 0) + coalesce(p_bytes, 0),
         duration_ms = coalesce(duration_ms, 0) + coalesce(p_duration_ms, 0),
         uploaded_at = now()
   where task_id = p_task and status in ('STARTING', 'RECORDING', 'READY');
  return found;
end;
$$;

-- 3. Hết hạn lưu: quá 30 ngày và phiên không có khiếu nại đang mở. Đánh dấu DELETED và trả đường dẫn để BE xoá tệp.
create or replace function public.claim_expired_call_recordings(p_now timestamptz default now())
returns table (id uuid, storage_path text)
language sql security definer set search_path = '' as $$
  update public.call_recordings r
     set status = 'DELETED', deleted_at = p_now
   where r.status <> 'DELETED'
     and r.created_at < p_now - interval '30 days'
     and not exists (select 1 from public.reports k
                      where k.session_id = r.session_id and k.status in ('OPEN', 'IN_PROGRESS'))
  returning r.id, r.storage_path;
$$;

-- 4. Bản ghi của phiên gắn với một khiếu nại (Admin xem — BE kiểm vai ADMIN trước khi gọi).
create or replace function public.report_call_recordings(p_report uuid)
returns table (id uuid, call_id uuid, call_type text, started_at timestamptz, connected_at timestamptz,
               ended_at timestamptz, status text, storage_path text, size_bytes bigint, duration_ms bigint,
               expires_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select r.id, r.call_id, c.type::text, c.started_at, c.connected_at, c.ended_at, r.status, r.storage_path,
         r.size_bytes, r.duration_ms, r.created_at + interval '30 days'
    from public.reports k
    join public.call_recordings r on r.session_id = k.session_id
    join public.call_records c on c.id = r.call_id
   where k.id = p_report and r.status <> 'DELETED'
   order by c.started_at;
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'call_recording_start(uuid, uuid)', 'call_recording_started(uuid, text)', 'call_recording_failed(uuid, text)',
    'call_recording_uploaded(text, text, bigint, bigint)', 'claim_expired_call_recordings(timestamptz)',
    'report_call_recordings(uuid)']
  loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

commit;

-- Sau khi chạy (Huy làm tay trên dashboard, không SQL được):
--   1. Storage → S3 Connection: bật "Enable connection via S3 protocol", tạo một Access key. Lấy Endpoint
--      (https://<ref>.storage.supabase.co/storage/v1/s3) và Region. Đặt vào Render: ZEGO_RECORDING_S3_ENDPOINT,
--      ZEGO_RECORDING_S3_REGION, ZEGO_RECORDING_S3_ACCESS_KEY_ID, ZEGO_RECORDING_S3_SECRET_ACCESS_KEY.
--      Thiếu bốn biến này thì BE không ghi âm (cuộc gọi vẫn chạy).
--   2. Đặt cron purge mỗi ngày (chép lệnh của job `bookings-due`, đổi đường dẫn thành /jobs/recordings/purge, lịch
--      '17 3 * * *').
--
-- Kiểm (SQL editor):
--   select count(*) from pg_policies where tablename = 'call_recordings';                 → 0
--   select public from storage.buckets where id = 'call-recordings';                       → false
--   select * from public.claim_expired_call_recordings(now() - interval '1000 days');      → 0 dòng
-- Gỡ: drop function các hàm trên; drop table public.call_recordings; xoá bucket trong dashboard.
