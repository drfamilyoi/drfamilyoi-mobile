-- DFOI-377: keep the first reserved use after 60 seconds of an accepted,
-- completed consultation, including text-only sessions. Pending time is excluded.
-- Apply after 099. Existing ledger entries are untouched. The existing settlement
-- trigger uses the replacement on future completions; no trigger or grant changes.

begin;

create or replace function public.quota_return(p_session uuid, p_unit smallint default null, p_reason text default 'NOT_COUNTED')
returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_n integer;
  v_used boolean;
begin
  -- Protect unit 1 once an accepted session has run for at least 60 seconds.
  -- An active session uses the current server time; a completed one uses ended_at.
  select exists (
    select 1 from public.consultation_sessions s
    where s.id = p_session and s.accepted_at is not null
      and case s.status
        when 'ACTIVE' then clock_timestamp() - s.accepted_at >= interval '60 seconds'
        when 'COMPLETED' then s.ended_at - s.accepted_at >= interval '60 seconds'
        else false
      end
  ) into v_used;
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
  if exists (select 1 from public.payments where session_id = p_session and purpose = 'CONSULTATION') then
    return;
  end if;
  v_units := private.plan_units(p_session);
  if v_units = 0 then
    return;
  end if;
  if s.status <> 'COMPLETED' or s.accepted_at is null or s.ended_at is null
     or s.ended_at - s.accepted_at < interval '60 seconds' then
    perform public.quota_return(p_session, null, case when s.status = 'COMPLETED' then 'SESSION_UNDER_60S' else 'NOT_COUNTED' end);
    return;
  end if;

  -- The first unit covers text, voice or video. Extensions and the higher
  -- payout rate still depend on actual connected call time.
  v_connected_seconds := private.plan_used_seconds(p_session, s.ended_at);
  v_period := s.call_minutes * 60;
  v_need := least(v_units, greatest(1, ceil(v_connected_seconds::numeric / v_period)::integer));
  if v_need < v_units then
    perform public.quota_return(p_session, 2::smallint, 'EXTENSION_UNUSED');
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

commit;
