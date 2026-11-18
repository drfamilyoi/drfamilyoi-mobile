-- 129_plan_quota_on_match (DFOI-377, Khoa 18/11): a plan session's first unit is used the moment
-- the patient is matched — the pharmacist accepts (accepted_at set). 127 still returned it when the
-- patient never took part (NO_SHOW); that refund is gone. Unit 2 (extension) is still returned when
-- unused. Pharmacist pay unchanged: PLAN_CALL earning only for a session >= 60 s from accept.
-- Bookings unchanged: a confirmed booking nobody joins still returns its unit (BOOKING_NO_SHOW, 115).
-- Replaces public.quota_return and private.settle_plan_session of 127, drops plan_patient_engaged.
-- Run after 127. No BE or app change. Rollback: rerun 127_plan_quota_no_grace.

begin;

create or replace function public.quota_return(p_session uuid, p_unit smallint default null, p_reason text default 'NOT_COUNTED')
returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_n integer;
  v_matched boolean;
begin
  -- Unit 1 is used once a pharmacist has accepted the session.
  v_matched := exists (select 1 from public.consultation_sessions
                        where id = p_session and accepted_at is not null);
  insert into public.call_quota_ledger (owner_id, source, entry_type, amount, grant_id, session_id, member_id, unit, reason)
  select d.owner_id, d.source, 'RETURN', 1, d.grant_id, d.session_id, d.member_id, d.unit, left(p_reason, 100)
    from public.call_quota_ledger d
   where d.session_id = p_session and d.entry_type = 'DEDUCT' and (p_unit is null or d.unit = p_unit)
     and not (v_matched and d.unit = 1)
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
  if s.status <> 'COMPLETED' or s.ended_at is null then
    -- quota_return keeps unit 1 of an accepted session; only an unused extension comes back.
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

drop function if exists private.plan_patient_engaged(uuid);

commit;

-- Kiểm: không hàm nào còn dùng plan_patient_engaged, và hàm đó đã xoá.
-- select proname, pg_get_functiondef(oid) ~ 'plan_patient_engaged' as engaged
--   from pg_proc where proname in ('quota_return', 'settle_plan_session');
-- Expect: two rows, engaged = false.
-- select to_regprocedure('private.plan_patient_engaged(uuid)');  → null
