-- 068 · Lịch hẹn tư vấn (DFOI-232, UC-57..60)
--
-- Bảng riêng, không dùng consultation_sessions: mọi hàm yêu cầu tức thì của Huy (063/064/066)
-- coi một dòng PENDING ở đó là yêu cầu tức thì và cho hết hạn sau 15 phút. Lịch hẹn chỉ thành
-- một phiên (ACTIVE) khi có người bấm "Vào phiên" (join), nên chat / kết thúc / đánh giá / ghi chú
-- dùng lại nguyên vẹn.
--
-- Không bao giờ trùng giờ: ràng buộc EXCLUDE trên (dược sĩ, khoảng giờ) với các lịch còn mở —
-- đúng cả khi dược sĩ đổi độ dài khung (20/30/45) giữa hai lần đặt.
--
-- Client không đọc/ghi bảng: mọi thao tác qua consultation_booking_api(), chỉ service_role
-- (Spring Boot, /api/v1/bookings). Lỗi trả về dạng {code, httpStatus, message} như 063–066.
-- Chạy lại được.

begin;

create extension if not exists btree_gist with schema extensions;

create table if not exists public.consultation_bookings (
  id            uuid primary key default gen_random_uuid(),
  patient_id    uuid not null references public.users(id),
  pharmacist_id uuid not null references public.users(id),
  starts_at     timestamptz not null,
  ends_at       timestamptz not null,
  topic         varchar(200) not null,
  request_note  text,
  status        text not null default 'REQUESTED',
  created_at    timestamptz not null default now(),
  -- Yêu cầu không được trả lời trước mốc này thì hết hạn, khung giờ được trả lại.
  expires_at    timestamptz not null,
  decided_at    timestamptz,
  reject_reason text,
  session_id    uuid unique references public.consultation_sessions(id),
  constraint consultation_bookings_status check (status in ('REQUESTED','CONFIRMED','REJECTED','EXPIRED','CANCELLED')),
  constraint consultation_bookings_range check (ends_at > starts_at),
  constraint consultation_bookings_people check (patient_id <> pharmacist_id),
  constraint consultation_bookings_topic check (char_length(btrim(topic)) between 1 and 200),
  constraint consultation_bookings_note check (char_length(request_note) <= 2000),
  constraint consultation_bookings_reason check (char_length(reject_reason) <= 500),
  constraint consultation_bookings_no_overlap exclude using gist
    (pharmacist_id with =, tstzrange(starts_at, ends_at) with &&)
    where (status in ('REQUESTED','CONFIRMED'))
);

create index if not exists consultation_bookings_patient on public.consultation_bookings (patient_id, starts_at);
create index if not exists consultation_bookings_pharmacist on public.consultation_bookings (pharmacist_id, starts_at);
create index if not exists consultation_bookings_requested on public.consultation_bookings (expires_at) where status = 'REQUESTED';

alter table public.consultation_bookings enable row level security;
revoke all on table public.consultation_bookings from public, anon, authenticated;

-- Trạng thái nhìn thấy: REQUESTED quá hạn là EXPIRED kể cả khi sweep chưa chạy.
create or replace function dfoi_consultation.booking_status(p public.consultation_bookings, p_now timestamptz)
returns text
language sql
immutable
set search_path = ''
as $fn$
  select case when p.status = 'REQUESTED' and p.expires_at <= p_now then 'EXPIRED' else p.status end;
$fn$;

create or replace function dfoi_consultation.booking_dto(p public.consultation_bookings, p_actor uuid, p_now timestamptz)
returns jsonb
language sql
stable
set search_path = ''
as $fn$
  select jsonb_build_object(
    'id', p.id,
    'role', case when p_actor = p.pharmacist_id then 'PHARMACIST' else 'PATIENT' end,
    'patientId', p.patient_id, 'patientName', pu.full_name,
    'pharmacistId', p.pharmacist_id, 'pharmacistName', hu.full_name,
    'startsAt', p.starts_at, 'endsAt', p.ends_at,
    'topic', p.topic, 'requestNote', p.request_note,
    'status', dfoi_consultation.booking_status(p, p_now),
    'createdAt', p.created_at, 'expiresAt', p.expires_at, 'decidedAt', p.decided_at,
    'rejectReason', p.reject_reason, 'sessionId', p.session_id,
    'canJoin', p.session_id is not null
      or (p.status = 'CONFIRMED' and p_now >= p.starts_at - interval '5 minutes' and p_now < p.ends_at))
  from public.users pu, public.users hu
  where pu.id = p.patient_id and hu.id = p.pharmacist_id;
$fn$;

-- Khung trống của một dược sĩ: hôm nay + 6 ngày (giờ VN), bắt đầu từ 1 giờ sau, theo lưới
-- (đầu khung trực + k × độ dài khung), kết thúc trong khung trực, không chồng lịch còn mở.
-- availability_periods.weekday là ISO (1 = T2 … 7 = CN), giờ là giờ VN.
create or replace function dfoi_consultation.booking_free_slots(p_pharmacist uuid, p_now timestamptz)
returns table(starts_at timestamptz, ends_at timestamptz)
language sql
stable
set search_path = ''
as $fn$
  with prof as (
    select make_interval(mins => p.booking_slot_minutes) len
      from public.pharmacist_profiles p
      join public.users u on u.id = p.user_id
      join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
     where p.user_id = p_pharmacist and u.role = 'PHARMACIST' and u.deleted_at is null
       and a.status = 'APPROVED' and not p.suspended
  ), days as (
    select (p_now at time zone 'Asia/Ho_Chi_Minh')::date + i as d from generate_series(0, 6) i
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
   order by slots.s;
$fn$;

create or replace function public.consultation_booking_api(p_operation text, p_actor uuid, p_arguments jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_now     timestamptz := clock_timestamp();
  v_role    text;
  v_id      uuid;
  v_target  uuid;
  v_start   timestamptz;
  v_end     timestamptz;
  v_minutes integer;
  v_b       public.consultation_bookings;
  v_session uuid;
  v_status  text := p_arguments->>'status';
  v_sort    text := coalesce(p_arguments->>'sort', 'startsAt');
  v_items   jsonb;
  v_count   integer;
  v_token   text;
begin
  if p_operation not in ('slots','create','list','detail','accept','reject','join','sweep') then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','unsupported operation');
  end if;
  if p_operation <> 'sweep' then
    select u.role into v_role from public.users u where u.id = p_actor and u.deleted_at is null;
    if not found then
      return jsonb_build_object('code',4007,'httpStatus',403,'message','account unavailable');
    end if;
  end if;

  if p_operation = 'slots' then
    v_target := (p_arguments->>'pharmacistId')::uuid;
    select p.booking_slot_minutes into v_minutes from public.pharmacist_profiles p where p.user_id = v_target;
    if v_target is null or v_minutes is null then
      return jsonb_build_object('code',4005,'httpStatus',404,'message','pharmacist not found');
    end if;
    select coalesce(jsonb_agg(jsonb_build_object('date', x.d, 'slots', x.slots) order by x.d), '[]'::jsonb)
      into v_items
      from (select (f.starts_at at time zone 'Asia/Ho_Chi_Minh')::date as d,
                   jsonb_agg(jsonb_build_object('startsAt', f.starts_at, 'endsAt', f.ends_at) order by f.starts_at) as slots
              from dfoi_consultation.booking_free_slots(v_target, v_now) f
             group by 1) x;
    return jsonb_build_object('code',0,'httpStatus',200,'message','OK','data',
      jsonb_build_object('pharmacistId', v_target, 'slotMinutes', v_minutes, 'days', v_items, 'serverNow', v_now));

  elsif p_operation = 'create' then
    if v_role not in ('PATIENT','USER','HOST','MEMBER') then
      return jsonb_build_object('code',4007,'httpStatus',403,'message','patient account required');
    end if;
    v_target := (p_arguments->>'pharmacistId')::uuid;
    v_start := (p_arguments->>'startsAt')::timestamptz;
    if v_target is null or v_start is null or v_target = p_actor
       or nullif(btrim(p_arguments->>'topic'), '') is null or char_length(btrim(p_arguments->>'topic')) > 200
       or char_length(p_arguments->>'requestNote') > 2000 then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid request');
    end if;
    if not public.consultation_covered(p_actor) then
      return jsonb_build_object('code',4002,'httpStatus',403,'message','consultation not covered');
    end if;
    -- Một bệnh nhân một lúc (giới hạn 3 lịch mở không bị đua), cùng lúc với đổi hồ sơ dược sĩ.
    perform 1 from public.users where id = p_actor for update;
    perform 1 from public.pharmacist_profiles where user_id = v_target for share;
    v_now := clock_timestamp();
    -- Yêu cầu quá hạn của dược sĩ này không được giữ chỗ nữa.
    update public.consultation_bookings set status = 'EXPIRED'
     where pharmacist_id = v_target and status = 'REQUESTED' and expires_at <= v_now;
    select count(*) into v_count from public.consultation_bookings b
     where b.patient_id = p_actor and b.ends_at > v_now
       and dfoi_consultation.booking_status(b, v_now) in ('REQUESTED','CONFIRMED');
    if v_count >= 3 then
      return jsonb_build_object('code',4102,'httpStatus',409,'message','too many open bookings');
    end if;
    select f.ends_at into v_end from dfoi_consultation.booking_free_slots(v_target, v_now) f where f.starts_at = v_start;
    if v_end is null then
      if exists (select 1 from public.consultation_bookings b
                  where b.pharmacist_id = v_target and b.status in ('REQUESTED','CONFIRMED')
                    and tstzrange(b.starts_at, b.ends_at) @> v_start) then
        return jsonb_build_object('code',4101,'httpStatus',409,'message','slot taken');
      end if;
      return jsonb_build_object('code',4001,'httpStatus',400,'message','not a bookable slot');
    end if;
    begin
      insert into public.consultation_bookings (patient_id, pharmacist_id, starts_at, ends_at, topic, request_note, expires_at, created_at)
      values (p_actor, v_target, v_start, v_end, btrim(p_arguments->>'topic'),
              nullif(btrim(p_arguments->>'requestNote'), ''),
              least(v_now + interval '24 hours', v_start - interval '1 hour'), v_now)
      returning * into v_b;
    exception when exclusion_violation then
      -- Hai người bấm cùng một khung cùng lúc: đúng một người được (AC3).
      return jsonb_build_object('code',4101,'httpStatus',409,'message','slot taken');
    end;
    select u.fcm_token into v_token from public.users u where u.id = v_target and u.deleted_at is null;
    return jsonb_build_object('code',0,'httpStatus',201,'message','OK','data', jsonb_build_object(
      'booking', dfoi_consultation.booking_dto(v_b, p_actor, v_now),
      'notify', jsonb_build_object('token', v_token, 'type', 'BOOKING_REQUESTED')));

  elsif p_operation = 'list' then
    if (v_status is not null and v_status not in ('REQUESTED','CONFIRMED','REJECTED','EXPIRED','CANCELLED'))
       or v_sort not in ('startsAt','createdAt') then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid filter');
    end if;
    -- ponytail: no paging; one person's bookings are a short list. Add a cursor when that stops being true.
    select coalesce(jsonb_agg(dfoi_consultation.booking_dto(b, p_actor, v_now)
             order by case when v_sort = 'createdAt' then b.created_at else b.starts_at end, b.id), '[]'::jsonb)
      into v_items
      from public.consultation_bookings b
     where p_actor in (b.patient_id, b.pharmacist_id)
       and (v_status is null or dfoi_consultation.booking_status(b, v_now) = v_status);
    return jsonb_build_object('code',0,'httpStatus',200,'message','OK','data',
      jsonb_build_object('items', v_items, 'serverNow', v_now));

  elsif p_operation = 'detail' then
    select * into v_b from public.consultation_bookings
     where id = (p_arguments->>'id')::uuid and p_actor in (patient_id, pharmacist_id);
    if not found then
      return jsonb_build_object('code',4005,'httpStatus',404,'message','booking not found');
    end if;
    return jsonb_build_object('code',0,'httpStatus',200,'message','OK','data',
      jsonb_build_object('booking', dfoi_consultation.booking_dto(v_b, p_actor, v_now), 'serverNow', v_now));

  elsif p_operation in ('accept','reject') then
    -- Dược sĩ đã duyệt, không bị tạm ngưng (như yêu cầu tức thì). Không cần đang trong ca.
    perform 1 from public.pharmacist_profiles p
      join public.users u on u.id = p.user_id
      join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
     where p.user_id = p_actor and u.role = 'PHARMACIST' and u.deleted_at is null
       and a.status = 'APPROVED' and not p.suspended
       for share of p;
    if not found then
      return jsonb_build_object('code',4009,'httpStatus',403,'message','approved non-suspended pharmacist required');
    end if;
    if p_operation = 'reject' and char_length(p_arguments->>'reason') > 500 then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','reason too long');
    end if;
    select * into v_b from public.consultation_bookings
     where id = (p_arguments->>'id')::uuid and pharmacist_id = p_actor for update;
    if not found then
      return jsonb_build_object('code',4005,'httpStatus',404,'message','booking not found');
    end if;
    v_now := clock_timestamp();
    if v_b.status = 'REQUESTED' and v_b.expires_at <= v_now then
      -- RETURN, không RAISE: lượt hết hạn này phải được ghi lại.
      update public.consultation_bookings set status = 'EXPIRED' where id = v_b.id returning * into v_b;
    end if;
    if v_b.status <> 'REQUESTED' then
      return jsonb_build_object('code',4103,'httpStatus',409,'message','booking no longer pending',
        'data', jsonb_build_object('booking', dfoi_consultation.booking_dto(v_b, p_actor, v_now)));
    end if;
    update public.consultation_bookings
       set status = case when p_operation = 'accept' then 'CONFIRMED' else 'REJECTED' end,
           decided_at = v_now,
           reject_reason = case when p_operation = 'reject' then nullif(btrim(p_arguments->>'reason'), '') end
     where id = v_b.id
     returning * into v_b;
    select u.fcm_token into v_token from public.users u where u.id = v_b.patient_id and u.deleted_at is null;
    return jsonb_build_object('code',0,'httpStatus',200,'message','OK','data', jsonb_build_object(
      'booking', dfoi_consultation.booking_dto(v_b, p_actor, v_now),
      'notify', jsonb_build_object('token', v_token,
        'type', case when p_operation = 'accept' then 'BOOKING_CONFIRMED' else 'BOOKING_REJECTED' end)));

  elsif p_operation = 'join' then
    select * into v_b from public.consultation_bookings
     where id = (p_arguments->>'id')::uuid and p_actor in (patient_id, pharmacist_id) for update;
    if not found then
      return jsonb_build_object('code',4005,'httpStatus',404,'message','booking not found');
    end if;
    v_now := clock_timestamp();
    if v_b.session_id is null then
      if v_b.status <> 'CONFIRMED' or v_now < v_b.starts_at - interval '5 minutes' or v_now >= v_b.ends_at then
        return jsonb_build_object('code',4104,'httpStatus',409,'message','booking not joinable now',
          'data', jsonb_build_object('booking', dfoi_consultation.booking_dto(v_b, p_actor, v_now)));
      end if;
      -- Điều kiện lúc đặt phải còn đúng lúc mở phiên: dược sĩ chưa bị tạm ngưng, bệnh nhân còn gói.
      if not exists (select 1 from public.pharmacist_profiles p
                       join public.users u on u.id = p.user_id
                       join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
                      where p.user_id = v_b.pharmacist_id and u.role = 'PHARMACIST' and u.deleted_at is null
                        and a.status = 'APPROVED' and not p.suspended) then
        return jsonb_build_object('code',4009,'httpStatus',403,'message','pharmacist unavailable');
      end if;
      if not public.consultation_covered(v_b.patient_id) then
        return jsonb_build_object('code',4002,'httpStatus',403,'message','consultation not covered');
      end if;
      -- Phiên đã nhận sẵn: không qua PENDING (sweep 15 phút của yêu cầu tức thì không chạm tới).
      insert into public.consultation_sessions (patient_id, pharmacist_id, topic, request_note, status, created_at, accepted_at)
      values (v_b.patient_id, v_b.pharmacist_id, v_b.topic, v_b.request_note, 'ACTIVE', v_now, v_now)
      returning id into v_session;
      update public.consultation_bookings set session_id = v_session where id = v_b.id returning * into v_b;
    end if;
    return jsonb_build_object('code',0,'httpStatus',200,'message','OK','data', jsonb_build_object(
      'sessionId', v_b.session_id, 'booking', dfoi_consultation.booking_dto(v_b, p_actor, v_now)));

  else -- sweep: from the bookings-expiry job; returns who to tell.
    with changed as (
      update public.consultation_bookings set status = 'EXPIRED'
       where status = 'REQUESTED' and expires_at <= v_now
      returning *)
    select count(*),
           coalesce(jsonb_agg(jsonb_build_object('bookingId', c.id, 'token', u.fcm_token, 'type', 'BOOKING_EXPIRED',
             'startsAt', c.starts_at, 'pharmacistName', h.full_name))
             filter (where coalesce(u.fcm_token, '') <> ''), '[]'::jsonb)
      into v_count, v_items
      from changed c
      join public.users u on u.id = c.patient_id
      join public.users h on h.id = c.pharmacist_id;
    return jsonb_build_object('code',0,'httpStatus',200,'message','OK','data',
      jsonb_build_object('expired', v_count, 'notify', v_items));
  end if;
end;
$fn$;

revoke execute on function public.consultation_booking_api(text, uuid, jsonb) from public, anon, authenticated;
grant  execute on function public.consultation_booking_api(text, uuid, jsonb) to service_role;
revoke execute on function dfoi_consultation.booking_status(public.consultation_bookings, timestamptz) from public, anon, authenticated;
revoke execute on function dfoi_consultation.booking_dto(public.consultation_bookings, uuid, timestamptz) from public, anon, authenticated;
revoke execute on function dfoi_consultation.booking_free_slots(uuid, timestamptz) from public, anon, authenticated;

commit;

-- ---------------------------------------------------------------------------
-- Kiểm tra.
--
-- Không client nào chạm được bảng và hàm:
--   select grantee, privilege_type from information_schema.role_table_grants
--    where table_name = 'consultation_bookings' and grantee in ('anon','authenticated');   -- 0 dòng
--   select grantee from information_schema.routine_privileges
--    where routine_name = 'consultation_booking_api';                                      -- postgres, service_role
--
-- Khung trống của một dược sĩ (giờ VN):
--   select starts_at at time zone 'Asia/Ho_Chi_Minh', ends_at at time zone 'Asia/Ho_Chi_Minh'
--     from dfoi_consultation.booking_free_slots('<pharmacist id>', now());
--
-- Ràng buộc chống trùng có mặt:
--   select conname from pg_constraint where conname = 'consultation_bookings_no_overlap';
