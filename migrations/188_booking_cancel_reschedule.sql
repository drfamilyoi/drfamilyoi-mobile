-- 188 · Huỷ và đổi giờ lịch hẹn (cancel + reschedule). Không thêm giá trị status mới: app cũ đọc status bằng
-- byName, giá trị lạ làm hỏng S51/p46 trên máy cũ — "bỏ lỡ" và "đã đóng" là cờ của DTO.
--  · consultation_bookings.cancelled_by / cancelled_at (lý do huỷ vẫn ở reject_reason, như 073).
--  · consultation_booking_proposals: một đề nghị đổi giờ OPEN mỗi lịch, giữ khung bằng EXCLUDE riêng; hết hạn
--    suy ra lúc đọc (expires_at), được đánh dấu EXPIRED khi có người chạm tới — không cần cron.
--  · booking_free_slots (thân 177) bỏ thêm khung đang được đề nghị; create/checkout/slots đều đọc hàm này.
--  · Tiền / lượt: không có code mới. CANCELLED trước khi có phiên → bookings_money (082) hoàn tiền,
--    bookings_quota (106) trả lượt. Đổi giờ chỉ sửa starts_at/ends_at của cùng hàng: id, giá, lượt giữ,
--    ghi chú, tệp đính kèm giữ nguyên.
--  · consultation_booking_change(op, actor, args) chỉ service_role (BE /api/v1/bookings/{id}/cancel|reschedule…).
-- Chạy sau 177. Chạy lại được. Kiểm: scripts/payments/test188.sql
begin;

alter table public.consultation_bookings
  add column if not exists cancelled_by uuid references public.users (id),
  add column if not exists cancelled_at timestamptz;

create table if not exists public.consultation_booking_proposals (
  id            uuid primary key default gen_random_uuid(),
  booking_id    uuid not null references public.consultation_bookings (id) on delete cascade,
  pharmacist_id uuid not null references public.users (id),
  proposed_by   uuid not null references public.users (id),
  starts_at     timestamptz not null,
  ends_at       timestamptz not null,
  expires_at    timestamptz not null,
  status        text not null default 'OPEN',
  created_at    timestamptz not null default now(),
  decided_at    timestamptz,
  decided_by    uuid references public.users (id),
  constraint consultation_booking_proposals_status
    check (status in ('OPEN','ACCEPTED','DECLINED','WITHDRAWN','EXPIRED','SUPERSEDED')),
  constraint consultation_booking_proposals_range check (ends_at > starts_at),
  -- Hai đề nghị không bao giờ giữ cùng một khung của một dược sĩ.
  constraint consultation_booking_proposals_no_overlap exclude using gist
    (pharmacist_id with =, tstzrange(starts_at, ends_at) with &&) where (status = 'OPEN')
);
create unique index if not exists consultation_booking_proposals_one_open
  on public.consultation_booking_proposals (booking_id) where status = 'OPEN';
-- RLS bật, 0 policy, CỐ Ý: chỉ hàm service_role đọc/ghi (như consultation_bookings).
alter table public.consultation_booking_proposals enable row level security;
revoke all on table public.consultation_booking_proposals from public, anon, authenticated;

-- Lịch rời REQUESTED/CONFIRMED hoặc có phiên (từ chối, hết hạn, huỷ, 073, vào phiên…) → đề nghị đang mở thôi giữ khung.
create or replace function private.booking_proposals_close()
returns trigger
language plpgsql security definer set search_path = '' as $fn$
begin
  update public.consultation_booking_proposals set status = 'SUPERSEDED', decided_at = now()
   where booking_id = new.id and status = 'OPEN';
  return null;
end;
$fn$;
revoke execute on function private.booking_proposals_close() from public, anon, authenticated;
drop trigger if exists consultation_bookings_proposals on public.consultation_bookings;
create trigger consultation_bookings_proposals after update of status, session_id on public.consultation_bookings
  for each row when (old.status is distinct from new.status or old.session_id is distinct from new.session_id)
  execute function private.booking_proposals_close();

-- Checkout có thể đã đọc danh sách khung trống trước khi lịch được dời hoặc giữ cho một đề nghị.
-- Khoá cùng hồ sơ với thao tác đổi giờ rồi kiểm tra lại trước khi ghi giữ chỗ.
create or replace function private.booking_check_slot_hold()
returns trigger
language plpgsql security definer set search_path = '' as $fn$
declare
  v_now timestamptz;
begin
  perform 1 from public.pharmacist_profiles where user_id = new.pharmacist_id for share;
  v_now := clock_timestamp();
  if exists (select 1 from public.consultation_bookings b
               where b.pharmacist_id = new.pharmacist_id and b.status in ('REQUESTED','CONFIRMED')
                 and dfoi_consultation.booking_status(b, v_now) in ('REQUESTED','CONFIRMED')
                 and tstzrange(b.starts_at, b.ends_at) && tstzrange(new.starts_at, new.ends_at))
     or exists (select 1 from public.consultation_booking_proposals p
                 where p.pharmacist_id = new.pharmacist_id and p.status = 'OPEN' and p.expires_at > v_now
                   and tstzrange(p.starts_at, p.ends_at) && tstzrange(new.starts_at, new.ends_at)) then
    raise exclusion_violation using message = 'slot taken';
  end if;
  return new;
end;
$fn$;
revoke execute on function private.booking_check_slot_hold() from public, anon, authenticated;
drop trigger if exists consultation_slot_holds_check_booking on public.consultation_slot_holds;
create trigger consultation_slot_holds_check_booking before insert on public.consultation_slot_holds
  for each row execute function private.booking_check_slot_hold();

-- Đã đóng với cả hai bên: từ chối/hết hạn/huỷ, hoặc đã xác nhận mà hết giờ và không còn phiên đang mở.
create or replace function dfoi_consultation.booking_closed(p public.consultation_bookings, p_now timestamptz)
returns boolean
language sql stable set search_path = '' as $fn$
  select dfoi_consultation.booking_status(p, p_now) in ('REJECTED','EXPIRED','CANCELLED')
      or (p.status = 'CONFIRMED' and p.ends_at <= p_now
          and (p.session_id is null
               or exists (select 1 from public.consultation_sessions s
                           where s.id = p.session_id and s.status <> 'ACTIVE')));
$fn$;

-- Thân live 10/12 (123 + sessionStatus) giữ nguyên; phần sau `||` là của 188.
create or replace function dfoi_consultation.booking_dto(p public.consultation_bookings, p_actor uuid, p_now timestamptz)
returns jsonb
language sql stable set search_path = '' as $fn$
  select jsonb_build_object(
    'id', p.id,
    'role', case when p_actor = p.pharmacist_id then 'PHARMACIST' else 'PATIENT' end,
    'patientId', p.patient_id, 'patientName', pu.full_name,
    'patientAvatarUrl', case when pu.deleted_at is null then pu.avatar_url end,
    'pharmacistId', p.pharmacist_id, 'pharmacistName', hu.full_name,
    'pharmacistAvatarUrl', case when hu.deleted_at is null then hu.avatar_url end,
    'startsAt', p.starts_at, 'endsAt', p.ends_at,
    'topic', p.topic, 'requestNote', p.request_note,
    'status', dfoi_consultation.booking_status(p, p_now),
    'createdAt', p.created_at, 'expiresAt', p.expires_at, 'decidedAt', p.decided_at,
    'rejectReason', p.reject_reason, 'sessionId', p.session_id,
    'sessionStatus', (select s.status from public.consultation_sessions s where s.id = p.session_id),
    'canJoin', p.session_id is not null
      or (p.status = 'CONFIRMED' and p_now >= p.starts_at - interval '5 minutes' and p_now < p.ends_at)
  ) || jsonb_build_object(
    'cancelledBy', case when p.status <> 'CANCELLED' then null
                        when p.cancelled_by = p.pharmacist_id then 'PHARMACIST'
                        when p.cancelled_by = p.patient_id then 'PATIENT'
                        else 'SYSTEM' end,
    'cancelledAt', case when p.status = 'CANCELLED' then coalesce(p.cancelled_at, p.decided_at) end,
    'missed', p.status = 'CONFIRMED' and p.session_id is null and p.ends_at <= p_now,
    'closed', dfoi_consultation.booking_closed(p, p_now),
    -- D1/D3: huỷ tới khi có phiên hoặc tới giờ hẹn; dược sĩ chỉ huỷ lịch đã xác nhận (yêu cầu thì từ chối).
    'canCancel', dfoi_consultation.booking_status(p, p_now) in ('REQUESTED','CONFIRMED')
                 and p.session_id is null and p_now < p.starts_at
                 and (p_actor = p.patient_id or p.status = 'CONFIRMED'),
    -- D1: đổi giờ đóng khi phòng mở (5 phút trước giờ hẹn).
    'canReschedule', dfoi_consultation.booking_status(p, p_now) in ('REQUESTED','CONFIRMED')
                 and p.session_id is null and p_now < p.starts_at - interval '5 minutes',
    'proposal', (select jsonb_build_object('id', x.id, 'startsAt', x.starts_at, 'endsAt', x.ends_at,
                   'expiresAt', x.expires_at,
                   'proposedBy', case when x.proposed_by = p.pharmacist_id then 'PHARMACIST' else 'PATIENT' end)
                   from public.consultation_booking_proposals x
                  where x.booking_id = p.id and x.status = 'OPEN' and x.expires_at > p_now),
    'payment', (select jsonb_build_object('status', pm.status, 'amountVnd', pm.amount)
                  from public.payments pm
                 where pm.booking_id = p.id and pm.purpose = 'CONSULTATION'
                 order by pm.created_at desc limit 1),
    'credit', (select case when bool_or(l.entry_type = 'RETURN') then 'RETURNED'
                           when bool_or(l.entry_type = 'DEDUCT' and l.session_id is not null) then 'USED'
                           when bool_or(l.entry_type = 'DEDUCT') then 'HELD' end
                 from public.call_quota_ledger l where l.booking_id = p.id))
  from public.users pu, public.users hu
  where pu.id = p.patient_id and hu.id = p.pharmacist_id;
$fn$;

-- Thân 177 + khung đang được đề nghị (OPEN, chưa hết hạn) không còn trống với người khác.
create or replace function dfoi_consultation.booking_free_slots(p_pharmacist uuid, p_now timestamptz)
returns table(starts_at timestamptz, ends_at timestamptz)
language sql stable security definer set search_path = ''
as $$
  with prof as (
    select make_interval(mins => p.booking_slot_minutes) len
      from public.pharmacist_profiles p
      join public.users u on u.id = p.user_id
      join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
     where p.user_id = p_pharmacist and u.role = 'PHARMACIST' and u.deleted_at is null
       and p.consultation_setup_completed_at is not null and p.consultation_fee_vnd is not null
       and a.status = 'APPROVED' and not p.suspended
  ), days as (
    select (p_now at time zone 'Asia/Ho_Chi_Minh')::date + i as d from generate_series(0, 7) i
  ), windows as (
    select (days.d + w.starts_at) at time zone 'Asia/Ho_Chi_Minh' as ws,
           (days.d + w.ends_at) at time zone 'Asia/Ho_Chi_Minh' as we
      from days
      join public.availability_periods w on w.user_id = p_pharmacist and w.weekday = extract(isodow from days.d)
  ), slots as (
    select s, s + prof.len as e
      from windows, prof, generate_series(windows.ws, windows.we - prof.len, prof.len) s
  )
  select distinct slots.s, slots.e
    from slots
   where slots.s >= p_now + interval '1 hour'
     and not exists (
       select 1 from public.consultation_bookings b
        where b.pharmacist_id = p_pharmacist
          and b.status in ('REQUESTED','CONFIRMED')
          and dfoi_consultation.booking_status(b, p_now) in ('REQUESTED','CONFIRMED')
          and tstzrange(b.starts_at, b.ends_at) && tstzrange(slots.s, slots.e))
     and not exists (
       select 1 from public.consultation_slot_holds h
        where h.pharmacist_id = p_pharmacist and h.released_at is null and h.expires_at > p_now
          and tstzrange(h.starts_at, h.ends_at) && tstzrange(slots.s, slots.e))
     and not exists (
       select 1 from public.consultation_booking_proposals x
        where x.pharmacist_id = p_pharmacist and x.status = 'OPEN' and x.expires_at > p_now
          and tstzrange(x.starts_at, x.ends_at) && tstzrange(slots.s, slots.e))
   order by slots.s;
$$;
revoke execute on function dfoi_consultation.booking_free_slots(uuid, timestamptz) from public, anon, authenticated;

-- Thân live 10/12 (139); hai chỗ đổi: điều kiện "đã đóng" là booking_closed (thêm lịch đã qua giờ không ai vào,
-- và lịch đã xong phiên) — trước đây những lịch đó nằm mãi ở tab "Đã xác nhận" của dược sĩ.
create or replace function public.consultation_closed_booking_page(p_actor uuid, p_sort text default 'startsAt',
  p_after uuid default null, p_limit integer default 24)
returns jsonb
language plpgsql stable security definer set search_path = '' as $fn$
declare
  v_now timestamptz := statement_timestamp();
  v_after_at timestamptz;
  v_items jsonb;
  v_next uuid;
begin
  if p_sort is null or p_sort not in ('startsAt', 'createdAt')
     or p_limit is null or p_limit < 1 or p_limit > 50 then
    return jsonb_build_object('code', 4001, 'httpStatus', 400, 'message', 'invalid page');
  end if;
  if not exists (
    select 1 from public.users u
    where u.id = p_actor and u.role = 'PHARMACIST' and u.deleted_at is null
  ) then
    return jsonb_build_object('code', 4007, 'httpStatus', 403, 'message', 'pharmacist required');
  end if;

  if p_after is not null then
    select case p_sort when 'createdAt' then b.created_at else b.starts_at end
    into v_after_at
    from public.consultation_bookings b
    where b.id = p_after and b.pharmacist_id = p_actor
      and dfoi_consultation.booking_closed(b, v_now);
    if not found then
      return jsonb_build_object('code', 4001, 'httpStatus', 400, 'message', 'invalid booking cursor');
    end if;
  end if;

  with limited as (
    select b as booking, b.id,
           case p_sort when 'createdAt' then b.created_at else b.starts_at end as sort_at
    from public.consultation_bookings b
    where b.pharmacist_id = p_actor
      and dfoi_consultation.booking_closed(b, v_now)
      and (p_after is null or
           (case p_sort when 'createdAt' then b.created_at else b.starts_at end, b.id)
             < (v_after_at, p_after))
    order by sort_at desc, b.id desc
    limit p_limit + 1
  ), numbered as (
    select *, row_number() over (order by sort_at desc, id desc) as position
    from limited
  )
  select coalesce(
           jsonb_agg(dfoi_consultation.booking_dto(booking, p_actor, v_now) order by position)
             filter (where position <= p_limit),
           '[]'::jsonb
         ),
         case when count(*) > p_limit then (array_agg(id order by position))[p_limit] end
  into v_items, v_next
  from numbered;

  return jsonb_build_object(
    'code', 0, 'httpStatus', 200, 'message', 'OK',
    'data', jsonb_build_object('items', v_items, 'serverNow', v_now, 'nextCursor', v_next)
  );
end;
$fn$;

-- Một câu trả lời: lịch (theo góc nhìn người gọi) + push cho bên kia nếu có.
create or replace function private.booking_change_reply(p_b public.consultation_bookings, p_actor uuid,
  p_now timestamptz, p_notify jsonb default null, p_code integer default 0, p_http integer default 200,
  p_message text default 'OK')
returns jsonb
language sql stable set search_path = '' as $fn$
  select jsonb_build_object('code', p_code, 'httpStatus', p_http, 'message', p_message, 'data',
    jsonb_build_object('booking', dfoi_consultation.booking_dto(p_b, p_actor, p_now))
      || case when p_notify is null then '{}'::jsonb else jsonb_build_object('notify', p_notify) end);
$fn$;
revoke execute on function private.booking_change_reply(public.consultation_bookings, uuid, timestamptz, jsonb, integer, integer, text)
  from public, anon, authenticated;

-- BE /api/v1/bookings/{id}/cancel | reschedule | reschedule/answer | reschedule/withdraw.
-- Mã: 4001 dữ liệu sai · 4005 không thấy · 4007 tài khoản · 4009 dược sĩ không còn nhận · 4101 khung đã có người
--     4105 không còn đổi/huỷ được · 4106 đang có đề nghị khác · 4107 không có đề nghị đang chờ.
-- Bấm lặp sau khi mạng chập (cùng người, cùng việc) trả 200 không kèm push.
create or replace function public.consultation_booking_change(p_operation text, p_actor uuid,
  p_arguments jsonb default '{}'::jsonb)
returns jsonb
language plpgsql security definer set search_path = '' as $fn$
declare
  v_now    timestamptz := clock_timestamp();
  v_b      public.consultation_bookings;
  v_p      public.consultation_booking_proposals;
  v_to     uuid;
  v_type   text;
  v_when   timestamptz;
  v_reason text := nullif(btrim(p_arguments->>'reason'), '');
  v_start  timestamptz;
  v_end    timestamptz;
  v_accept boolean;
  v_found  boolean;
begin
  if p_operation is null or p_operation not in ('cancel', 'reschedule', 'answer', 'withdraw') then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','unsupported operation');
  end if;
  if not exists (select 1 from public.users u where u.id = p_actor and u.deleted_at is null) then
    return jsonb_build_object('code',4007,'httpStatus',403,'message','account unavailable');
  end if;
  -- 133 xác nhận/từ chối khoá hồ sơ trước lịch. Đổi giờ dùng cùng thứ tự để tránh deadlock.
  if p_operation = 'reschedule' or (p_operation = 'answer' and p_arguments->'accept' = 'true'::jsonb) then
    perform 1 from public.pharmacist_profiles p
      join public.consultation_bookings b on b.pharmacist_id = p.user_id
     where b.id = (p_arguments->>'id')::uuid and p_actor in (b.patient_id, b.pharmacist_id)
       for no key update of p;
  end if;
  -- Khoá lịch: huỷ, đổi giờ và "Vào phiên" (068 join cũng FOR UPDATE) không bao giờ chen nhau.
  select * into v_b from public.consultation_bookings
   where id = (p_arguments->>'id')::uuid and p_actor in (patient_id, pharmacist_id)
     for update;
  if not found then
    return jsonb_build_object('code',4005,'httpStatus',404,'message','booking not found');
  end if;
  v_now := clock_timestamp();
  v_to := case when p_actor = v_b.pharmacist_id then v_b.patient_id else v_b.pharmacist_id end;
  if v_b.status = 'REQUESTED' and v_b.expires_at <= v_now then
    update public.consultation_bookings set status = 'EXPIRED' where id = v_b.id returning * into v_b;
  end if;
  update public.consultation_booking_proposals set status = 'EXPIRED', decided_at = v_now
   where booking_id = v_b.id and status = 'OPEN' and expires_at <= v_now;

  if p_operation = 'cancel' then
    if v_b.status = 'CANCELLED' and v_b.cancelled_by = p_actor then
      return private.booking_change_reply(v_b, p_actor, v_now);
    end if;
    if v_b.status not in ('REQUESTED', 'CONFIRMED') or v_b.session_id is not null or v_now >= v_b.starts_at
       or (p_actor = v_b.pharmacist_id and v_b.status <> 'CONFIRMED') then
      return private.booking_change_reply(v_b, p_actor, v_now, null, 4105, 409, 'booking cannot be cancelled now');
    end if;
    if char_length(v_reason) > 500 then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','reason too long');
    end if;
    if p_actor = v_b.pharmacist_id and v_reason is null then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','reason required');
    end if;
    update public.consultation_bookings
       set status = 'CANCELLED', cancelled_by = p_actor, cancelled_at = v_now,
           decided_at = coalesce(decided_at, v_now), reject_reason = v_reason
     where id = v_b.id returning * into v_b;
    v_type := 'BOOKING_CANCELLED';
    v_when := v_b.starts_at;

  elsif p_operation = 'reschedule' then
    v_start := (p_arguments->>'startsAt')::timestamptz;
    if v_start is null then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid startsAt');
    end if;
    if v_start = v_b.starts_at and v_b.status in ('REQUESTED', 'CONFIRMED') then
      return private.booking_change_reply(v_b, p_actor, v_now); -- bấm lặp của một lần dời, hoặc không có gì đổi
    end if;
    if v_b.status not in ('REQUESTED', 'CONFIRMED') or v_b.session_id is not null
       or v_now >= v_b.starts_at - interval '5 minutes' then
      return private.booking_change_reply(v_b, p_actor, v_now, null, 4105, 409, 'booking cannot be changed now');
    end if;
    select * into v_p from public.consultation_booking_proposals where booking_id = v_b.id and status = 'OPEN';
    if found then
      if v_p.proposed_by = p_actor and v_p.starts_at = v_start then
        return private.booking_change_reply(v_b, p_actor, v_now);
      end if;
      return private.booking_change_reply(v_b, p_actor, v_now, null, 4106, 409, 'a change is already pending');
    end if;
    update public.consultation_booking_proposals set status = 'EXPIRED', decided_at = v_now
     where pharmacist_id = v_b.pharmacist_id and status = 'OPEN' and expires_at <= v_now;
    select f.ends_at into v_end from dfoi_consultation.booking_free_slots(v_b.pharmacist_id, v_now) f
     where f.starts_at = v_start;
    if v_end is null then
      if exists (select 1 from public.consultation_bookings x
                  where x.pharmacist_id = v_b.pharmacist_id and x.id <> v_b.id
                    and x.status in ('REQUESTED','CONFIRMED') and tstzrange(x.starts_at, x.ends_at) @> v_start)
         or exists (select 1 from public.consultation_slot_holds h
                     where h.pharmacist_id = v_b.pharmacist_id and h.released_at is null and h.expires_at > v_now
                       and tstzrange(h.starts_at, h.ends_at) @> v_start)
         or exists (select 1 from public.consultation_booking_proposals x
                     where x.pharmacist_id = v_b.pharmacist_id and x.status = 'OPEN'
                       and tstzrange(x.starts_at, x.ends_at) @> v_start) then
        return private.booking_change_reply(v_b, p_actor, v_now, null, 4101, 409, 'slot taken');
      end if;
      return jsonb_build_object('code',4001,'httpStatus',400,'message','not a bookable slot');
    end if;
    if p_actor = v_b.patient_id and v_b.status = 'REQUESTED' then
      -- D5: dược sĩ chưa nhận gì — dời thẳng, hạn trả lời mới.
      begin
        update public.consultation_bookings
           set starts_at = v_start, ends_at = v_end,
               expires_at = least(v_now + interval '24 hours', v_start - interval '1 hour')
         where id = v_b.id returning * into v_b;
      exception when exclusion_violation then
        return private.booking_change_reply(v_b, p_actor, v_now, null, 4101, 409, 'slot taken');
      end;
      v_type := 'BOOKING_REQUESTED';
    else
      begin
        insert into public.consultation_booking_proposals
          (booking_id, pharmacist_id, proposed_by, starts_at, ends_at, expires_at, created_at)
        values (v_b.id, v_b.pharmacist_id, p_actor, v_start, v_end,
                least(v_now + interval '24 hours', v_b.starts_at - interval '5 minutes', v_start - interval '1 hour',
                      case when v_b.status = 'REQUESTED' then v_b.expires_at end), v_now)
        returning * into v_p;
      exception
        when exclusion_violation then
          return private.booking_change_reply(v_b, p_actor, v_now, null, 4101, 409, 'slot taken');
        when unique_violation then
          return private.booking_change_reply(v_b, p_actor, v_now, null, 4106, 409, 'a change is already pending');
      end;
      v_type := 'BOOKING_CHANGE_PROPOSED';
    end if;
    v_when := v_start;

  elsif p_operation = 'answer' then
    if jsonb_typeof(p_arguments->'accept') is distinct from 'boolean' then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','accept required');
    end if;
    v_accept := (p_arguments->>'accept')::boolean;
    select * into v_p from public.consultation_booking_proposals
     where booking_id = v_b.id order by (status = 'OPEN') desc, created_at desc, id desc limit 1 for update;
    v_found := found;
    if v_found and v_p.decided_by = p_actor
       and v_p.status = (case when v_accept then 'ACCEPTED' else 'DECLINED' end) then
      return private.booking_change_reply(v_b, p_actor, v_now);
    end if;
    if not v_found or v_p.status <> 'OPEN' then
      return private.booking_change_reply(v_b, p_actor, v_now, null, 4107, 409, 'no pending change');
    end if;
    if v_p.proposed_by = p_actor then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','cannot answer your own proposal');
    end if;
    if not v_accept then
      update public.consultation_booking_proposals
         set status = 'DECLINED', decided_at = v_now, decided_by = p_actor where id = v_p.id;
      v_type := 'BOOKING_CHANGE_DECLINED';
      v_when := v_b.starts_at;
    else
      if v_now >= v_b.starts_at - interval '5 minutes' then
        return private.booking_change_reply(v_b, p_actor, v_now, null, 4105, 409, 'booking cannot be changed now');
      end if;
      if not exists (select 1 from public.pharmacist_profiles p
                       join public.users u on u.id = p.user_id
                       join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
                      where p.user_id = v_b.pharmacist_id and u.role = 'PHARMACIST' and u.deleted_at is null
                        and a.status = 'APPROVED' and not p.suspended) then
        return jsonb_build_object('code',4009,'httpStatus',403,'message','pharmacist unavailable');
      end if;
      -- Một checkout chen vào cùng khung (đua với lúc đề nghị): giữ giờ cũ, nhả đề nghị.
      if exists (select 1 from public.consultation_slot_holds h
                  where h.pharmacist_id = v_b.pharmacist_id and h.released_at is null and h.expires_at > v_now
                    and tstzrange(h.starts_at, h.ends_at) && tstzrange(v_p.starts_at, v_p.ends_at)) then
        update public.consultation_booking_proposals set status = 'EXPIRED', decided_at = v_now where id = v_p.id;
        return private.booking_change_reply(v_b, p_actor, v_now, null, 4101, 409, 'slot taken');
      end if;
      begin
        update public.consultation_booking_proposals
           set status = 'ACCEPTED', decided_at = v_now, decided_by = p_actor where id = v_p.id;
        update public.consultation_bookings
           set starts_at = v_p.starts_at, ends_at = v_p.ends_at, status = 'CONFIRMED',
               decided_at = case when status = 'REQUESTED' then v_now else decided_at end
         where id = v_b.id returning * into v_b;
      exception when exclusion_violation then
        -- Lịch khác đã lấy khung: khối con huỷ cả hai câu, lịch cũ dùng được như trước.
        update public.consultation_booking_proposals set status = 'EXPIRED', decided_at = v_now where id = v_p.id;
        return private.booking_change_reply(v_b, p_actor, v_now, null, 4101, 409, 'slot taken');
      end;
      v_type := 'BOOKING_CHANGE_ACCEPTED';
      v_when := v_b.starts_at;
    end if;

  else -- withdraw: người đề nghị rút; bên kia không còn việc gì phải làm nên không push.
    select * into v_p from public.consultation_booking_proposals
     where booking_id = v_b.id and proposed_by = p_actor
     order by (status = 'OPEN') desc, created_at desc, id desc limit 1 for update;
    if found and v_p.status = 'WITHDRAWN' then
      return private.booking_change_reply(v_b, p_actor, v_now);
    end if;
    if not found or v_p.status <> 'OPEN' then
      return private.booking_change_reply(v_b, p_actor, v_now, null, 4107, 409, 'no pending change');
    end if;
    update public.consultation_booking_proposals
       set status = 'WITHDRAWN', decided_at = v_now, decided_by = p_actor where id = v_p.id;
    return private.booking_change_reply(v_b, p_actor, v_now);
  end if;

  return private.booking_change_reply(v_b, p_actor, v_now, jsonb_build_object(
    'type', v_type,
    'token', (select u.fcm_token from public.users u where u.id = v_to and u.deleted_at is null),
    'role', case when v_to = v_b.pharmacist_id then 'PHARMACIST' else 'PATIENT' end,
    'actorName', (select coalesce(nullif(u.full_name, ''),
                    case when p_actor = v_b.pharmacist_id then 'Dược sĩ' else 'Bệnh nhân' end)
                    from public.users u where u.id = p_actor),
    'startsAt', v_when,
    'reason', v_reason));
end;
$fn$;
revoke execute on function public.consultation_booking_change(text, uuid, jsonb) from public, anon, authenticated;
grant  execute on function public.consultation_booking_change(text, uuid, jsonb) to service_role;

commit;

-- Kiểm sau khi chạy (chỉ đọc):
--   select tgname from pg_trigger where tgname = 'consultation_bookings_proposals';                 → 1 dòng
--   select count(*) from pg_policies where tablename = 'consultation_booking_proposals';            → 0 (cố ý)
--   select has_function_privilege('authenticated', 'public.consultation_booking_change(text,uuid,jsonb)', 'execute'); → false
-- Rồi chạy scripts/payments/test188.sql: mọi khoá ok_* phải là true.
-- Gỡ: drop function public.consultation_booking_change(text, uuid, jsonb); chạy lại 177 (free slots),
--   chạy lại 139 (closed page); booking_dto: chạy lại phần trước `||` ở trên;
--   drop trigger consultation_bookings_proposals và consultation_slot_holds_check_booking.
