-- 115_plan_session_idle_5min.sql — DFOI-402 (Huy, 13/11/2026).
--
-- Phiên tư vấn dùng lượt (ghép nhanh, "Tư vấn miễn phí", lịch hẹn trừ lượt) tự kết thúc sau **5 phút rảnh**, không
-- còn 2 phút. "Rảnh" = không có cuộc gọi nào đang mở: nhận phiên rồi chưa ai gọi (tính từ lúc nhận), hoặc đã gác máy
-- sau cuộc gọi cuối (tính từ lúc cuộc gọi đó kết thúc). Cron `plan-calls` (mỗi phút) gọi hàm này qua BE
-- `POST /jobs/plan-calls`, BE push `CONSULT_ENDED`.
--
-- Chỉ đổi `claim_plan_call_timeouts` (thân hàm lấy nguyên từ live ngày 13/11 = bản của 106), hai chỗ:
--   1. Mốc rảnh: `p_now - interval '2 minutes'` → `'5 minutes'`.
--   2. Phiên từ lịch hẹn chưa gọi: mốc bắt đầu tính rảnh `ends_at - 2 phút` → `ends_at - 5 phút`, để phiên vẫn đóng
--      đúng lúc lịch hẹn kết thúc như trước (ends_at - 5 + 5 = ends_at). Lịch hẹn không bị ảnh hưởng.
-- Không đổi luật đếm tiền / trừ lượt, hết giờ gọi, lịch không ai vào (BOOKING_NO_SHOW) hay yêu cầu hết hạn.
--
-- Chạy sau 106 (và 110/112/113 nếu đã có — chúng không đụng hàm này). Không cần deploy BE, không cần bản app mới.

begin;

create or replace function public.claim_plan_call_timeouts(p_now timestamptz default now())
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  r          record;
  v_limit    integer;
  v_used     integer;
  v_calls    jsonb := '[]'::jsonb;
  v_sessions jsonb := '[]'::jsonb;
  v_expired  integer;
  v_noshow   integer;
begin
  update public.plan_call_requests set status = 'EXPIRED', closed_at = expires_at, close_reason = 'TIMEOUT'
   where status = 'OPEN' and expires_at <= p_now;
  get diagnostics v_expired = row_count;

  insert into public.call_quota_ledger (owner_id, source, entry_type, amount, grant_id, booking_id, member_id, unit, reason)
  select d.owner_id, d.source, 'RETURN', 1, d.grant_id, d.booking_id, d.member_id, d.unit, 'BOOKING_NO_SHOW'
    from public.call_quota_ledger d
    join public.consultation_bookings b on b.id = d.booking_id
   where d.entry_type = 'DEDUCT' and d.session_id is null
     and b.status = 'CONFIRMED' and b.session_id is null and b.ends_at <= p_now
  on conflict do nothing;
  get diagnostics v_noshow = row_count;

  -- Cuộc gọi đang nói đã dùng hết số phút của phiên: cắt ở đúng mốc hết giờ.
  for r in
    select s.id as session_id, s.call_minutes, s.patient_id, s.pharmacist_id, c.id as call_id, c.connected_at
      from public.consultation_sessions s
      join public.call_records c on c.session_id = s.id
     where s.status = 'ACTIVE' and s.call_source is not null and c.connected_at is not null and c.ended_at is null
       for update of s, c skip locked
  loop
    v_limit := r.call_minutes * 60 * private.plan_units(r.session_id);
    v_used := private.plan_used_seconds(r.session_id, p_now);
    continue when v_used < v_limit;
    update public.call_records
       set ended_at = greatest(r.connected_at, p_now - make_interval(secs => v_used - v_limit))
     where id = r.call_id and ended_at is null;
    v_calls := v_calls || jsonb_build_object('callId', r.call_id, 'sessionId', r.session_id,
      'tokens', private.user_push_tokens(r.patient_id) || private.user_push_tokens(r.pharmacist_id));
  end loop;

  -- Phiên không còn cuộc nào đang mở, và đã hết giờ hoặc rảnh quá 5 phút (DFOI-402; trước đây 2 phút).
  -- Phiên từ lịch hẹn chưa gọi: tính rảnh từ ends_at - 5 phút, nên vẫn đóng đúng lúc lịch hẹn kết thúc.
  for r in
    select s.id, s.patient_id, s.pharmacist_id
      from public.consultation_sessions s
     where s.status = 'ACTIVE' and s.call_source is not null
       and not exists (select 1 from public.call_records c where c.session_id = s.id and c.ended_at is null
                         and (c.connected_at is not null or c.started_at > p_now - interval '90 seconds'))
       and (private.plan_used_seconds(s.id, p_now) >= s.call_minutes * 60 * private.plan_units(s.id)
            or coalesce((select max(coalesce(c.ended_at, c.started_at + interval '90 seconds'))
                           from public.call_records c where c.session_id = s.id),
                        greatest(s.accepted_at,
                                 (select b.ends_at - interval '5 minutes' from public.consultation_bookings b where b.session_id = s.id)),
                        s.created_at) < p_now - interval '5 minutes')
       for update skip locked
  loop
    update public.consultation_sessions set status = 'COMPLETED', ended_at = p_now where id = r.id and status = 'ACTIVE';
    v_sessions := v_sessions || jsonb_build_object('sessionId', r.id,
      'patientTokens', private.user_push_tokens(r.patient_id),
      'pharmacistTokens', private.user_push_tokens(r.pharmacist_id));
  end loop;
  return jsonb_build_object('endedCalls', v_calls, 'endedSessions', v_sessions, 'expiredRequests', v_expired, 'noShowReturns', v_noshow);
end;
$$;

revoke execute on function public.claim_plan_call_timeouts(timestamptz) from public, anon, authenticated;
grant  execute on function public.claim_plan_call_timeouts(timestamptz) to service_role;

commit;

-- Kiểm (SQL editor), sau khi chạy:
--   select pg_get_functiondef('public.claim_plan_call_timeouts(timestamptz)'::regprocedure) ~ '2 minutes';  → false
--   select pg_get_functiondef('public.claim_plan_call_timeouts(timestamptz)'::regprocedure) ~ '5 minutes';  → true
--
-- Mô phỏng (tự hoàn tác — khối báo lỗi ở cuối nên không gì được ghi lại): một phiên dùng lượt nhận lúc T, chưa ai gọi.
-- Thay <patient> / <pharmacist> bằng id tài khoản test (vd. test.free / test.pharmacist).
--   do $$
--   declare s uuid; t timestamptz := now(); a boolean; b boolean;
--   begin
--     insert into public.consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at, call_source, call_minutes)
--     values ('<patient>', '<pharmacist>', 'ACTIVE', t, t, 'GROUP_QUOTA', 5) returning id into s;
--     a := exists (select 1 from jsonb_array_elements(public.claim_plan_call_timeouts(t + interval '4 minutes') -> 'endedSessions') x
--                   where x ->> 'sessionId' = s::text);
--     b := exists (select 1 from jsonb_array_elements(public.claim_plan_call_timeouts(t + interval '5 minutes 1 second') -> 'endedSessions') x
--                   where x ->> 'sessionId' = s::text);
--     raise exception 'T+4m kết thúc: % (phải false) · T+5m1s kết thúc: % (phải true) — đã hoàn tác', a, b;
--   end $$;
--
-- Gỡ (trả về 2 phút): đổi hai chỗ '5 minutes' trong thân hàm về '2 minutes' rồi chạy lại file này.
-- **Đừng chạy lại 106 để gỡ**: 106 ghi đè cả các hàm mà 110/112 đã thay.
