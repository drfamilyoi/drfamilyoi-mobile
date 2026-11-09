-- 104_family_feature_switches.sql — DFOI-378: chủ nhóm bật/tắt từng tính năng của gói cho từng thành viên.
--
--  * family_feature_switches: chỉ lưu khi chủ nhóm đã đổi; KHÔNG có dòng = bật (AC8: người mới vào là bật hết).
--    Rời nhóm thì xoá dòng của người đó (vào lại bắt đầu bật). RLS bật, 0 policy cố ý: chỉ qua hàm.
--  * Hai tính năng: AI_CHAT (túi AI nhóm, 102) và PLAN_CALLS (túi lượt gọi nhóm, 098/103). Tắt chỉ mất phần của
--    NHÓM; gói riêng và lượt thử của thành viên không đổi.
--  * Thay thân hai hàm giữ chỗ: private.family_feature_allowed (102) và private.quota_member_allowed (098).
--  * set_family_feature (chỉ chủ nhóm, sai người → 42501 = HTTP 403), family_plan_overview (chỉ chủ nhóm: số đếm
--    và ngày, không bao giờ nội dung tư vấn / AI).
--  * Thành viên thấy trạng thái của mình qua my_call_quota().memberAllowed và my_ai_quota().aiBlockedByHost.
--
--  * Phiên đã được cấp lượt thì tắt công tắc KHÔNG giữa chừng: cuộc gọi cứ tiếp tục, nhưng gia hạn (plan_call_extend →
--    quota_reserve unit 2) sẽ bị `quota_member_allowed` chặn. Chọn cách nhỏ nhất: `consultation_calls` (bản 099) được
--    thay lại với đúng một điều kiện, `plan.canExtend` = false khi lượt là của nhóm và thành viên đã bị tắt PLAN_CALLS
--    (người có gói riêng, chủ túi là chính mình, vẫn gia hạn được). Cho phép gia hạn thì phải chép lại cả quota_reserve.
--  * Lượt giữ cho lịch hẹn (106: DEDUCT có booking_id) tính vào `callsUsed` tới khi được trả lại.
--  * `callsUsed` / `cycleEndsAt` chỉ tính túi còn sống: túi bị thay khi nâng gói (EXPIRE, REPLACED) bị loại.
--
-- Chạy sau 102 và 103. Chạy lại được. Không cần deploy BE. Kiểm: scripts/payments/test104.mjs.

begin;

create table if not exists public.family_feature_switches (
  group_id   uuid not null references public.family_groups(id) on delete cascade,
  member_id  uuid not null references public.users(id) on delete cascade,
  feature    text not null check (feature in ('AI_CHAT', 'PLAN_CALLS')),
  enabled    boolean not null,
  updated_at timestamptz not null default now(),
  primary key (group_id, member_id, feature)
);
alter table public.family_feature_switches enable row level security; -- 0 policy cố ý
revoke all on public.family_feature_switches from public, anon, authenticated;

-- Nhóm mà p_member đang là thành viên (không phải chủ nhóm). Một người một nhóm (095).
create or replace function private.member_group(p_member uuid)
returns uuid
language sql stable security definer set search_path = '' as $$
  select g.id from public.family_relationships fr
    join public.family_groups g on g.id = fr.group_id and g.host_id = fr.caregiver_id
   where fr.patient_id = p_member and g.host_id <> p_member
   order by fr.created_at, fr.id
   limit 1;
$$;
revoke all on function private.member_group(uuid) from public, anon, authenticated;

create or replace function private.family_feature_allowed(p_member uuid, p_feature text)
returns boolean
language sql stable security definer set search_path = '' as $$
  select not exists (select 1 from public.family_feature_switches s
                      where s.group_id = private.member_group(p_member) and s.member_id = p_member
                        and s.feature = p_feature and not s.enabled);
$$;
revoke all on function private.family_feature_allowed(uuid, text) from public, anon, authenticated;

-- 098 gọi với chủ túi = chủ nhóm của thành viên.
create or replace function private.quota_member_allowed(p_owner uuid, p_member uuid)
returns boolean
language sql stable security definer set search_path = '' as $$
  select private.family_feature_allowed(p_member, 'PLAN_CALLS');
$$;
revoke all on function private.quota_member_allowed(uuid, uuid) from public, anon, authenticated;

create or replace function private.family_switches_on_leave()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.family_feature_switches where group_id = old.group_id and member_id = old.patient_id;
  return null;
end;
$$;
drop trigger if exists family_switches_on_leave on public.family_relationships;
create trigger family_switches_on_leave after delete on public.family_relationships
  for each row execute function private.family_switches_on_leave();

create or replace function public.set_family_feature(p_member uuid, p_feature text, p_enabled boolean)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_group uuid;
begin
  if p_feature is null or p_feature not in ('AI_CHAT', 'PLAN_CALLS') or p_enabled is null then
    raise exception 'invalid: feature' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(342, 1); -- cùng khoá với 095: không chạy song song với rời nhóm / giải tán
  select g.id into v_group from public.family_groups g
    join public.family_relationships fr on fr.group_id = g.id and fr.caregiver_id = g.host_id
   where g.host_id = auth.uid() and fr.patient_id = p_member and p_member <> g.host_id;
  if v_group is null then
    raise exception 'forbidden: host only' using errcode = '42501';
  end if;
  insert into public.family_feature_switches (group_id, member_id, feature, enabled)
  values (v_group, p_member, p_feature, p_enabled)
  on conflict (group_id, member_id, feature) do update set enabled = excluded.enabled, updated_at = now();
  return jsonb_build_object('memberId', p_member, 'feature', p_feature, 'enabled', p_enabled);
end;
$$;
revoke all on function public.set_family_feature(uuid, text, boolean) from public, anon;
grant execute on function public.set_family_feature(uuid, text, boolean) to authenticated;

-- Màn của chủ nhóm (S62). Chỉ số đếm và ngày.
create or replace function public.family_plan_overview()
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_host  uuid := auth.uid();
  v_group uuid;
  v_pots  uuid[];
  v_calls integer;
  v_end   timestamptz;
  v_pool  jsonb;
  v_ai    jsonb;
  v_day   timestamptz := private.ai_vn_day_start(now());
begin
  select id into v_group from public.family_groups where host_id = v_host;
  if v_host is null or v_group is null then
    raise exception 'forbidden: host only' using errcode = '42501';
  end if;
  perform private.quota_grant_cycle(v_host, now());
  -- Chỉ túi còn sống: túi bị thay khi nâng gói (EXPIRE) vẫn nằm trong chu kỳ nhưng không còn là túi của nhóm.
  select coalesce(array_agg(p.grant_id), '{}'), coalesce(sum(p.remaining), 0)::integer,
         coalesce(min(p.cycle_end) filter (where p.remaining > 0), max(p.cycle_end))
    into v_pots, v_calls, v_end
    from private.quota_pots(v_host, 'GROUP', now()) p
   where not exists (select 1 from public.call_quota_ledger e where e.grant_id = p.grant_id and e.entry_type = 'EXPIRE');
  v_pool := private.ai_quota_pools(v_host) -> 'pools' -> 0;
  if v_pool ->> 'pool' = 'GROUP' then
    v_ai := private.ai_quota_line(v_pool, now());
  end if;
  return jsonb_build_object('groupId', v_group, 'callsRemaining', v_calls, 'cycleEndsAt', v_end, 'aiPool', v_ai,
    'members', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', u.id, 'name', u.full_name,
               'callsUsed', coalesce((select -sum(l.amount) from public.call_quota_ledger l
                                       where l.member_id = u.id and l.grant_id = any (v_pots)
                                         and l.entry_type in ('DEDUCT', 'RETURN')), 0),
               -- Giả định cửa sổ THEO NGÀY (w.starts_at = v_day): gói trả phí có ai_weekly_limit sẽ đọc 0.
               'aiToday', (select count(*) from public.ai_quota_usage a
                             join public.ai_quota_windows w on w.id = a.window_id
                            where a.user_id = u.id and a.returned_at is null
                              and w.owner_id = v_host and w.pool = 'OWN' and w.starts_at = v_day),
               'aiChat', private.family_feature_allowed(u.id, 'AI_CHAT'),
               'planCalls', private.family_feature_allowed(u.id, 'PLAN_CALLS'),
               'locked', not private.member_active(v_host, u.id))
             order by fr.created_at, fr.id)
        from public.family_relationships fr
        join public.users u on u.id = fr.patient_id
       where fr.group_id = v_group and fr.caregiver_id = v_host and fr.patient_id <> v_host), '[]'::jsonb));
end;
$$;
revoke all on function public.family_plan_overview() from public, anon;
grant execute on function public.family_plan_overview() to authenticated;

-- 099 + canExtend false khi lượt nhóm của thành viên đã bị chủ nhóm tắt PLAN_CALLS.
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
                   and v_used < s.call_minutes * 60 * v_units
                   and (s.call_source <> 'GROUP_QUOTA' or private.quota_owner(s.patient_id) = s.patient_id
                        or private.family_feature_allowed(s.patient_id, 'PLAN_CALLS')));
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

notify pgrst, 'reload schema';
commit;

-- Kiểm (SQL editor):
--   select relrowsecurity from pg_class where relname = 'family_feature_switches';                → true
--   select count(*) from pg_policies where tablename = 'family_feature_switches';                 → 0
--   select private.quota_member_allowed(gen_random_uuid(), gen_random_uuid());                    → true
--   select prosrc not like '%select true%' from pg_proc where proname = 'family_feature_allowed'; → true
--   SQL editor không có auth.uid(): family_plan_overview() ở đây báo 'forbidden: host only' — kiểm bằng JWT thật.
