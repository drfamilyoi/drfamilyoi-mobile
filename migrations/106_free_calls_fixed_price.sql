-- 106_free_calls_fixed_price.sql — lượt gọi trước tiền, giá tư vấn cố định 50.000₫ (Khoa, 09/11/2026).
--
-- Lỗi Huy báo: người còn lượt thử vẫn phải trả tiền khi bấm vào một dược sĩ cụ thể (S31 "Nhắn ngay", "Đặt lịch").
-- Giờ: còn lượt (thử → gói mình → túi chủ nhóm) thì
--  * gọi một dược sĩ cụ thể = yêu cầu ghép nhanh (103) CHỈ gửi dược sĩ đó (plan_call_requests.pharmacist_id);
--    dược sĩ đó từ chối thì đóng ngay, không chờ 3 phút;
--  * đặt lịch = plan_booking_create: tạo lịch (068 'create') + giữ 1 lượt trong sổ 098 (DEDUCT có booking_id,
--    chưa có session_id). Vào phiên: dòng DEDUCT nhận session_id, phiên nhận call_source/call_minutes → 099 lo
--    như mọi phiên dùng lượt. Bị từ chối / hết hạn / huỷ trước khi vào phiên: RETURN.
--  * Hết lượt mới trả tiền, giá cố định platform_settings.consultation_price_vnd (50.000). Phần dược sĩ 70% tính
--    ở bảng lương tháng (101) như cũ. Cột giá theo dược sĩ của 086 giữ nguyên, chỉ không còn được đọc.
--
-- Chạy sau 103. Chạy lại được. Chạy rồi deploy BE có POST /api/v1/bookings mở lại + pharmacistId ở plan-calls,
-- rồi cài bản app. Kiểm: scripts/payments/test106.mjs.

begin;

-- ---------------------------------------------------------------- giá cố định
alter table public.platform_settings
  add column if not exists consultation_price_vnd integer not null default 50000 check (consultation_price_vnd > 0);

create or replace function public.consultation_fees(p_pharmacists uuid[])
returns table(pharmacist_id uuid, tier smallint, multiplier numeric, fee_vnd integer)
language sql stable security definer set search_path = '' as $$
  select p.user_id, null::smallint, null::numeric, (select s.consultation_price_vnd from public.platform_settings s limit 1)
    from public.pharmacist_profiles p
    join public.users u on u.id = p.user_id
    join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
   where p.user_id = any (p_pharmacists)
     and a.status = 'APPROVED' and not p.suspended
     and u.role = 'PHARMACIST' and u.deleted_at is null;
$$;

-- App thôi gửi giá đề xuất: cột NOT NULL của 086 lấy mặc định. (DO: PGlite chưa có 086 vẫn chạy được.)
do $$
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public'
               and table_name = 'pharmacist_applications' and column_name = 'proposed_fee_vnd') then
    alter table public.pharmacist_applications alter column proposed_fee_vnd set default 50000;
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public'
               and table_name = 'pharmacist_profiles' and column_name = 'consultation_fee_vnd') then
    alter table public.pharmacist_profiles alter column consultation_fee_vnd set default 50000;
  end if;
end $$;

create or replace function public.resubmit_pharmacist_application(p_proposed_fee integer default null)
returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
begin
  if v_uid is null or exists (select 1 from public.users u where u.id = v_uid and (u.deleted_at is not null or u.banned_at is not null)) then
    raise exception 'forbidden: account restricted';
  end if;
  select a.id into v_id from public.pharmacist_applications a
   where a.user_id = v_uid and a.status = 'CHANGES_REQUESTED'
   order by a.created_at desc limit 1
   for update;
  if v_id is null then
    raise exception 'not found: Không có hồ sơ nào đang chờ bổ sung';
  end if;
  update public.pharmacist_applications
     set proposed_fee_vnd = coalesce(p_proposed_fee, proposed_fee_vnd), status = 'PENDING',
         rejection_reason = null, reviewed_by = null, reviewed_at = null
   where id = v_id;
  return 'PENDING';
end;
$$;

-- ---------------------------------------------------------------- yêu cầu gửi thẳng một dược sĩ
alter table public.plan_call_requests
  add column if not exists pharmacist_id uuid references public.users(id) on delete cascade;

drop function if exists public.plan_call_create(uuid);
create or replace function public.plan_call_create(p_actor uuid, p_pharmacist uuid default null)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_now timestamptz := now();
  r     public.plan_call_requests%rowtype;
  v_src jsonb;
begin
  if p_actor is null then
    raise exception 'forbidden: not signed in';
  end if;
  perform 1 from public.users where id = p_actor and deleted_at is null for update;
  if not found then
    raise exception 'forbidden: not signed in';
  end if;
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
  insert into public.plan_call_requests (patient_id, pharmacist_id, created_at, expires_at)
  values (p_actor, p_pharmacist, v_now, v_now + interval '3 minutes') returning * into r;
  return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', false,
    'source', v_src ->> 'source', 'callMinutes', v_src -> 'maxCallMinutes',
    'pharmacistTokens', coalesce((select jsonb_agg(distinct t)
        from public.pharmacist_profiles p
        cross join lateral jsonb_array_elements_text(private.user_push_tokens(p.user_id)) t
       where p.on_duty is true and p.user_id <> p_actor and private.plan_pharmacist_ok(p.user_id, true)
         and (p_pharmacist is null or p.user_id = p_pharmacist)), '[]'::jsonb));
end;
$$;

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
    insert into public.consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at)
    values (r.patient_id, p_actor, 'ACTIVE', v_now, v_now) returning id into v_session;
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

create or replace function private.plan_request_dto(r public.plan_call_requests, p_now timestamptz)
returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', r.id, 'status', private.plan_request_status(r, p_now),
    'createdAt', r.created_at, 'expiresAt', r.expires_at, 'sessionId', r.session_id,
    'remainingSeconds', greatest(0, floor(extract(epoch from (r.expires_at - p_now))))::integer,
    'closeReason', r.close_reason, 'pharmacistId', r.pharmacist_id,
    'serverNow', p_now);
$$;
revoke all on function private.plan_request_dto(public.plan_call_requests, timestamptz) from public, anon, authenticated;

-- Từ chối: chỉ ẩn với dược sĩ này; yêu cầu gửi thẳng cho chính dược sĩ này thì đóng luôn (không còn ai nhận được).
create or replace function public.plan_call_reject(p_actor uuid, p_request uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not private.plan_pharmacist_ok(p_actor, false) then
    raise exception 'forbidden: approved non-suspended pharmacist required';
  end if;
  if not exists (select 1 from public.plan_call_requests where id = p_request and patient_id <> p_actor) then
    raise exception 'not found: request';
  end if;
  insert into public.plan_call_request_rejections (request_id, pharmacist_id) values (p_request, p_actor)
  on conflict do nothing;
  update public.plan_call_requests set status = 'CANCELLED', closed_at = now(), close_reason = 'REJECTED'
   where id = p_request and pharmacist_id = p_actor and status = 'OPEN';
  return jsonb_build_object('id', p_request, 'rejected', true);
end;
$$;

-- ---------------------------------------------------------------- lịch hẹn giữ lượt
alter table public.call_quota_ledger
  add column if not exists booking_id uuid references public.consultation_bookings(id);
alter table public.call_quota_ledger drop constraint if exists call_quota_session_unit;
alter table public.call_quota_ledger add constraint call_quota_session_unit check (
  entry_type not in ('DEDUCT', 'RETURN') or ((session_id is not null or booking_id is not null) and unit in (1, 2)));
create unique index if not exists call_quota_one_booking_deduct on public.call_quota_ledger (booking_id)
  where entry_type = 'DEDUCT' and booking_id is not null;
create unique index if not exists call_quota_one_booking_return on public.call_quota_ledger (booking_id)
  where entry_type = 'RETURN' and session_id is null and booking_id is not null;

-- Trừ 1 lượt cho một lịch hẹn (thứ tự nguồn và thứ tự khoá như quota_reserve của 103).
create or replace function private.quota_hold_booking(p_user uuid, p_booking uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_owner  uuid;
  v_source text;
  v_pot    uuid;
  v_left   integer;
begin
  perform 1 from public.users where id = p_user for update;
  perform private.quota_grant_cycle(p_user, now());
  v_owner := private.quota_owner(p_user);
  if v_owner <> p_user then
    perform 1 from public.users where id = v_owner for update;
    perform private.quota_grant_cycle(v_owner, now());
  end if;
  select grant_id into v_pot from private.quota_pots(p_user, 'TRIAL', now()) where remaining > 0 limit 1;
  if v_pot is not null then
    v_source := 'TRIAL';
    v_owner := p_user;
  else
    if v_owner <> p_user and not private.quota_member_allowed(v_owner, p_user) then
      raise exception 'forbidden: member not allowed';
    end if;
    select grant_id into v_pot from private.quota_pots(v_owner, 'GROUP', now()) where remaining > 0 limit 1;
    v_source := 'GROUP';
  end if;
  if v_pot is null then
    raise exception 'conflict: no quota left';
  end if;
  insert into public.call_quota_ledger (owner_id, source, entry_type, amount, grant_id, booking_id, member_id, unit, reason)
  values (v_owner, v_source, 'DEDUCT', -1, v_pot, p_booking, p_user, 1, 'BOOKING');
  select coalesce(sum(remaining), 0) into v_left from private.quota_pots(v_owner, v_source, now());
  return jsonb_build_object('source', case v_source when 'TRIAL' then 'TRIAL' else 'GROUP_QUOTA' end, 'remaining', v_left);
end;
$$;
revoke all on function private.quota_hold_booking(uuid, uuid) from public, anon, authenticated;

-- BE: POST /api/v1/bookings. Cùng dạng trả về với consultation_booking_api. Hết lượt: 403/4002 (trả phí qua checkout),
-- lịch không được tạo (khối con huỷ cả lịch lẫn dòng sổ).
create or replace function public.plan_booking_create(p_actor uuid, p_arguments jsonb)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_res jsonb;
begin
  if public.consultation_call_source(p_actor) ->> 'source' = 'NONE' then
    return jsonb_build_object('code',4002,'httpStatus',403,'message','payment required');
  end if;
  begin
    v_res := public.consultation_booking_api('create', p_actor, p_arguments);
    if (v_res ->> 'code')::integer <> 0 then
      return v_res;
    end if;
    v_res := jsonb_set(v_res, '{data,quota}',
      private.quota_hold_booking(p_actor, (v_res #>> '{data,booking,id}')::uuid));
  exception when others then
    if sqlerrm like 'conflict: no quota left%' or sqlerrm like 'forbidden: member not allowed%' then
      return jsonb_build_object('code',4002,'httpStatus',403,'message','payment required');
    end if;
    raise;
  end;
  return v_res;
end;
$$;
revoke execute on function public.plan_booking_create(uuid, jsonb) from public, anon, authenticated;
grant  execute on function public.plan_booking_create(uuid, jsonb) to service_role;

create or replace function private.bookings_quota()
returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_d public.call_quota_ledger%rowtype;
begin
  select * into v_d from public.call_quota_ledger where booking_id = new.id and entry_type = 'DEDUCT';
  if not found then
    return null;
  end if;
  if old.session_id is null and new.session_id is not null and v_d.session_id is null then
    -- ponytail: chỗ duy nhất sửa một dòng sổ — lượt giữ của lịch thành lượt 1 của phiên để 099 quyết toán.
    update public.call_quota_ledger set session_id = new.session_id where id = v_d.id;
    update public.consultation_sessions
       set call_source = case v_d.source when 'TRIAL' then 'TRIAL' else 'GROUP_QUOTA' end,
           call_minutes = (select case v_d.source when 'TRIAL' then f.max_call_minutes else k.max_call_minutes end
                             from public.subscription_packages f, public.subscription_packages k
                            where f.code = 'FREE'
                              and k.code = coalesce(private.quota_pot_package(v_d.grant_id), public.active_package(v_d.owner_id)))
     where id = new.session_id;
  elsif old.status is distinct from new.status and new.session_id is null and v_d.session_id is null
        and new.status in ('REJECTED', 'EXPIRED', 'CANCELLED') then
    insert into public.call_quota_ledger (owner_id, source, entry_type, amount, grant_id, booking_id, member_id, unit, reason)
    values (v_d.owner_id, v_d.source, 'RETURN', 1, v_d.grant_id, new.id, v_d.member_id, 1, 'BOOKING_' || new.status)
    on conflict do nothing;
  end if;
  return null;
end;
$$;
drop trigger if exists consultation_bookings_quota on public.consultation_bookings;
create trigger consultation_bookings_quota after update of status, session_id on public.consultation_bookings
  for each row execute function private.bookings_quota();

-- 103 với hai chỗ đổi: (1) phiên từ lịch hẹn chưa có cuộc gọi nào thì giữ mở tới 2 phút trước giờ kết thúc của lịch
-- (vào được từ 5 phút trước giờ hẹn; sau cuộc gọi cuối vẫn là "rảnh 2 phút"); (2) lịch CONFIRMED quá giờ kết thúc mà
-- không ai vào phiên thì trả lượt đã giữ (BOOKING_NO_SHOW), báo 'noShowReturns'.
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
                                 (select b.ends_at - interval '2 minutes' from public.consultation_bookings b where b.session_id = s.id)),
                        s.created_at) < p_now - interval '2 minutes')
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

-- ---------------------------------------------------------------- quyền
do $$
declare f text;
begin
  foreach f in array array['plan_call_create(uuid, uuid)', 'plan_call_pending(uuid, integer)',
                           'plan_call_accept(uuid, uuid)', 'plan_call_reject(uuid, uuid)',
                           'claim_plan_call_timeouts(timestamptz)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;
revoke all on function private.bookings_quota() from public, anon, authenticated;

notify pgrst, 'reload schema';
commit;

-- Kiểm (SQL editor):
--   select consultation_price_vnd from public.platform_settings;                                  → 50000
--   select distinct fee_vnd from public.consultation_fees(array(select user_id from public.pharmacist_profiles)); → 50000
--   select pg_get_function_identity_arguments('public.plan_call_create'::regproc);               → p_actor uuid, p_pharmacist uuid
--   select conname from pg_constraint where conname = 'call_quota_session_unit';                 → 1 dòng
--   select tgname from pg_trigger where tgname = 'consultation_bookings_quota';                  → 1 dòng
