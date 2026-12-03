-- 175 · Paid consultations end after 5 idle minutes, like plan (lượt) and free ones.
--
-- Before: claim_plan_call_timeouts (cron `plan-calls`, every minute) closed only plan sessions
-- (call_source set) and FREE sessions after 5 minutes with no open call. A PAID session stayed ACTIVE
-- until someone pressed "Kết thúc", so a forgotten paid session never ended.
--
-- Now:
--   1. PAID sessions (consultation_mode = 'PAID', not an order / prescription-purchase chat) use the same
--      idle rule: no open call for 5 minutes, counted from the last call's end, or from acceptance
--      (booking sessions: from ends_at - 5 minutes). Text messages do not reset it. No minute limit applies.
--   2. The end reason now says WHY, not WHICH KIND: every idle close returns reason FREE_IDLE_TIMEOUT
--      (BE push: "Phiên tư vấn tự động kết thúc sau 5 phút không có cuộc gọi."). Only a plan session whose
--      minutes ran out gets no reason (BE push: "Đã hết thời gian của lượt gọi."). Before, an idle plan
--      session got the "hết thời gian của lượt" text, which was wrong.
--
-- Body is the live function of 03/12/2026 (173/174) with only the idle loop changed.
-- Run after 173. No BE deploy or app release needed (the BE already maps FREE_IDLE_TIMEOUT).
-- Rollback: re-run migrations/173_free_consultation_idle_timeout.sql.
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

  -- Plan sessions can finish when the call quota runs out. Plan, free and paid sessions share the idle timeout.
  -- Phiên từ lịch hẹn chưa gọi: tính rảnh từ ends_at - 5 phút, nên vẫn đóng đúng lúc lịch hẹn kết thúc.
  for r in
    select q.id, q.patient_id, q.pharmacist_id, not q.quota_spent as free_idle
      from (
        select s.id, s.patient_id, s.pharmacist_id, s.created_at, s.accepted_at,
               coalesce(s.call_source is not null
                        and private.plan_used_seconds(s.id, p_now) >= s.call_minutes * 60 * private.plan_units(s.id),
                        false) as quota_spent
          from public.consultation_sessions s
         where s.status = 'ACTIVE'
           and (s.call_source is not null
                or (s.consultation_mode in ('FREE', 'PAID') and s.order_id is null and s.prescription_purchase_id is null))
           and not exists (select 1 from public.call_records c where c.session_id = s.id and c.ended_at is null
                             and (c.connected_at is not null or c.started_at > p_now - interval '90 seconds'))
      ) q
     where q.quota_spent
        or coalesce((select max(coalesce(c.ended_at, c.started_at + interval '90 seconds'))
                       from public.call_records c where c.session_id = q.id),
                    greatest(q.accepted_at,
                             (select b.ends_at - interval '5 minutes' from public.consultation_bookings b where b.session_id = q.id)),
                    q.created_at) < p_now - interval '5 minutes'
  loop
    -- Lock and re-check each row; the cron runs every minute, and the BE end button may race it.
    perform 1 from public.consultation_sessions where id = r.id and status = 'ACTIVE' for update skip locked;
    continue when not found;
    update public.consultation_sessions set status = 'COMPLETED', ended_at = p_now where id = r.id and status = 'ACTIVE';
    v_sessions := v_sessions || (jsonb_build_object('sessionId', r.id,
      'patientTokens', private.user_push_tokens(r.patient_id),
      'pharmacistTokens', private.user_push_tokens(r.pharmacist_id))
      || case when r.free_idle then jsonb_build_object('reason', 'FREE_IDLE_TIMEOUT') else '{}'::jsonb end);
  end loop;
  return jsonb_build_object('endedCalls', v_calls, 'endedSessions', v_sessions, 'expiredRequests', v_expired, 'noShowReturns', v_noshow);
end;
$$;

revoke execute on function public.claim_plan_call_timeouts(timestamptz) from public, anon, authenticated;
grant  execute on function public.claim_plan_call_timeouts(timestamptz) to service_role;

commit;

-- Kiểm (rolls back, keeps nothing). Expect idle=COMPLETED busy=ACTIVE, one ended session with
-- reason FREE_IDLE_TIMEOUT. Ran on live 03/12/2026 before the migration (function swapped inside the test).
--   do $$ declare p1 uuid; p2 uuid; ph uuid; s_idle uuid := gen_random_uuid(); s_busy uuid := gen_random_uuid(); r jsonb;
--   begin
--     select id into p1 from public.users where role = 'PATIENT'
--        and id not in (select patient_id from public.consultation_sessions where status = 'ACTIVE') limit 1;
--     select id into p2 from public.users where role = 'PATIENT' and id <> p1
--        and id not in (select patient_id from public.consultation_sessions where status = 'ACTIVE') limit 1;
--     select user_id into ph from public.pharmacist_profiles limit 1;
--     insert into public.consultation_sessions (id, patient_id, pharmacist_id, status, consultation_mode, accepted_at)
--     values (s_idle, p1, ph, 'ACTIVE', 'PAID', now()), (s_busy, p2, ph, 'ACTIVE', 'PAID', now() + interval '3 minutes');
--     r := public.claim_plan_call_timeouts(now() + interval '6 minutes');   -- 6 min idle vs 3 min idle
--     raise exception 'ROLLBACK idle=% busy=% ended=%',
--       (select status from public.consultation_sessions where id = s_idle),
--       (select status from public.consultation_sessions where id = s_busy),
--       (select jsonb_agg(e->>'reason') from jsonb_array_elements(r->'endedSessions') e);
--   end $$;
