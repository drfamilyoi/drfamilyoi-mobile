-- 097_call_log.sql — DFOI-367: nhật ký từng cuộc gọi trong phiên tư vấn.
-- call_records đã có một dòng mỗi lần gọi (061/072/091). Thêm ended_by để phân biệt người gọi tự huỷ
-- (CANCELLED) với cuộc nhỡ (MISSED), và consultation_calls() cho BE (GET /api/v1/consultations/{id}/calls).
-- outcome suy ở máy chủ: COMPLETED đã kết nối; ONGOING còn mở (chưa kết nối thì chỉ trong 90 s đầu);
-- CANCELLED người gọi gác trước khi kết nối; MISSED còn lại (bên kia từ chối, hết 90 s, phiên kết thúc).
-- Chỉ đọc; không đổi cách tính tiền (payable_calls) hay bằng chứng hoàn tiền.
-- Chạy lại được; chạy sau 091. Deploy BE có GET /calls sau khi chạy.

alter table public.call_records add column if not exists ended_by uuid references public.users(id);

-- Như bản 091 trên live, chỉ thêm ended_by = p_actor khi chính lời gọi này đóng hàng.
create or replace function public.call_end(p_actor uuid, p_call uuid, p_device text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.call_records;
  v_changed boolean := false;
begin
  select * into c from public.call_records where id = p_call;
  if not found then
    raise exception 'not found: call';
  end if;
  if p_actor is null or p_actor not in (c.patient_id, c.pharmacist_id) then
    raise exception 'forbidden: not a participant';
  end if;
  if c.caller_id is not null and p_actor <> c.caller_id
     and c.callee_device is not null and c.callee_device <> coalesce(p_device, '') then
    return jsonb_build_object('call_id', c.id, 'ended_at', c.ended_at, 'ended', false);
  end if;
  update public.call_records set ended_at = case when connected_at is null
    then least(now(), started_at + interval '90 seconds') else greatest(now(), connected_at) end,
    ended_by = p_actor
   where id = p_call and ended_at is null
   returning * into c;
  if found then
    v_changed := true;
  else
    select * into c from public.call_records where id = p_call;
  end if;
  return jsonb_build_object('call_id', c.id, 'ended_at', c.ended_at, 'ended', v_changed)
    || private.call_claim_end_notice(p_call, p_actor);
end $$;
revoke execute on function public.call_end(uuid, uuid, text) from public, anon, authenticated;
grant  execute on function public.call_end(uuid, uuid, text) to service_role;

create or replace function private.call_outcome(c public.call_records)
returns text
language sql
stable
set search_path = ''
as $$
  select case
    when c.connected_at is not null and c.ended_at is null then 'ONGOING'
    when c.connected_at is not null then 'COMPLETED'
    when c.ended_at is null and c.started_at > now() - interval '90 seconds' then 'ONGOING'
    -- App người gọi tự gác sau 45 s đổ chuông (ringTimeout): đó là nhỡ, không phải huỷ. Huỷ = gác trước 40 s.
    when c.ended_by is not null and c.ended_by = c.caller_id
         and c.ended_at < c.started_at + interval '40 seconds' then 'CANCELLED'
    else 'MISSED'
  end;
$$;

create or replace function public.consultation_calls(p_actor uuid, p_session uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  s public.consultation_sessions;
begin
  select * into s from public.consultation_sessions where id = p_session;
  if not found then
    raise exception 'not found: consultation';
  end if;
  if p_actor is null or p_actor not in (s.patient_id, s.pharmacist_id) then
    raise exception 'forbidden: not a participant';
  end if;
  return (
    select jsonb_build_object(
      'calls', coalesce(jsonb_agg(jsonb_build_object(
          'callId', c.id, 'type', c.type, 'startedAt', c.started_at, 'connectedAt', c.connected_at,
          'endedAt', c.ended_at, 'connectedSeconds', c.connected_seconds,
          'initiatedBy', case c.caller_id when s.patient_id then 'PATIENT' when s.pharmacist_id then 'PHARMACIST' end,
          'outcome', private.call_outcome(c))
        order by c.started_at, c.id), '[]'::jsonb),
      'totalConnectedSeconds', coalesce(sum(c.connected_seconds), 0),
      'count', count(c.id))
    from public.call_records c
    where c.session_id = p_session);
end $$;
revoke execute on function public.consultation_calls(uuid, uuid) from public, anon, authenticated;
grant  execute on function public.consultation_calls(uuid, uuid) to service_role;
revoke execute on function private.call_outcome(public.call_records) from public, anon, authenticated;

-- Kiểm (SQL editor): select public.consultation_calls(<patient_id>, <session_id>);  → {calls:[...], count, totalConnectedSeconds}
--   select count(*) from call_records where ended_by is not null;  → tăng dần sau khi deploy
