-- 103_plan_quick_match.sql — DFOI-376: ghép nhanh bằng lượt (gói hoặc gọi thử), bỏ ba cờ chỉ của gói Vàng.
--
-- Ghép nhanh chỉ TẠO PHIÊN: bệnh nhân gửi yêu cầu, mọi dược sĩ đang trong ca thấy cùng lúc, người bấm Nhận
-- đầu tiên thành dược sĩ của phiên. Sau đó là phiên tư vấn bình thường (chat, gọi bằng nút gọi sẵn có) với
-- call_source/call_minutes của 098; 099 lo đếm, tự kết thúc (rảnh 2 phút) và trả tiền dược sĩ.
--
--  * plan_call_requests: yêu cầu chờ (OPEN) tối đa 3 phút. Hết hạn suy ra ngay khi đọc (OPEN và expires_at đã qua
--    = EXPIRED), cron 'plan-calls' (claim_plan_call_timeouts) chỉ dọn cho gọn. Một yêu cầu OPEN mỗi bệnh nhân.
--  * Nhận đầu tiên thắng: plan_call_accept khoá hàng yêu cầu (for update) rồi mới tạo phiên ACTIVE + quota_reserve
--    trong cùng giao dịch; người bấm sau chờ khoá rồi thấy ACCEPTED → 'conflict: already taken'.
--  * Từ chối chỉ ẩn yêu cầu với dược sĩ đó (plan_call_request_rejections). Từ chối, hết hạn, huỷ không chạm sổ lượt.
--  * Thứ tự nguồn: TRIAL → gói của chính mình → túi của chủ nhóm (nếu được phép) → NONE. quota_owner trước đây chọn
--    túi của mình HOẶC của chủ nhóm, không lùi; giờ túi của mình hết thì lùi sang túi chủ nhóm (AC11).
--    Lượt từ gói của chính mình vẫn ghi source 'GROUP' / call_source 'GROUP_QUOTA' như 098 (099 không đổi).
--  * Thứ tự khoá mới (để không bao giờ khoá ngược nhau): người dùng trước, rồi chủ túi.
--  * Bỏ subscription_packages.priority_matching / can_choose_pharmacist / session_summary SAU KHI
--    consultation_call_source thôi đọc chúng (bỏ trước là hàm trên live hỏng).
--  * Lịch sử (084) thêm phiên dùng lượt của bệnh nhân: planCall = true, units, không giá ("Trừ 1 lượt").
--
-- Chạy sau 098, 099, 084 và 091 (private.user_push_tokens). Chạy lại được. Chạy rồi deploy BE có
-- /api/v1/consultations/plan-calls, rồi cài bản app. Kiểm: scripts/payments/test103.mjs.

begin;

-- ---------------------------------------------------------------- bảng
create table if not exists public.plan_call_requests (
  id          uuid primary key default gen_random_uuid(),
  patient_id  uuid not null references public.users(id) on delete cascade,
  status      text not null default 'OPEN' check (status in ('OPEN', 'ACCEPTED', 'CANCELLED', 'EXPIRED')),
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null default now() + interval '3 minutes',
  accepted_by uuid references public.users(id) on delete set null,
  session_id  uuid references public.consultation_sessions(id) on delete set null,
  closed_at   timestamptz,
  close_reason text,
  constraint plan_call_requests_accepted check (status <> 'ACCEPTED' or (accepted_by is not null and session_id is not null))
);
create unique index if not exists plan_call_requests_one_open on public.plan_call_requests (patient_id) where status = 'OPEN';
create index if not exists plan_call_requests_fifo on public.plan_call_requests (created_at, id) where status = 'OPEN';
alter table public.plan_call_requests enable row level security; -- 0 policy cố ý: chỉ qua hàm service_role
revoke all on public.plan_call_requests from public, anon, authenticated;

create table if not exists public.plan_call_request_rejections (
  request_id    uuid not null references public.plan_call_requests(id) on delete cascade,
  pharmacist_id uuid not null references public.users(id) on delete cascade,
  created_at    timestamptz not null default now(),
  primary key (request_id, pharmacist_id)
);
alter table public.plan_call_request_rejections enable row level security; -- 0 policy cố ý
revoke all on public.plan_call_request_rejections from public, anon, authenticated;

-- ---------------------------------------------------------------- chủ túi: của mình, hết thì của chủ nhóm
create or replace function private.quota_owner(p_user uuid)
returns uuid
language sql stable security definer set search_path = '' as $$
  select case
    when exists (select 1 from public.family_groups g where g.host_id = p_user) then p_user
    -- Thành viên tự mua gói có lượt gọi: dùng túi của mình khi còn lượt; hết thì lùi sang chủ nhóm (dưới).
    -- Gọi quota_grant_cycle(p_user) trước để chu kỳ mới của gói mình đã được cấp.
    when exists (select 1 from private.quota_pots(p_user, 'GROUP', now()) p where p.remaining > 0) then p_user
    else coalesce((
      select g.host_id from public.family_relationships fr
        join public.family_groups g on g.id = fr.group_id
       where fr.patient_id = p_user and fr.caregiver_id = g.host_id
         and not coalesce(fr.leave_requested, false)
         and private.member_active(fr.caregiver_id, fr.patient_id)
       order by fr.created_at, fr.id
       limit 1), p_user)
  end;
$$;
revoke all on function private.quota_owner(uuid) from public, anon, authenticated;

-- 098 không còn priorityMatching / canChoosePharmacist; thêm ownRemaining (túi gói của chính mình).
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
  v_pkg     public.subscription_packages%rowtype;
  v_free    public.subscription_packages%rowtype;
  v_source  text;
  v_pot     uuid;
begin
  if p_user is null then
    raise exception 'forbidden: not signed in';
  end if;
  perform private.quota_grant_cycle(p_user, now());   -- chu kỳ gói của mình + vết EXPIRE lượt thử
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
  select grant_id into v_pot from private.quota_pots(v_owner, 'GROUP', now()) where remaining > 0 limit 1;
  select * into v_pkg from public.subscription_packages
   where code = coalesce(private.quota_pot_package(v_pot), public.active_package(v_owner));
  select * into v_free from public.subscription_packages where code = 'FREE';
  v_source := case when v_trial > 0 then 'TRIAL' when v_group > 0 and v_allowed then 'GROUP_QUOTA' else 'NONE' end;
  return jsonb_build_object(
    'source', v_source,
    'trialRemaining', v_trial, 'trialExpiresAt', v_trial_end,
    'groupRemaining', v_group, 'groupCycleEndsAt', v_group_end, 'ownRemaining', v_own,
    'memberAllowed', v_allowed, 'ownerId', v_owner, 'package', v_pkg.code,
    'maxCallMinutes', case v_source when 'TRIAL' then v_free.max_call_minutes else v_pkg.max_call_minutes end);
end;
$$;
revoke execute on function public.consultation_call_source(uuid) from public, anon, authenticated;
grant  execute on function public.consultation_call_source(uuid) to service_role;

-- 098 với thứ tự khoá người dùng → chủ túi, và cấp chu kỳ của chính mình trước khi chọn chủ túi.
create or replace function public.quota_reserve(p_user uuid, p_session uuid, p_unit smallint default 1)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_owner   uuid;
  v_source  text;
  v_first   public.call_quota_ledger%rowtype;
  v_pot     uuid;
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

  -- Khoá theo thứ tự cố định: người dùng rồi chủ túi. Hai thành viên cùng trừ một túi xếp hàng ở khoá chủ túi.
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

-- Ba cờ của gói Vàng: hai gói trả phí giờ chỉ khác hạn mức. Bỏ SAU khi consultation_call_source thôi đọc.
alter table public.subscription_packages
  drop column if exists priority_matching,
  drop column if exists can_choose_pharmacist,
  drop column if exists session_summary;

-- ---------------------------------------------------------------- yêu cầu ghép nhanh
create or replace function private.plan_request_status(r public.plan_call_requests, p_now timestamptz)
returns text
language sql immutable set search_path = '' as $$
  select case when r.status = 'OPEN' and r.expires_at <= p_now then 'EXPIRED' else r.status end;
$$;

create or replace function private.plan_request_dto(r public.plan_call_requests, p_now timestamptz)
returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', r.id, 'status', private.plan_request_status(r, p_now),
    'createdAt', r.created_at, 'expiresAt', r.expires_at, 'sessionId', r.session_id,
    'remainingSeconds', greatest(0, floor(extract(epoch from (r.expires_at - p_now))))::integer,
    'serverNow', p_now);
$$;

-- Dược sĩ đã duyệt, không tạm ngưng (như 064); p_on_duty: phải đang trong ca.
create or replace function private.plan_pharmacist_ok(p_actor uuid, p_on_duty boolean)
returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.pharmacist_profiles p
                   join public.users u on u.id = p.user_id
                   join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
                  where p.user_id = p_actor and u.role = 'PHARMACIST' and u.deleted_at is null
                    and a.status = 'APPROVED' and p.suspended is not true
                    and (not p_on_duty or p.on_duty is true));
$$;

-- Bệnh nhân gửi yêu cầu. Đã có yêu cầu đang chờ thì trả lại đúng yêu cầu đó (existing = true), không tạo thêm.
-- Trả kèm pharmacistTokens: máy của mọi dược sĩ đang trong ca (trừ chính bệnh nhân) để BE push PLAN_CALL_REQUEST.
create or replace function public.plan_call_create(p_actor uuid)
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
  v_src := public.consultation_call_source(p_actor);
  if v_src ->> 'source' = 'NONE' then
    raise exception 'conflict: no plan calls left';
  end if;
  insert into public.plan_call_requests (patient_id, created_at, expires_at)
  values (p_actor, v_now, v_now + interval '3 minutes') returning * into r;
  return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', false,
    'source', v_src ->> 'source', 'callMinutes', v_src -> 'maxCallMinutes',
    'pharmacistTokens', coalesce((select jsonb_agg(distinct t)
        from public.pharmacist_profiles p
        cross join lateral jsonb_array_elements_text(private.user_push_tokens(p.user_id)) t
       where p.on_duty is true and p.user_id <> p_actor and private.plan_pharmacist_ok(p.user_id, true)), '[]'::jsonb));
end;
$$;

create or replace function public.plan_call_detail(p_actor uuid, p_request uuid)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  r public.plan_call_requests%rowtype;
begin
  select * into r from public.plan_call_requests where id = p_request and patient_id = p_actor;
  if not found then
    raise exception 'not found: request';
  end if;
  return private.plan_request_dto(r, now());
end;
$$;

-- Huỷ khi đang chờ. Đã có người nhận / đã hết hạn / đã huỷ: trả trạng thái hiện tại, không lỗi (bấm lại vô hại).
create or replace function public.plan_call_cancel(p_actor uuid, p_request uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_now timestamptz := now();
  r     public.plan_call_requests%rowtype;
begin
  select * into r from public.plan_call_requests where id = p_request and patient_id = p_actor for update;
  if not found then
    raise exception 'not found: request';
  end if;
  if private.plan_request_status(r, v_now) = 'OPEN' then
    update public.plan_call_requests set status = 'CANCELLED', closed_at = v_now, close_reason = 'PATIENT'
     where id = r.id returning * into r;
  elsif r.status = 'OPEN' then
    update public.plan_call_requests set status = 'EXPIRED', closed_at = r.expires_at, close_reason = 'TIMEOUT'
     where id = r.id returning * into r;
  end if;
  return private.plan_request_dto(r, v_now);
end;
$$;

-- Hộp yêu cầu của dược sĩ: cũ nhất trước với mọi gói (FIFO), bỏ yêu cầu đã từ chối, đã hết hạn, của chính mình.
-- Ngoài ca vẫn xem được (như p15), chỉ nhận là cần trong ca.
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
             'patientName', u.full_name, 'patientAvatarUrl', u.avatar_url,
             'waitingSeconds', greatest(0, floor(extract(epoch from (v_now - r.created_at))))::integer)
           order by r.created_at, r.id)
      from (select * from public.plan_call_requests r
             where r.status = 'OPEN' and r.expires_at > v_now and r.patient_id <> p_actor
               and not exists (select 1 from public.plan_call_request_rejections j
                                where j.request_id = r.id and j.pharmacist_id = p_actor)
             order by r.created_at, r.id
             limit least(greatest(coalesce(p_limit, 50), 1), 100)) r
      join public.users u on u.id = r.patient_id), '[]'::jsonb));
end;
$$;

-- Nhận: khoá hàng yêu cầu, rồi tạo phiên ACTIVE (như 068 'join': không qua PENDING) và trừ lượt trong cùng giao dịch.
-- quota_reserve từ chối (vừa hết lượt / chủ nhóm tắt quyền) → yêu cầu đóng CANCELLED 'NO_QUOTA', phiên không tạo.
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
  if exists (select 1 from public.plan_call_request_rejections where request_id = r.id and pharmacist_id = p_actor) then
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
    -- Khối này là một savepoint: phiên vừa tạo và mọi dòng sổ đã bị huỷ cùng lỗi. Hết lượt / bị tắt quyền:
    -- đóng yêu cầu (bệnh nhân thấy CANCELLED), dược sĩ nhận accepted = false. Lỗi khác: ném lại.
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

-- Từ chối: chỉ ẩn với dược sĩ này. Yêu cầu đã đóng: vô hại.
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
  return jsonb_build_object('id', p_request, 'rejected', true);
end;
$$;

-- ---------------------------------------------------------------- cron 'plan-calls': 099 + dọn yêu cầu hết hạn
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
begin
  -- 0. (103) Yêu cầu ghép nhanh quá 3 phút. Đọc đã coi là hết hạn rồi; đây chỉ ghi lại cho gọn.
  update public.plan_call_requests set status = 'EXPIRED', closed_at = expires_at, close_reason = 'TIMEOUT'
   where status = 'OPEN' and expires_at <= p_now;
  get diagnostics v_expired = row_count;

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
  return jsonb_build_object('endedCalls', v_calls, 'endedSessions', v_sessions, 'expiredRequests', v_expired);
end;
$$;

-- ---------------------------------------------------------------- lịch sử (084) + phiên dùng lượt
-- Một thẻ phiên dùng lượt của bệnh nhân: không giá, units = số lượt còn bị trừ (1, 2 khi gia hạn).
-- paidAt = lúc nhận (khoá sắp xếp / con trỏ chung với thẻ thanh toán).
create or replace function private.plan_history_item(p_session uuid)
returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'planCall', true, 'paymentId', null, 'paidAt', s.accepted_at, 'callSource', s.call_source,
    'units', private.plan_units(s.id), 'callMinutes', s.call_minutes,
    'counterpart', jsonb_build_object('id', u.id, 'name', u.full_name, 'avatarUrl', u.avatar_url),
    'feeVnd', null, 'amountPaidVnd', null, 'channels', '[]'::jsonb,
    'startedAt', s.accepted_at, 'endedAt', s.ended_at,
    'durationSeconds', case when s.ended_at is not null then extract(epoch from s.ended_at - s.accepted_at)::integer end,
    'sessionId', s.id, 'bookingId', null, 'sessionStatus', s.status, 'bookingStatus', null,
    'moneyStatus', 'PLAN')
  from public.consultation_sessions s
  left join public.users u on u.id = s.pharmacist_id
  where s.id = p_session;
$$;
revoke all on function private.plan_history_item(uuid) from public, anon, authenticated;

create or replace function public.consultation_history(p_role text, p_filter text default 'ALL', p_month date default null,
                                                       p_before timestamptz default null, p_limit integer default 20)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  v_uid   uuid := auth.uid();
  v_n     integer := least(greatest(coalesce(p_limit, 20), 1), 50);
  v_from  timestamptz := date_trunc('month', p_month)::timestamp at time zone 'Asia/Ho_Chi_Minh';
  v_items jsonb;
begin
  if p_role is null or p_role not in ('PATIENT', 'PHARMACIST') then
    raise exception 'invalid: role';
  end if;
  if coalesce(p_filter, 'ALL') not in ('ALL', 'COMPLETED', 'REFUNDED') then
    raise exception 'invalid: filter';
  end if;
  select coalesce(jsonb_agg(case when x.kind = 'P' then private.history_item(x.id, p_role)
                                 else private.plan_history_item(x.id) end
                            order by x.ts desc, x.id desc), '[]'::jsonb)
    into v_items
    from (
      (select 'P' kind, p.id, p.paid_at as ts
         from public.payments p
        where p.purpose = 'CONSULTATION' and p.paid_at is not null
          and p.status in ('PAID', 'SETTLED', 'REFUND_PENDING', 'REFUNDED')
          and case p_role
                when 'PATIENT' then p.patient_id = v_uid
                -- Dược sĩ chỉ thấy thanh toán đã thành phiên / lịch hẹn của mình.
                else p.pharmacist_id = v_uid and (p.session_id is not null or p.booking_id is not null) end
          and case coalesce(p_filter, 'ALL')
                when 'COMPLETED' then p.status = 'SETTLED'
                when 'REFUNDED' then p.status in ('REFUND_PENDING', 'REFUNDED')
                else true end
          and (p_month is null or (p.paid_at >= v_from and p.paid_at < v_from + interval '1 month'))
          and (p_before is null or p.paid_at < p_before)
        order by p.paid_at desc, p.id desc
        limit v_n)
      union all
      -- (103) Phiên dùng lượt của bệnh nhân còn bị trừ lượt (lượt đã trả lại — dưới 60 giây — thì không hiện).
      (select 'S' kind, s.id, s.accepted_at as ts
         from public.consultation_sessions s
        where p_role = 'PATIENT' and s.patient_id = v_uid and s.call_source is not null and s.accepted_at is not null
          and coalesce(p_filter, 'ALL') <> 'REFUNDED'
          and (coalesce(p_filter, 'ALL') <> 'COMPLETED' or s.status = 'COMPLETED')
          and private.plan_units(s.id) > 0
          and (p_month is null or (s.accepted_at >= v_from and s.accepted_at < v_from + interval '1 month'))
          and (p_before is null or s.accepted_at < p_before)
        order by s.accepted_at desc, s.id desc
        limit v_n)
      order by ts desc, id desc
      limit v_n) x;
  return jsonb_build_object('items', v_items,
    'nextBefore', case when jsonb_array_length(v_items) = v_n then v_items -> (v_n - 1) -> 'paidAt' end);
end;
$fn$;
revoke all on function public.consultation_history(text, text, date, timestamptz, integer) from public, anon;
grant execute on function public.consultation_history(text, text, date, timestamptz, integer) to authenticated;

-- ---------------------------------------------------------------- quyền
do $$
declare f text;
begin
  foreach f in array array['plan_call_create(uuid)', 'plan_call_detail(uuid, uuid)', 'plan_call_cancel(uuid, uuid)',
                           'plan_call_pending(uuid, integer)', 'plan_call_accept(uuid, uuid)',
                           'plan_call_reject(uuid, uuid)', 'claim_plan_call_timeouts(timestamptz)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;
revoke all on function private.plan_request_status(public.plan_call_requests, timestamptz) from public, anon, authenticated;
revoke all on function private.plan_request_dto(public.plan_call_requests, timestamptz) from public, anon, authenticated;
revoke all on function private.plan_pharmacist_ok(uuid, boolean) from public, anon, authenticated;

notify pgrst, 'reload schema';
commit;

-- Kiểm (SQL editor):
--   select count(*) from information_schema.columns where table_name = 'subscription_packages'
--     and column_name in ('priority_matching', 'can_choose_pharmacist', 'session_summary');          → 0
--   select public.consultation_call_source('<user id>') ? 'priorityMatching';                          → false
--   select relrowsecurity from pg_class where relname in ('plan_call_requests', 'plan_call_request_rejections'); → true, true
--   select public.claim_plan_call_timeouts() -> 'expiredRequests';                                     → 0 khi không có gì
