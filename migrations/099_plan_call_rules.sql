-- 099_plan_call_rules.sql — DFOI-377: luật của cuộc gọi dùng lượt (gói hoặc gọi thử).
--
-- Một lượt = một phiên tư vấn dùng lượt (consultation_sessions.call_source, 098). Mọi cuộc gọi trong phiên
-- dùng chung quỹ thời gian call_minutes × số lượt đã trừ (1, hoặc 2 khi gia hạn), nên gọi lại / rớt mạng
-- trong phiên không trừ thêm. Phiên còn mở 2 phút sau cuộc cuối để gọi lại (luật "nối lại trong 2 phút").
--
-- Khi phiên rời ACTIVE (trigger): tổng thời gian đã kết nối < 60 s → trả mọi lượt, dược sĩ không được trả;
-- ngược lại giữ ceil(tổng / call_minutes) lượt (tối đa số đã trừ), trả phần dư, và ghi mỗi lượt được tính một
-- dòng PLAN_CALL: 20.000₫, hoặc 40.000₫ khi lượt đó dài hơn 5 phút (chỉ gói Vàng 10 phút mới có).
-- Bệnh nhân vắng sau khi dược sĩ nhận = 0 s = trả lượt (quyết định 10).
-- claim_plan_call_timeouts (BE gọi mỗi phút): đóng cuộc đã hết giờ, kết thúc phiên đã hết giờ hoặc rảnh 2 phút.
-- Thời lượng chỉ từ call_records (sự kiện máy chủ), không bao giờ từ đồng hồ của app.
--
-- Chạy sau 097 và 098. Chạy lại được. Deploy BE có /jobs/plan-calls + /extend rồi đặt cron 'plan-calls'.

alter table public.platform_settings
  add column if not exists plan_call_rate_vnd integer not null default 20000,
  add column if not exists plan_call_long_rate_vnd integer not null default 40000;

-- PLAN_CALL (099) và KPI_BONUS (101) cùng mở ở đây để chỉ đổi ràng buộc một lần.
alter table public.pharmacist_earnings drop constraint if exists pharmacist_earnings_kind_check;
alter table public.pharmacist_earnings add constraint pharmacist_earnings_kind_check
  check (kind in ('CONSULTATION', 'REVERSAL', 'ADJUSTMENT', 'PLAN_CALL', 'KPI_BONUS'));
alter table public.pharmacist_earnings drop constraint if exists pharmacist_earnings_sign;
alter table public.pharmacist_earnings add constraint pharmacist_earnings_sign check (
  (kind in ('CONSULTATION', 'PLAN_CALL', 'KPI_BONUS') and amount_vnd > 0)
  or (kind = 'REVERSAL' and amount_vnd < 0) or (kind = 'ADJUSTMENT' and amount_vnd <> 0));
alter table public.pharmacist_earnings drop constraint if exists pharmacist_earnings_plan_call_refs;
alter table public.pharmacist_earnings add constraint pharmacist_earnings_plan_call_refs
  check (kind <> 'PLAN_CALL' or session_id is not null);
create unique index if not exists pharmacist_earnings_one_plan_unit
  on public.pharmacist_earnings (session_id, reason) where kind = 'PLAN_CALL';

create or replace function private.plan_used_seconds(p_session uuid, p_now timestamptz)
returns integer
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(case
           when c.connected_at is null then 0
           when c.ended_at is null then greatest(0, floor(extract(epoch from (p_now - c.connected_at))))::integer
           else c.connected_seconds end), 0)::integer
    from public.call_records c where c.session_id = p_session;
$$;

create or replace function private.plan_units(p_session uuid)
returns integer
language sql stable security definer set search_path = '' as $$
  select count(*)::integer from public.call_quota_ledger d
   where d.session_id = p_session and d.entry_type = 'DEDUCT'
     and not exists (select 1 from public.call_quota_ledger r
                      where r.session_id = d.session_id and r.unit = d.unit and r.entry_type = 'RETURN');
$$;

create or replace function private.settle_plan_session(p_session uuid)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  s        public.consultation_sessions%rowtype;
  v_total  integer;
  v_period integer;
  v_units  integer;
  v_need   integer;
  v_rate   integer;
  v_long   integer;
  v_secs   integer;
  v_month  date;
begin
  select * into s from public.consultation_sessions where id = p_session;
  if not found or s.call_source is null then
    return;
  end if;
  -- Phiên đã trả phí từng phiên thì không bao giờ tính theo lượt.
  if exists (select 1 from public.payments where session_id = p_session and purpose = 'CONSULTATION') then
    return;
  end if;
  v_units := private.plan_units(p_session);
  if v_units = 0 then
    return;
  end if;
  v_total := private.plan_used_seconds(p_session, coalesce(s.ended_at, now()));
  if v_total < 60 then
    perform public.quota_return(p_session, null, 'UNDER_60S');
    return;
  end if;
  v_period := s.call_minutes * 60;
  v_need := least(v_units, greatest(1, ceil(v_total::numeric / v_period)::integer));
  if v_need < v_units then
    perform public.quota_return(p_session, 2::smallint, 'EXTENSION_UNUSED');
  end if;
  select coalesce(plan_call_rate_vnd, 20000), coalesce(plan_call_long_rate_vnd, 40000) into v_rate, v_long
    from public.platform_settings;
  v_rate := coalesce(v_rate, 20000);
  v_long := coalesce(v_long, 40000);
  v_month := date_trunc('month', coalesce(s.ended_at, now()) at time zone 'Asia/Ho_Chi_Minh')::date;
  for u in 1..v_need loop
    v_secs := least(v_period, v_total - (u - 1) * v_period);
    insert into public.pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, session_id, reason)
    values (s.pharmacist_id, 'PLAN_CALL', case when v_secs > 300 then v_long else v_rate end, v_month, p_session,
            'PLAN_CALL:' || u)
    on conflict do nothing;
  end loop;
end;
$$;

create or replace function private.plan_session_settle()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.settle_plan_session(new.id);
  return null;
end;
$$;
-- Tên bắt đầu bằng zz_: chạy sau call_records_close_on_session_end (đóng cuộc đang mở) và consultation_sessions_money.
drop trigger if exists zz_plan_session_settle on public.consultation_sessions;
create trigger zz_plan_session_settle after update of status on public.consultation_sessions
  for each row when (old.status is distinct from new.status and new.status not in ('PENDING', 'ACTIVE')
                     and new.call_source is not null)
  execute function private.plan_session_settle();

-- 097 + khối plan cho phiên dùng lượt.
create or replace function public.consultation_calls(p_actor uuid, p_session uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  s       public.consultation_sessions;
  v_units integer;
  v_used  integer;
  v_plan  jsonb;
begin
  select * into s from public.consultation_sessions where id = p_session;
  if not found then
    raise exception 'not found: consultation';
  end if;
  if p_actor is null or p_actor not in (s.patient_id, s.pharmacist_id) then
    raise exception 'forbidden: not a participant';
  end if;
  if s.call_source is not null then
    v_units := private.plan_units(p_session);
    v_used := private.plan_used_seconds(p_session, now());
    v_plan := jsonb_build_object('source', s.call_source, 'callMinutes', s.call_minutes, 'units', v_units,
      'limitSeconds', s.call_minutes * 60 * v_units, 'usedSeconds', v_used,
      'canExtend', p_actor = s.patient_id and s.status = 'ACTIVE' and v_units = 1
                   and v_used < s.call_minutes * 60 * v_units);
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
      'count', count(c.id),
      'plan', v_plan)
    from public.call_records c
    where c.session_id = p_session);
end $$;
revoke execute on function public.consultation_calls(uuid, uuid) from public, anon, authenticated;
grant  execute on function public.consultation_calls(uuid, uuid) to service_role;

create or replace function public.plan_call_extend(p_actor uuid, p_session uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s       public.consultation_sessions%rowtype;
  v_units integer;
begin
  select * into s from public.consultation_sessions where id = p_session for update;
  if not found then
    raise exception 'not found: consultation';
  end if;
  if p_actor is distinct from s.patient_id then
    raise exception 'forbidden: only the patient can extend';
  end if;
  if s.status <> 'ACTIVE' then
    raise exception 'forbidden: session is not active';
  end if;
  if s.call_source is null then
    raise exception 'conflict: not a plan call';
  end if;
  v_units := private.plan_units(p_session);
  if v_units >= 2 then
    raise exception 'conflict: already extended';
  end if;
  if private.plan_used_seconds(p_session, now()) >= s.call_minutes * 60 * v_units then
    raise exception 'conflict: call time is over';
  end if;
  perform public.quota_reserve(p_actor, p_session, 2::smallint);
  return public.consultation_calls(p_actor, p_session);
end;
$$;
revoke execute on function public.plan_call_extend(uuid, uuid) from public, anon, authenticated;
grant  execute on function public.plan_call_extend(uuid, uuid) to service_role;

create or replace function public.claim_plan_call_timeouts(p_now timestamptz default now())
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  r          record;
  v_limit    integer;
  v_used     integer;
  v_calls    jsonb := '[]'::jsonb;
  v_sessions jsonb := '[]'::jsonb;
begin
  -- 1. Cuộc đang nói mà quỹ thời gian đã hết: đóng ở đúng mốc giới hạn.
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

  -- 2. Phiên không còn cuộc nào đang mở, và đã hết giờ hoặc rảnh quá 2 phút (kể cả nhận rồi không ai gọi).
  for r in
    select s.id, s.patient_id, s.pharmacist_id
      from public.consultation_sessions s
     where s.status = 'ACTIVE' and s.call_source is not null
       and not exists (select 1 from public.call_records c where c.session_id = s.id and c.ended_at is null
                         and (c.connected_at is not null or c.started_at > p_now - interval '90 seconds'))
       and (private.plan_used_seconds(s.id, p_now) >= s.call_minutes * 60 * private.plan_units(s.id)
            or coalesce((select max(coalesce(c.ended_at, c.started_at + interval '90 seconds'))
                           from public.call_records c where c.session_id = s.id),
                        s.accepted_at, s.created_at) < p_now - interval '2 minutes')
       for update skip locked
  loop
    update public.consultation_sessions set status = 'COMPLETED', ended_at = p_now where id = r.id and status = 'ACTIVE';
    v_sessions := v_sessions || jsonb_build_object('sessionId', r.id,
      'patientTokens', private.user_push_tokens(r.patient_id),
      'pharmacistTokens', private.user_push_tokens(r.pharmacist_id));
  end loop;
  return jsonb_build_object('endedCalls', v_calls, 'endedSessions', v_sessions);
end;
$$;
revoke execute on function public.claim_plan_call_timeouts(timestamptz) from public, anon, authenticated;
grant  execute on function public.claim_plan_call_timeouts(timestamptz) to service_role;

-- 098 + một lượt đã có dòng PLAN_CALL (đã trả tiền dược sĩ) thì không bao giờ trả lại nữa.
create or replace function public.quota_return(p_session uuid, p_unit smallint default null, p_reason text default 'NOT_COUNTED')
returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_n integer;
  v_used boolean;
begin
  -- Quyết định 10: lượt 1 đã dùng (tổng thời gian kết nối các cuộc gọi của phiên >= 60 giây) thì không trả.
  -- Lượt 2 (gia hạn) không bị chặn ở đây: 099 quyết định.
  v_used := coalesce((select sum(connected_seconds) from public.call_records where session_id = p_session), 0) >= 60;
  insert into public.call_quota_ledger (owner_id, source, entry_type, amount, grant_id, session_id, member_id, unit, reason)
  select d.owner_id, d.source, 'RETURN', 1, d.grant_id, d.session_id, d.member_id, d.unit, left(p_reason, 100)
    from public.call_quota_ledger d
   where d.session_id = p_session and d.entry_type = 'DEDUCT' and (p_unit is null or d.unit = p_unit)
     and not (v_used and d.unit = 1)
     and not exists (select 1 from public.pharmacist_earnings e
                      where e.session_id = d.session_id and e.kind = 'PLAN_CALL' and e.reason = 'PLAN_CALL:' || d.unit)
  on conflict do nothing;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;
revoke execute on function public.quota_return(uuid, smallint, text) from public, anon, authenticated;
grant  execute on function public.quota_return(uuid, smallint, text) to service_role;

revoke all on function private.plan_used_seconds(uuid, timestamptz) from public, anon, authenticated;
revoke all on function private.plan_units(uuid) from public, anon, authenticated;
revoke all on function private.settle_plan_session(uuid) from public, anon, authenticated;

-- Kiểm (SQL editor):
--   select kind, count(*) from pharmacist_earnings group by kind;            → có PLAN_CALL sau phiên dùng lượt đầu tiên
--   select public.claim_plan_call_timeouts();                                  → {endedCalls: [], endedSessions: []} khi không có gì
--   select tgname from pg_trigger where tgname = 'zz_plan_session_settle';     → 1 dòng
