-- 137_plan_chat_counts — a plan session the patient took part in uses the plan call, chat only included.
--
-- 133 (Huy) marks a PLAN session's call as used (quota_finalized_at) only when the patient starts a
-- call, or at match when autoVoice is on. A patient who only chatted, or only answered the
-- pharmacist's call, got the call back (settle_plan_session → quota_return 'NO_CALL') and the
-- pharmacist earned nothing. Rule (Khoa 24/11, same as 127): unit 1 is used once the patient takes
-- part — starts a call, answers one, or sends a message. Nothing from the patient → still returned.
--
-- Only these two functions change; bodies are live's (= 133) plus the engaged check.
-- Run after 133. Safe to re-run. Undo: re-run the two functions from 133.

create or replace function private.plan_patient_engaged(p_session uuid)
returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.consultation_sessions s
     where s.id = p_session and s.accepted_at is not null
       and (exists (select 1 from public.call_records c
                     where c.session_id = s.id
                       and (c.caller_id = s.patient_id or c.callee_joined_at is not null))
            or exists (select 1 from public.chat_messages m
                        where m.session_id = s.id and m.sender_id = s.patient_id))
  );
$$;
revoke all on function private.plan_patient_engaged(uuid) from public, anon, authenticated;

create or replace function public.quota_return(p_session uuid, p_unit smallint default null, p_reason text default 'NOT_COUNTED')
returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_n integer;
  v_used boolean;
begin
  -- Unit 1 is used once the patient has taken part in the accepted session.
  select case when s.consultation_mode = 'PLAN'
              then s.quota_finalized_at is not null or private.plan_patient_engaged(s.id)
              else s.accepted_at is not null end
    into v_used from public.consultation_sessions s where s.id = p_session;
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

create or replace function private.settle_plan_session(p_session uuid)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  s        public.consultation_sessions%rowtype;
  v_connected_seconds integer;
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
  if s.consultation_mode = 'PLAN' then
    if s.quota_finalized_at is null and not private.plan_patient_engaged(p_session) then
      perform public.quota_return(p_session, null, 'NO_CALL');
      return;
    end if;
    if s.status = 'COMPLETED' and s.ended_at is not null then
      v_units := private.plan_units(p_session);
      v_period := s.call_minutes * 60;
      v_connected_seconds := private.plan_used_seconds(p_session, s.ended_at);
      v_need := least(v_units, greatest(1, ceil(v_connected_seconds::numeric / v_period)::integer));
      if v_need < v_units then
        perform public.quota_return(p_session, 2::smallint, 'EXTENSION_UNUSED');
      end if;
      for u in 1..v_need loop
        insert into public.pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, session_id, reason)
        values (s.pharmacist_id, 'PLAN_CALL', 30000,
                date_trunc('month', s.ended_at at time zone 'Asia/Ho_Chi_Minh')::date, p_session, 'PLAN_CALL:' || u)
        on conflict do nothing;
      end loop;
    end if;
    return;
  end if;
  if exists (select 1 from public.payments where session_id = p_session and purpose = 'CONSULTATION') then
    return;
  end if;
  v_units := private.plan_units(p_session);
  if v_units = 0 then
    return;
  end if;
  if s.status <> 'COMPLETED' or s.ended_at is null then
    perform public.quota_return(p_session, null, 'NOT_COUNTED');
    return;
  end if;

  -- Extensions and the higher payout rate still depend on actual connected call time.
  v_connected_seconds := private.plan_used_seconds(p_session, s.ended_at);
  v_period := s.call_minutes * 60;
  v_need := least(v_units, greatest(1, ceil(v_connected_seconds::numeric / v_period)::integer));
  if v_need < v_units then
    perform public.quota_return(p_session, 2::smallint, 'EXTENSION_UNUSED');
  end if;

  -- Pay rule unchanged from 120: no earning for a session under 60 s from accept.
  if s.ended_at - s.accepted_at < interval '60 seconds' then
    return;
  end if;
  select coalesce(plan_call_rate_vnd, 20000), coalesce(plan_call_long_rate_vnd, 40000) into v_rate, v_long
    from public.platform_settings;
  v_rate := coalesce(v_rate, 20000);
  v_long := coalesce(v_long, 40000);
  v_month := date_trunc('month', s.ended_at at time zone 'Asia/Ho_Chi_Minh')::date;
  for u in 1..v_need loop
    v_secs := least(v_period, v_connected_seconds - (u - 1) * v_period);
    insert into public.pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, session_id, reason)
    values (s.pharmacist_id, 'PLAN_CALL', case when v_secs > 300 then v_long else v_rate end, v_month, p_session,
            'PLAN_CALL:' || u)
    on conflict do nothing;
  end loop;
end;
$$;

-- Kiểm (live): đủ ba hàm, settle có câu kiểm mới.
-- select pg_get_functiondef('private.settle_plan_session(uuid)'::regprocedure) ~ 'plan_patient_engaged';  -- true
