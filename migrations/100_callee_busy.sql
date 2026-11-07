-- 100_callee_busy.sql — DFOI-370: người được gọi đang bận (đang nói hoặc đang đổ chuông ở phiên khác) thì
-- từ chối ngay: 'conflict: callee busy <PHARMACIST|PATIENT>', không tạo dòng, không push. Trả thêm callee_role
-- để BE ghi vai vào 422 'callee unreachable'. Cuộc chưa kết nối quá 90 s không tính là bận (luật 072).
-- Chạy lại được; chạy sau 091. Deploy BE và app sau (app cũ chỉ thấy câu chung cho 409).
-- Thân hàm là call_start của 091 (bản mới nhất trong migrations/), chỉ thêm hai chỗ đánh dấu '-- 100:'.

create or replace function public.call_start(p_actor uuid, p_session uuid, p_type text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.consultation_sessions;
  c public.call_records;
  v_callee uuid;
  v_role text;
begin
  if p_type is null or p_type not in ('VOICE', 'VIDEO') then
    raise exception 'invalid: type must be VOICE or VIDEO';
  end if;
  select * into s from public.consultation_sessions where id = p_session for update;
  if not found then
    raise exception 'not found: consultation';
  end if;
  if p_actor is null or p_actor not in (s.patient_id, s.pharmacist_id) then
    raise exception 'forbidden: not a participant';
  end if;
  if s.status <> 'ACTIVE' then
    raise exception 'forbidden: session is not active';
  end if;
  update public.call_records set ended_at = least(now(), started_at + interval '90 seconds')
   where session_id = p_session and ended_at is null and connected_at is null
     and started_at < now() - interval '90 seconds';
  if exists (select 1 from public.call_records where session_id = p_session and ended_at is null) then
    raise exception 'conflict: a call is already in progress';
  end if;
  v_callee := case when p_actor = s.patient_id then s.pharmacist_id else s.patient_id end;
  v_role := case when v_callee = s.pharmacist_id then 'PHARMACIST' else 'PATIENT' end;
  -- 100: người được gọi đang có cuộc khác (đang nói, hoặc đổ chuông chưa quá 90 s).
  if exists (select 1 from public.call_records r
              where r.session_id <> p_session and r.ended_at is null
                and v_callee in (r.patient_id, r.pharmacist_id)
                and (r.connected_at is not null or r.started_at > now() - interval '90 seconds')) then
    raise exception 'conflict: callee busy %', v_role;
  end if;
  insert into public.call_records (session_id, pharmacist_id, patient_id, type, caller_id)
    values (p_session, s.pharmacist_id, s.patient_id, p_type, p_actor)
    returning * into c;
  return jsonb_build_object('call_id', c.id, 'session_id', c.session_id, 'type', c.type,
    'caller_name', (select u.full_name from public.users u where u.id = p_actor),
    'callee_id', v_callee,
    'callee_role', v_role, -- 100
    'callee_token', (select u.fcm_token from public.users u where u.id = v_callee and u.deleted_at is null),
    -- Chỉ máy đã đăng ký (app có 091): BE gửi chỉ-data, app tự dựng thông báo reo. callee_token (app cũ,
    -- không có trong danh sách này) vẫn nhận thông báo do Android hiện như trước.
    'callee_tokens', (select coalesce(jsonb_agg(d.fcm_token), '[]'::jsonb) from public.user_devices d
                       join public.users u on u.id = d.user_id
                      where d.user_id = v_callee and u.deleted_at is null));
end $$;
revoke all on function public.call_start(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.call_start(uuid, uuid, text) to service_role;

create index if not exists call_records_open_by_patient on public.call_records (patient_id) where ended_at is null;
create index if not exists call_records_open_by_pharmacist on public.call_records (pharmacist_id) where ended_at is null;

-- Kiểm (SQL editor): select pg_get_functiondef('public.call_start'::regproc) ~ 'callee busy';  → true
