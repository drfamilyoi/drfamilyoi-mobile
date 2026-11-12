-- 110_quota_rules_and_plan_request_note.sql — ba thay đổi Huy chốt 12/11/2026 (nhánh `fixes`).
--
-- 1. AI gói trả phí (Gia đình 15, Vàng 30 tin): cửa sổ CUỘN 24 GIỜ tính từ tin đầu tiên của túi, không còn 00:00 VN.
--    Túi nhóm dùng chung bộ đếm OWN của chủ nhóm (102), nên ai trong nhóm nhắn trước thì mở cửa sổ cho cả nhóm; hết 24 giờ,
--    cửa sổ kế tiếp chỉ mở khi có người nhắn tiếp. Người trả phí không ở nhóm nào: cùng luật, tính từ tin của chính họ.
--    Miễn phí giữ 5 tin / 7 ngày cuộn. Nhóm của chủ nhóm Miễn phí không có túi chung (102 đã vậy): mỗi người dùng túi
--    Miễn phí của mình. Cửa sổ ngày cũ (00:00 → 00:00) đang chạy vẫn được dùng tới khi hết, rồi sang cửa sổ cuộn.
--
-- 2. Lượt gọi thử chỉ dành cho người dùng Miễn phí. Thứ tự nguồn mới (chọn ở private.quota_pick, dùng chung cho
--    consultation_call_source, quota_reserve, quota_hold_booking):
--      túi gói của chính mình (còn lượt) → túi của chủ nhóm (nếu được phép) → lượt thử (chỉ khi gói hiện tại = FREE) → NONE.
--    Người đang có gói Gia đình / Vàng không bao giờ trừ lượt thử; gói hết hạn về Miễn phí thì lượt thử (còn hạn) dùng lại được.
--    Thành viên Miễn phí trong nhóm trả phí dùng túi nhóm trước, giữ lượt thử cho sau.
--    consultation_call_source trả thêm `trialEligible` (app ẩn dòng lượt thử khi false).
--
-- 3. Yêu cầu ghép nhanh / gửi thẳng dược sĩ có chủ đề, ghi chú và tệp (bảng yêu cầu giống "Nhắn ngay"):
--    plan_call_requests.topic (≤ 200) / request_note (≤ 2000); plan_call_create nhận p_topic, p_note, p_attachments (≤ 5
--    tệp đã tải lên của chính mình); plan_call_accept chép chủ đề + ghi chú sang phiên (DFOI-394 không thể quay lại);
--    hộp p15 trả topic, requestNote, attachmentCount. consultation_attachments.plan_request_id: dược sĩ chỉ đọc được tệp
--    SAU KHI nhận (người của phiên), trước đó chỉ thấy chủ đề + ghi chú. "Thử lại" ở màn chờ gửi lại cùng tệp: tệp được
--    chuyển từ yêu cầu cũ chưa thành phiên. Giá trả phí vẫn cố định 50.000₫ (106).
--
-- Chạy sau 102, 103, 104, 106. Chạy lại được. BE cũ vẫn chạy (p_topic/p_note/p_attachments có mặc định); chạy rồi
-- deploy BE nhánh `fixes`, rồi cài app. Kiểm: scripts/payments/test110.mjs.

begin;

-- ================================================================ 1. AI: cửa sổ cuộn 24 giờ cho gói trả phí
comment on column public.subscription_packages.ai_weekly_limit is
  'DFOI-318/110: số tin AI mỗi 7 ngày cuộn. Có giá trị thì thay cho ai_daily_limit; null = mỗi 24 giờ cuộn từ tin đầu tiên.';

-- Cửa sổ đang chạy của một túi lúc p_at: cửa sổ chứa p_at, với cả DAY lẫn WEEK (null nếu chưa mở).
create or replace function private.ai_quota_window(p_owner uuid, p_pool text, p_period text, p_at timestamptz)
returns public.ai_quota_windows
language sql stable security definer set search_path = '' as $$
  select w.* from public.ai_quota_windows w
   where w.owner_id = p_owner and w.pool = p_pool
     and w.starts_at <= p_at and w.ends_at > p_at
   order by w.starts_at desc
   limit 1;
$$;

-- {pool, limit, used, remaining, period, resetsAt}. Chưa mở cửa sổ: used 0, resetsAt null (đếm từ tin đầu tiên).
create or replace function private.ai_quota_line(p_pool jsonb, p_at timestamptz)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_w     public.ai_quota_windows;
  v_limit integer := (p_pool->>'limit')::int;
  v_used  integer;
begin
  v_w := private.ai_quota_window((p_pool->>'owner')::uuid, p_pool->>'store', p_pool->>'period', p_at);
  v_used := coalesce(v_w.used, 0);
  return jsonb_build_object('pool', p_pool->>'pool', 'limit', v_limit, 'used', v_used,
    'remaining', greatest(v_limit - v_used, 0), 'period', p_pool->>'period', 'resetsAt', v_w.ends_at);
end;
$$;

-- 102 + cửa sổ DAY mới mở từ p_at, dài 24 giờ.
create or replace function private.ai_quota_reserve_at(p_user uuid, p_at timestamptz)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_ctx   jsonb;
  v_pool  jsonb;
  v_line  jsonb;
  v_last  jsonb;
  v_reset timestamptz;
  v_w     public.ai_quota_windows;
  v_usage uuid;
begin
  if p_user is null or not exists (select 1 from public.users u where u.id = p_user) then
    raise exception 'not found: user';
  end if;
  v_ctx := private.ai_quota_pools(p_user);

  -- Khoá mọi túi sẽ xét, luôn theo thứ tự OWN/FREE rồi GROUP: không bao giờ khoá chéo.
  for v_pool in select * from jsonb_array_elements(v_ctx->'pools') loop
    perform pg_advisory_xact_lock(hashtextextended('ai_quota:' || (v_pool->>'owner') || ':' || (v_pool->>'store'), 0));
  end loop;

  for v_pool in select * from jsonb_array_elements(v_ctx->'pools') loop
    v_line := private.ai_quota_line(v_pool, p_at);
    v_last := v_line;
    if v_line->>'resetsAt' is not null then
      v_reset := least(coalesce(v_reset, (v_line->>'resetsAt')::timestamptz), (v_line->>'resetsAt')::timestamptz);
    end if;
    continue when (v_line->>'remaining')::int <= 0;

    v_w := private.ai_quota_window((v_pool->>'owner')::uuid, v_pool->>'store', v_pool->>'period', p_at);
    if v_w.id is null then
      insert into public.ai_quota_windows (owner_id, pool, starts_at, ends_at, used)
      values ((v_pool->>'owner')::uuid, v_pool->>'store', p_at,
              p_at + case when v_pool->>'period' = 'DAY' then interval '1 day' else interval '7 days' end, 1)
      on conflict (owner_id, pool, starts_at) do update set used = public.ai_quota_windows.used + 1
      returning * into v_w;
    else
      update public.ai_quota_windows set used = used + 1 where id = v_w.id returning * into v_w;
    end if;
    insert into public.ai_quota_usage (user_id, window_id, created_at) values (p_user, v_w.id, p_at)
    returning id into v_usage;

    return jsonb_build_object('allowed', true, 'pool', v_pool->>'pool', 'usageId', v_usage,
      'limit', (v_pool->>'limit')::int, 'used', v_w.used, 'remaining', greatest((v_pool->>'limit')::int - v_w.used, 0),
      'period', v_pool->>'period', 'resetsAt', v_w.ends_at,
      'plan', v_ctx->>'plan', 'upgradeTo', v_ctx->>'upgradeTo');
  end loop;

  return jsonb_build_object('allowed', false, 'pool', v_last->>'pool', 'usageId', null,
    'limit', (v_last->>'limit')::int, 'used', (v_last->>'used')::int, 'remaining', 0,
    'period', v_last->>'period', 'resetsAt', v_reset,
    'plan', v_ctx->>'plan', 'upgradeTo', v_ctx->>'upgradeTo');
end;
$$;

-- 104 + "aiToday" = số tin của thành viên trong cửa sổ đang chạy của túi nhóm (thay cho "từ 00:00").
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
  v_win   uuid;
begin
  select id into v_group from public.family_groups where host_id = v_host;
  if v_host is null or v_group is null then
    raise exception 'forbidden: host only' using errcode = '42501';
  end if;
  perform private.quota_grant_cycle(v_host, now());
  select coalesce(array_agg(p.grant_id), '{}'), coalesce(sum(p.remaining), 0)::integer,
         coalesce(min(p.cycle_end) filter (where p.remaining > 0), max(p.cycle_end))
    into v_pots, v_calls, v_end
    from private.quota_pots(v_host, 'GROUP', now()) p
   where not exists (select 1 from public.call_quota_ledger e where e.grant_id = p.grant_id and e.entry_type = 'EXPIRE');
  v_pool := private.ai_quota_pools(v_host) -> 'pools' -> 0;
  if v_pool ->> 'pool' = 'GROUP' then
    v_ai := private.ai_quota_line(v_pool, now());
    v_win := (private.ai_quota_window(v_host, 'OWN', v_pool ->> 'period', now())).id;
  end if;
  return jsonb_build_object('groupId', v_group, 'callsRemaining', v_calls, 'cycleEndsAt', v_end, 'aiPool', v_ai,
    'members', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', u.id, 'name', u.full_name,
               'callsUsed', coalesce((select -sum(l.amount) from public.call_quota_ledger l
                                       where l.member_id = u.id and l.grant_id = any (v_pots)
                                         and l.entry_type in ('DEDUCT', 'RETURN')), 0),
               'aiToday', (select count(*) from public.ai_quota_usage a
                            where a.user_id = u.id and a.returned_at is null and a.window_id = v_win),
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

-- ================================================================ 2. Lượt thử chỉ cho Miễn phí
-- Túi sẽ trừ cho lượt 1 của p_user. Người gọi đã khoá hàng users (người dùng rồi chủ túi) và đã quota_grant_cycle.
-- blocked = túi chủ nhóm còn lượt nhưng chủ nhóm tắt quyền của thành viên này (104).
create or replace function private.quota_pick(p_user uuid)
returns table (owner_id uuid, source text, grant_id uuid, blocked boolean)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_owner   uuid := private.quota_owner(p_user);
  v_pot     uuid;
  v_blocked boolean := false;
begin
  select p.grant_id into v_pot from private.quota_pots(v_owner, 'GROUP', now()) p where p.remaining > 0 limit 1;
  if v_pot is not null then
    if v_owner = p_user or private.quota_member_allowed(v_owner, p_user) then
      return query select v_owner, 'GROUP'::text, v_pot, false;
      return;
    end if;
    v_blocked := true;
  end if;
  if public.active_package(p_user) = 'FREE' then
    select p.grant_id into v_pot from private.quota_pots(p_user, 'TRIAL', now()) p where p.remaining > 0 limit 1;
    if v_pot is not null then
      return query select p_user, 'TRIAL'::text, v_pot, v_blocked;
      return;
    end if;
  end if;
  return query select v_owner, 'GROUP'::text, null::uuid, v_blocked;
end;
$$;
revoke all on function private.quota_pick(uuid) from public, anon, authenticated;

create or replace function public.consultation_call_source(p_user uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_owner   uuid;
  v_trial   integer;
  v_trial_end timestamptz;
  v_group   integer;
  v_group_end timestamptz;
  v_own     integer;
  v_allowed boolean;
  v_eligible boolean;
  v_pick    record;
  v_pkg     public.subscription_packages%rowtype;
  v_free    public.subscription_packages%rowtype;
  v_source  text;
  v_pot     uuid;
begin
  if p_user is null then
    raise exception 'forbidden: not signed in';
  end if;
  perform private.quota_grant_cycle(p_user, now());
  v_owner := private.quota_owner(p_user);
  if v_owner <> p_user then
    perform private.quota_grant_cycle(v_owner, now());
  end if;
  select coalesce(sum(remaining), 0), min(cycle_end) filter (where remaining > 0) into v_trial, v_trial_end
    from private.quota_pots(p_user, 'TRIAL', now());
  select coalesce(sum(remaining), 0), min(cycle_end) filter (where remaining > 0) into v_group, v_group_end
    from private.quota_pots(v_owner, 'GROUP', now());
  select coalesce(sum(remaining), 0) into v_own from private.quota_pots(p_user, 'GROUP', now());
  v_allowed := v_owner = p_user or private.quota_member_allowed(v_owner, p_user);
  v_eligible := public.active_package(p_user) = 'FREE';
  select * into v_pick from private.quota_pick(p_user);
  v_source := case when v_pick.grant_id is null then 'NONE' when v_pick.source = 'TRIAL' then 'TRIAL' else 'GROUP_QUOTA' end;
  select grant_id into v_pot from private.quota_pots(v_owner, 'GROUP', now()) where remaining > 0 limit 1;
  select * into v_pkg from public.subscription_packages
   where code = coalesce(private.quota_pot_package(v_pot), public.active_package(v_owner));
  select * into v_free from public.subscription_packages where code = 'FREE';
  return jsonb_build_object(
    'source', v_source,
    'trialRemaining', v_trial, 'trialExpiresAt', v_trial_end, 'trialEligible', v_eligible,
    'groupRemaining', v_group, 'groupCycleEndsAt', v_group_end, 'ownRemaining', v_own,
    'memberAllowed', v_allowed, 'ownerId', v_owner, 'package', v_pkg.code,
    'maxCallMinutes', case v_source when 'TRIAL' then v_free.max_call_minutes else v_pkg.max_call_minutes end);
end;
$$;
revoke execute on function public.consultation_call_source(uuid) from public, anon, authenticated;
grant  execute on function public.consultation_call_source(uuid) to service_role;

-- 103 + lượt 1 chọn bằng quota_pick.
create or replace function public.quota_reserve(p_user uuid, p_session uuid, p_unit smallint default 1)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_owner   uuid;
  v_source  text;
  v_first   public.call_quota_ledger%rowtype;
  v_pot     uuid;
  v_pick    record;
  v_minutes integer;
  v_left    integer;
  v_s       public.consultation_sessions%rowtype;
begin
  if p_unit is null or p_unit not in (1, 2) then
    raise exception 'invalid: unit must be 1 or 2';
  end if;
  select * into v_s from public.consultation_sessions where id = p_session;
  if not found then
    raise exception 'not found: consultation';
  end if;
  if v_s.patient_id is distinct from p_user then
    raise exception 'forbidden: not the patient of this consultation';
  end if;

  perform 1 from public.users where id = p_user for update;
  if p_unit = 1 then
    perform private.quota_grant_cycle(p_user, now());
    v_owner := private.quota_owner(p_user);
  else
    select * into v_first from public.call_quota_ledger
     where session_id = p_session and unit = 1 and entry_type = 'DEDUCT';
    if not found then
      raise exception 'conflict: consultation has no plan call';
    end if;
    v_owner := v_first.owner_id;
  end if;
  if v_owner <> p_user then
    perform 1 from public.users where id = v_owner for update;
  end if;

  if exists (select 1 from public.call_quota_ledger where session_id = p_session and unit = p_unit and entry_type = 'DEDUCT') then
    return jsonb_build_object('source', v_s.call_source, 'callMinutes', v_s.call_minutes, 'duplicate', true,
      'remaining', (select coalesce(sum(remaining), 0) from private.quota_pots(
         (select owner_id from public.call_quota_ledger where session_id = p_session and unit = p_unit and entry_type = 'DEDUCT'),
         (select source from public.call_quota_ledger where session_id = p_session and unit = p_unit and entry_type = 'DEDUCT'), now())));
  end if;

  if v_s.status not in ('PENDING', 'ACTIVE') then
    raise exception 'conflict: consultation is not open';
  end if;
  if exists (select 1 from public.payments where session_id = p_session and purpose = 'CONSULTATION') then
    raise exception 'conflict: consultation is already paid';
  end if;
  perform private.quota_grant_cycle(v_owner, now());
  if p_unit = 1 then
    select * into v_pick from private.quota_pick(p_user);
    if v_pick.grant_id is null then
      if v_pick.blocked then
        raise exception 'forbidden: member not allowed';
      end if;
      raise exception 'conflict: no quota left';
    end if;
    v_owner := v_pick.owner_id; v_source := v_pick.source; v_pot := v_pick.grant_id;
  else
    v_source := v_first.source;
    if v_source = 'GROUP' and v_owner <> p_user and not private.quota_member_allowed(v_owner, p_user) then
      raise exception 'forbidden: member not allowed';
    end if;
    select grant_id into v_pot from private.quota_pots(v_owner, v_source, now()) where remaining > 0 limit 1;
  end if;
  if v_pot is null then
    raise exception 'conflict: no quota left';
  end if;

  insert into public.call_quota_ledger (owner_id, source, entry_type, amount, grant_id, session_id, member_id, unit, reason)
  values (v_owner, v_source, 'DEDUCT', -1, v_pot, p_session, p_user, p_unit, case p_unit when 1 then 'CALL' else 'EXTENSION' end);

  if p_unit = 1 then
    select case v_source when 'TRIAL' then f.max_call_minutes else k.max_call_minutes end into v_minutes
      from public.subscription_packages f, public.subscription_packages k
     where f.code = 'FREE' and k.code = coalesce(private.quota_pot_package(v_pot), public.active_package(v_owner));
    update public.consultation_sessions
       set call_source = case v_source when 'TRIAL' then 'TRIAL' else 'GROUP_QUOTA' end, call_minutes = v_minutes
     where id = p_session;
  else
    v_minutes := v_s.call_minutes;
  end if;
  select coalesce(sum(remaining), 0) into v_left from private.quota_pots(v_owner, v_source, now());
  return jsonb_build_object('source', case v_source when 'TRIAL' then 'TRIAL' else 'GROUP_QUOTA' end,
    'ownerId', v_owner, 'grantId', v_pot, 'unit', p_unit, 'callMinutes', v_minutes, 'remaining', v_left);
end;
$$;
revoke execute on function public.quota_reserve(uuid, uuid, smallint) from public, anon, authenticated;
grant  execute on function public.quota_reserve(uuid, uuid, smallint) to service_role;

-- 106 + chọn bằng quota_pick.
create or replace function private.quota_hold_booking(p_user uuid, p_booking uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_owner  uuid;
  v_pick   record;
  v_left   integer;
begin
  perform 1 from public.users where id = p_user for update;
  perform private.quota_grant_cycle(p_user, now());
  v_owner := private.quota_owner(p_user);
  if v_owner <> p_user then
    perform 1 from public.users where id = v_owner for update;
    perform private.quota_grant_cycle(v_owner, now());
  end if;
  select * into v_pick from private.quota_pick(p_user);
  if v_pick.grant_id is null then
    if v_pick.blocked then
      raise exception 'forbidden: member not allowed';
    end if;
    raise exception 'conflict: no quota left';
  end if;
  insert into public.call_quota_ledger (owner_id, source, entry_type, amount, grant_id, booking_id, member_id, unit, reason)
  values (v_pick.owner_id, v_pick.source, 'DEDUCT', -1, v_pick.grant_id, p_booking, p_user, 1, 'BOOKING');
  select coalesce(sum(remaining), 0) into v_left from private.quota_pots(v_pick.owner_id, v_pick.source, now());
  return jsonb_build_object('source', case v_pick.source when 'TRIAL' then 'TRIAL' else 'GROUP_QUOTA' end, 'remaining', v_left);
end;
$$;
revoke all on function private.quota_hold_booking(uuid, uuid) from public, anon, authenticated;

-- ================================================================ 3. Chủ đề, ghi chú, tệp của yêu cầu dùng lượt
alter table public.plan_call_requests
  add column if not exists topic text,
  add column if not exists request_note text;
alter table public.plan_call_requests drop constraint if exists plan_call_requests_topic_length;
alter table public.plan_call_requests add constraint plan_call_requests_topic_length
  check (topic is null or char_length(topic) between 1 and 200);
alter table public.plan_call_requests drop constraint if exists plan_call_requests_note_length;
alter table public.plan_call_requests add constraint plan_call_requests_note_length
  check (request_note is null or char_length(request_note) between 1 and 2000);

alter table public.consultation_attachments
  add column if not exists plan_request_id uuid references public.plan_call_requests(id) on delete set null;
alter table public.consultation_attachments drop constraint if exists consultation_attachments_one_target;
alter table public.consultation_attachments add constraint consultation_attachments_one_target
  check (num_nonnulls(payment_id, message_id, plan_request_id) <= 1);
create index if not exists consultation_attachments_plan_request on public.consultation_attachments (plan_request_id)
  where plan_request_id is not null;
-- Client vẫn chỉ chèn dòng chưa gắn vào đâu (085), giờ tính cả plan_request_id.
drop policy if exists "consultation attachments insert own" on public.consultation_attachments;
create policy "consultation attachments insert own" on public.consultation_attachments
  for insert to authenticated with check (
    owner_id = (select auth.uid()) and payment_id is null and message_id is null and plan_request_id is null
    and exists (select 1 from storage.objects o
                 where o.bucket_id = 'consultation-attachments' and o.name = storage_path));

-- 085 + tệp của yêu cầu dùng lượt: người của phiên mà yêu cầu đã thành (dược sĩ chỉ đọc được sau khi nhận).
create or replace function private.consultation_attachment_readable(p_path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.consultation_attachments a
      left join public.payments p on p.id = a.payment_id
      left join public.consultation_sessions ps on ps.id = p.session_id
      left join public.consultation_bookings pb on pb.id = p.booking_id
      left join public.chat_messages m on m.id = a.message_id
      left join public.consultation_sessions ms on ms.id = m.session_id
      left join public.plan_call_requests r on r.id = a.plan_request_id
      left join public.consultation_sessions rs on rs.id = r.session_id
     where a.storage_path = p_path
       and (a.owner_id = auth.uid()
            or auth.uid() in (ps.patient_id, ps.pharmacist_id)
            or auth.uid() in (pb.patient_id, pb.pharmacist_id)
            or auth.uid() in (ms.patient_id, ms.pharmacist_id)
            or auth.uid() in (rs.patient_id, rs.pharmacist_id)));
$$;
revoke all on function private.consultation_attachment_readable(text) from public, anon;
grant execute on function private.consultation_attachment_readable(text) to authenticated;

-- 085 + phiên tạo từ yêu cầu dùng lượt.
create or replace function public.consultation_note_attachments(p_session uuid default null, p_booking uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_pay uuid;
  v_req uuid;
begin
  if p_booking is not null then
    select p.id into v_pay from public.consultation_bookings b
      join public.payments p on p.booking_id = b.id
     where b.id = p_booking and v_uid in (b.patient_id, b.pharmacist_id);
  elsif p_session is not null then
    select coalesce(
             (select p.id from public.payments p where p.session_id = s.id and p.purpose = 'CONSULTATION'),
             (select p.id from public.consultation_bookings b join public.payments p on p.booking_id = b.id
               where b.session_id = s.id)),
           (select r.id from public.plan_call_requests r where r.session_id = s.id)
      into v_pay, v_req
      from public.consultation_sessions s
     where s.id = p_session and v_uid in (s.patient_id, s.pharmacist_id);
  end if;
  if v_pay is null and v_req is null then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(private.consultation_attachment_dto(a) order by a.created_at, a.id)
                     from public.consultation_attachments a
                    where (v_pay is not null and a.payment_id = v_pay)
                       or (v_req is not null and a.plan_request_id = v_req)), '[]'::jsonb);
end;
$$;
revoke all on function public.consultation_note_attachments(uuid, uuid) from public, anon;
grant execute on function public.consultation_note_attachments(uuid, uuid) to authenticated;

-- 106 + topic / requestNote.
create or replace function private.plan_request_dto(r public.plan_call_requests, p_now timestamptz)
returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', r.id, 'status', private.plan_request_status(r, p_now),
    'createdAt', r.created_at, 'expiresAt', r.expires_at, 'sessionId', r.session_id,
    'remainingSeconds', greatest(0, floor(extract(epoch from (r.expires_at - p_now))))::integer,
    'closeReason', r.close_reason, 'pharmacistId', r.pharmacist_id,
    'topic', r.topic, 'requestNote', r.request_note,
    'serverNow', p_now);
$$;
revoke all on function private.plan_request_dto(public.plan_call_requests, timestamptz) from public, anon, authenticated;

-- 106 + chủ đề, ghi chú, tệp. Yêu cầu đang chờ được trả lại nguyên (bỏ qua chủ đề / tệp mới).
drop function if exists public.plan_call_create(uuid, uuid);
create or replace function public.plan_call_create(p_actor uuid, p_pharmacist uuid default null,
                                                   p_topic text default null, p_note text default null,
                                                   p_attachments uuid[] default null)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_now   timestamptz := now();
  r       public.plan_call_requests%rowtype;
  v_src   jsonb;
  v_topic text := nullif(btrim(coalesce(p_topic, '')), '');
  v_note  text := nullif(btrim(coalesce(p_note, '')), '');
  v_ids   uuid[] := array(select distinct x from unnest(coalesce(p_attachments, '{}')) x where x is not null);
  v_ok    integer;
begin
  if p_actor is null then
    raise exception 'forbidden: not signed in';
  end if;
  perform 1 from public.users where id = p_actor and deleted_at is null for update;
  if not found then
    raise exception 'forbidden: not signed in';
  end if;
  if char_length(v_topic) > 200 then raise exception 'invalid: topic must be 1 to 200 characters'; end if;
  if char_length(v_note) > 2000 then raise exception 'invalid: note must be at most 2000 characters'; end if;
  if cardinality(v_ids) > 5 then raise exception 'invalid: at most 5 attachments'; end if;
  update public.plan_call_requests set status = 'EXPIRED', closed_at = expires_at, close_reason = 'TIMEOUT'
   where patient_id = p_actor and status = 'OPEN' and expires_at <= v_now;
  select * into r from public.plan_call_requests where patient_id = p_actor and status = 'OPEN';
  if found then
    return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', true, 'pharmacistTokens', '[]'::jsonb);
  end if;
  if p_pharmacist is not null and (p_pharmacist = p_actor or not private.plan_pharmacist_ok(p_pharmacist, true)) then
    raise exception 'conflict: pharmacist not on duty';
  end if;
  v_src := public.consultation_call_source(p_actor);
  if v_src ->> 'source' = 'NONE' then
    raise exception 'conflict: no plan calls left';
  end if;
  -- Tệp của chính mình, chưa gắn vào tin nhắn hay thanh toán đã thành yêu cầu; được chuyển từ yêu cầu dùng lượt
  -- cũ chưa thành phiên ("Thử lại" gửi lại cùng tệp) hoặc từ thanh toán chưa thành yêu cầu.
  if cardinality(v_ids) > 0 then
    select count(*) into v_ok from public.consultation_attachments a
     where a.id = any(v_ids) and a.owner_id = p_actor and a.message_id is null
       and (a.payment_id is null or exists (select 1 from public.payments op
                                             where op.id = a.payment_id and op.patient_id = p_actor
                                               and op.session_id is null and op.booking_id is null
                                               and op.status in ('PENDING', 'FAILED', 'CANCELLED')))
       and (a.plan_request_id is null or exists (select 1 from public.plan_call_requests o
                                                  where o.id = a.plan_request_id and o.patient_id = p_actor
                                                    and o.session_id is null and o.status <> 'OPEN'));
    if v_ok <> cardinality(v_ids) then raise exception 'invalid: unknown or already used attachment'; end if;
  end if;
  insert into public.plan_call_requests (patient_id, pharmacist_id, created_at, expires_at, topic, request_note)
  values (p_actor, p_pharmacist, v_now, v_now + interval '3 minutes', v_topic, v_note) returning * into r;
  if cardinality(v_ids) > 0 then
    update public.consultation_attachments set plan_request_id = r.id, payment_id = null where id = any(v_ids);
  end if;
  return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', false,
    'source', v_src ->> 'source', 'callMinutes', v_src -> 'maxCallMinutes',
    'pharmacistTokens', coalesce((select jsonb_agg(distinct t)
        from public.pharmacist_profiles p
        cross join lateral jsonb_array_elements_text(private.user_push_tokens(p.user_id)) t
       where p.on_duty is true and p.user_id <> p_actor and private.plan_pharmacist_ok(p.user_id, true)
         and (p_pharmacist is null or p.user_id = p_pharmacist)), '[]'::jsonb));
end;
$$;

-- 106 + chủ đề, ghi chú và số tệp trên thẻ p15 (tệp chỉ mở được sau khi nhận).
create or replace function public.plan_call_pending(p_actor uuid, p_limit integer default 50)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_now timestamptz := now();
begin
  if not private.plan_pharmacist_ok(p_actor, false) then
    raise exception 'forbidden: approved non-suspended pharmacist required';
  end if;
  return jsonb_build_object('serverNow', v_now, 'items', coalesce((
    select jsonb_agg(private.plan_request_dto(r, v_now) || jsonb_build_object(
             'patientName', u.full_name, 'patientAvatarUrl', u.avatar_url, 'direct', r.pharmacist_id is not null,
             'attachmentCount', (select count(*) from public.consultation_attachments a where a.plan_request_id = r.id),
             'waitingSeconds', greatest(0, floor(extract(epoch from (v_now - r.created_at))))::integer)
           order by r.created_at, r.id)
      from (select * from public.plan_call_requests r
             where r.status = 'OPEN' and r.expires_at > v_now and r.patient_id <> p_actor
               and (r.pharmacist_id is null or r.pharmacist_id = p_actor)
               and not exists (select 1 from public.plan_call_request_rejections j
                                where j.request_id = r.id and j.pharmacist_id = p_actor)
             order by r.created_at, r.id
             limit least(greatest(coalesce(p_limit, 50), 1), 100)) r
      join public.users u on u.id = r.patient_id), '[]'::jsonb));
end;
$$;

-- 106 + phiên nhận chủ đề và ghi chú của yêu cầu.
create or replace function public.plan_call_accept(p_actor uuid, p_request uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_now     timestamptz := now();
  r         public.plan_call_requests%rowtype;
  v_session uuid;
  v_quota   jsonb;
begin
  if not private.plan_pharmacist_ok(p_actor, false) then
    raise exception 'forbidden: approved non-suspended pharmacist required';
  end if;
  select * into r from public.plan_call_requests where id = p_request for update;
  if not found then
    raise exception 'not found: request';
  end if;
  if r.status = 'ACCEPTED' then
    raise exception 'conflict: already taken';
  end if;
  if private.plan_request_status(r, v_now) <> 'OPEN' then
    raise exception 'conflict: request no longer available';
  end if;
  if r.patient_id = p_actor then
    raise exception 'forbidden: cannot accept your own request';
  end if;
  if (r.pharmacist_id is not null and r.pharmacist_id <> p_actor)
     or exists (select 1 from public.plan_call_request_rejections where request_id = r.id and pharmacist_id = p_actor) then
    raise exception 'conflict: request no longer available';
  end if;
  if not private.plan_pharmacist_ok(p_actor, true) then
    raise exception 'conflict: on duty required to accept';
  end if;

  begin
    insert into public.consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at, topic, request_note)
    values (r.patient_id, p_actor, 'ACTIVE', v_now, v_now, r.topic, r.request_note) returning id into v_session;
    v_quota := public.quota_reserve(r.patient_id, v_session, 1::smallint);
  exception when others then
    if sqlerrm like 'no quota left%' or sqlerrm like 'member not allowed%'
       or sqlerrm like 'conflict: no quota left%' or sqlerrm like 'forbidden: member not allowed%' then
      update public.plan_call_requests set status = 'CANCELLED', closed_at = v_now, close_reason = 'NO_QUOTA'
       where id = r.id;
      return jsonb_build_object('accepted', false, 'reason', 'NO_QUOTA', 'request', private.plan_request_dto(
        (select x from public.plan_call_requests x where x.id = r.id), v_now));
    end if;
    raise;
  end;
  update public.plan_call_requests set status = 'ACCEPTED', accepted_by = p_actor, session_id = v_session,
         closed_at = v_now, close_reason = 'ACCEPTED'
   where id = r.id returning * into r;
  return jsonb_build_object('accepted', true, 'sessionId', v_session, 'request', private.plan_request_dto(r, v_now),
    'source', v_quota ->> 'source', 'callMinutes', v_quota -> 'callMinutes',
    'patientTokens', private.user_push_tokens(r.patient_id));
end;
$$;

do $$
declare f text;
begin
  foreach f in array array['plan_call_create(uuid, uuid, text, text, uuid[])', 'plan_call_pending(uuid, integer)',
                           'plan_call_accept(uuid, uuid)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
commit;

-- Kiểm (SQL editor):
--   select pg_get_function_identity_arguments(oid) from pg_proc where proname = 'plan_call_create';
--     → một dòng: p_actor uuid, p_pharmacist uuid, p_topic text, p_note text, p_attachments uuid[]
--   select column_name from information_schema.columns
--    where table_name in ('plan_call_requests', 'consultation_attachments')
--      and column_name in ('topic', 'request_note', 'plan_request_id');                     → 3 dòng
--   select public.consultation_call_source('<id test.gold1>') ->> 'trialEligible';          → false
--   select public.consultation_call_source('<id test.free>') ->> 'trialEligible';           → true
