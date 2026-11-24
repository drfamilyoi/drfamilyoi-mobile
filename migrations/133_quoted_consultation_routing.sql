-- DFOI-443/454. Bind new requests to the quoted pharmacist and preserve
-- existing payment amounts and the settlement of pre-cutover payments.
begin;

alter table public.plan_call_requests
  add column consultation_mode text check (consultation_mode in ('FREE', 'PLAN')),
  add column auto_voice boolean not null default false;
alter table public.consultation_sessions
  add column consultation_mode text check (consultation_mode in ('FREE', 'PLAN', 'PAID')),
  add column auto_voice boolean not null default false,
  add column quota_finalized_at timestamptz;
alter table public.consultation_bookings
  add column consultation_mode text check (consultation_mode in ('FREE', 'PLAN'));

create function private.check_consultation_quote(
  p_actor uuid, p_pharmacist uuid, p_version bigint, p_instant boolean
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_quote jsonb;
begin
  if p_pharmacist is null or p_version is null then
    return jsonb_build_object('code', 4001, 'httpStatus', 400, 'message', 'price quote required');
  end if;
  perform 1 from public.pharmacist_profiles where user_id = p_pharmacist for share;
  v_quote := public.consultation_price_quote(p_actor, p_pharmacist);
  if (v_quote ->> 'code')::integer <> 0 then return v_quote; end if;
  if not private.plan_pharmacist_ok(p_pharmacist, p_instant) then
    return jsonb_build_object('code', 4004, 'httpStatus', 409, 'message', 'pharmacist unavailable');
  end if;
  if (v_quote #>> '{data,priceVersion}')::bigint <> p_version then
    return v_quote || jsonb_build_object('code', 4204, 'httpStatus', 409, 'message', 'consultation price changed');
  end if;
  return v_quote;
end;
$$;
revoke all on function private.check_consultation_quote(uuid,uuid,bigint,boolean) from public, anon, authenticated;

create function public.create_quoted_consultation_payment(
  p_actor uuid, p_pharmacist uuid, p_version bigint, p_topic text, p_note text,
  p_starts_at timestamptz, p_gateway text, p_test_divisor integer default null,
  p_auto_voice boolean default false, p_attempt uuid default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_quote jsonb;
  v_price integer;
  v_payment jsonb;
  v_existing public.payments%rowtype;
begin
  if p_attempt is not null then
    perform pg_advisory_xact_lock(hashtextextended(p_actor::text || ':' || p_attempt::text, 454));
    select * into v_existing from public.payments
     where purpose = 'CONSULTATION' and patient_id = p_actor and request->>'attempt' = p_attempt::text;
    if found then
      if v_existing.pharmacist_id is distinct from p_pharmacist or v_existing.gateway is distinct from p_gateway
        or (v_existing.request->>'startsAt')::timestamptz is distinct from p_starts_at then
        return jsonb_build_object('code', 4001, 'httpStatus', 400, 'message', 'checkout attempt already used');
      end if;
      if v_existing.status not in ('PENDING', 'PAID', 'SETTLED') then
        return jsonb_build_object('code', 4202, 'httpStatus', 409, 'message', 'checkout attempt closed');
      end if;
      return jsonb_build_object('code', 0, 'data', jsonb_build_object(
        'paymentId', v_existing.id, 'reference', v_existing.reference, 'orderCode', v_existing.order_code,
        'amount', v_existing.amount, 'createdAt', v_existing.created_at,
        'fee', jsonb_build_object('feeVnd', v_existing.list_price_vnd),
        'holdExpiresAt', (select expires_at from public.consultation_slot_holds where payment_id = v_existing.id),
        'checkout', coalesce(v_existing.request->'checkout',
          case when v_existing.status in ('PAID', 'SETTLED') then '{}'::jsonb end)));
    end if;
  end if;
  v_quote := private.check_consultation_quote(p_actor, p_pharmacist, p_version, p_starts_at is null);
  if (v_quote ->> 'code')::integer <> 0 then return v_quote; end if;
  v_price := (v_quote #>> '{data,feeVnd}')::integer;
  if v_price = 0 then
    return jsonb_build_object('code', 4205, 'httpStatus', 409, 'message', 'free consultation does not require payment');
  end if;
  if public.consultation_call_source(p_actor)->>'source' = 'GROUP_QUOTA' then
    return jsonb_build_object('code', 4206, 'httpStatus', 409, 'message', 'plan quota is available');
  end if;
  v_payment := public.create_consultation_payment(p_actor, p_pharmacist, p_topic, p_note, p_starts_at, p_gateway,
    case when p_gateway = 'PAYOS' and p_test_divisor > 0 then greatest(1, v_price / p_test_divisor) end);
  if v_payment ->> 'code' = '0' then
    update public.payments set request = request || jsonb_strip_nulls(jsonb_build_object(
      'autoVoice', p_starts_at is null and p_auto_voice, 'attempt', p_attempt))
     where id = (v_payment #>> '{data,paymentId}')::uuid;
  end if;
  return v_payment;
end;
$$;
revoke all on function public.create_quoted_consultation_payment(uuid,uuid,bigint,text,text,timestamptz,text,integer,boolean,uuid)
  from public, anon, authenticated;
grant execute on function public.create_quoted_consultation_payment(uuid,uuid,bigint,text,text,timestamptz,text,integer,boolean,uuid)
  to service_role;

create unique index payments_consultation_attempt on public.payments (patient_id, (request->>'attempt'))
  where purpose = 'CONSULTATION' and request ? 'attempt';

create function public.remember_quoted_checkout(p_payment uuid, p_url text, p_qr text)
returns void language sql security definer set search_path = '' as $$
  update public.payments
     set request = request || jsonb_build_object('checkout', jsonb_build_object('url', p_url, 'qrCode', p_qr))
   where id = p_payment and purpose = 'CONSULTATION' and request ? 'attempt'
     and status in ('PENDING', 'PAID', 'SETTLED') and not request ? 'checkout'
$$;
revoke all on function public.remember_quoted_checkout(uuid,text,text) from public, anon, authenticated;
grant execute on function public.remember_quoted_checkout(uuid,text,text) to service_role;

create function private.consultation_video_allowed(p_session public.consultation_sessions)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_session.consultation_mode is distinct from 'FREE'
    or public.active_package(p_session.patient_id) in ('FAMILY', 'GOLD')
    or (private.quota_owner(p_session.patient_id) <> p_session.patient_id
        and public.active_package(private.quota_owner(p_session.patient_id)) in ('FAMILY', 'GOLD')
        and private.quota_member_allowed(private.quota_owner(p_session.patient_id), p_session.patient_id))
$$;
revoke all on function private.consultation_video_allowed(public.consultation_sessions) from public, anon, authenticated;

create function private.mark_paid_consultation_session() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.consultation_sessions
     set consultation_mode = 'PAID', auto_voice = coalesce((new.request->>'autoVoice')::boolean, false)
   where id = new.session_id;
  return new;
end;
$$;
revoke all on function private.mark_paid_consultation_session() from public, anon, authenticated;
create trigger payments_mark_paid_consultation_session
  after update of session_id on public.payments
  for each row when (new.purpose = 'CONSULTATION' and new.session_id is not null
    and old.session_id is distinct from new.session_id)
  execute function private.mark_paid_consultation_session();

create or replace function public.quoted_plan_call_create(
  p_actor uuid, p_pharmacist uuid, p_version bigint, p_auto_voice boolean,
  p_topic text, p_note text, p_attachments uuid[])
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_now   timestamptz := now();
  r       public.plan_call_requests%rowtype;
  v_src   jsonb;
  v_quote jsonb;
  v_free boolean;
  v_topic text := nullif(btrim(coalesce(p_topic, '')), '');
  v_note  text := nullif(btrim(coalesce(p_note, '')), '');
  v_ids   uuid[] := array(select distinct x from unnest(coalesce(p_attachments, '{}')) x where x is not null);
  v_ok    integer;
begin
  if p_actor is null then
    raise exception 'forbidden: not signed in';
  end if;
  perform 1 from public.users where id = p_actor and deleted_at is null
    and role in ('PATIENT','USER','HOST','MEMBER') for no key update;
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
    if r.pharmacist_id is distinct from p_pharmacist or r.auto_voice <> coalesce(p_auto_voice, false) then
      raise exception 'conflict: you already have a consultation request';
    end if;
    update public.plan_call_requests set expires_at = v_now + interval '60 seconds' where id = r.id returning * into r;
    return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', true, 'pharmacistTokens', '[]'::jsonb);
  end if;
  if exists (select 1 from public.consultation_sessions where patient_id = p_actor and status = 'ACTIVE') then
    raise exception 'conflict: you already have an active session';
  end if;
  v_quote := private.check_consultation_quote(p_actor, p_pharmacist, p_version, true);
  if v_quote ->> 'code' = '4204' then raise exception 'conflict: consultation price changed'; end if;
  if v_quote ->> 'code' <> '0' then raise exception 'conflict: pharmacist not on duty'; end if;
  v_free := (v_quote #>> '{data,free}')::boolean;
  if not v_free then
    v_src := public.consultation_call_source(p_actor);
    if v_src ->> 'source' is distinct from 'GROUP_QUOTA' then raise exception 'conflict: no plan calls left'; end if;
  end if;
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
  insert into public.plan_call_requests (patient_id, pharmacist_id, created_at, expires_at, topic, request_note, consultation_mode, auto_voice)
  values (p_actor, p_pharmacist, v_now, v_now + interval '60 seconds', v_topic, v_note,
          case when v_free then 'FREE' else 'PLAN' end, coalesce(p_auto_voice, false)) returning * into r;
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

revoke all on function public.quoted_plan_call_create(uuid,uuid,bigint,boolean,text,text,uuid[]) from public, anon, authenticated;
grant execute on function public.quoted_plan_call_create(uuid,uuid,bigint,boolean,text,text,uuid[]) to service_role;

create or replace function private.plan_request_dto(r public.plan_call_requests, p_now timestamptz)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', r.id, 'status', private.plan_request_status(r, p_now),
    'createdAt', r.created_at, 'expiresAt', r.expires_at, 'sessionId', r.session_id,
    'remainingSeconds', greatest(0, floor(extract(epoch from (r.expires_at - p_now))))::integer,
    'waitedSeconds', greatest(0, floor(extract(epoch from (coalesce(r.closed_at, p_now) - r.created_at))))::integer,
    'closeReason', r.close_reason, 'pharmacistId', r.pharmacist_id,
    'topic', r.topic, 'requestNote', r.request_note,
    'autoVoice', r.auto_voice, 'free', r.consultation_mode = 'FREE',
    'paid', exists (select 1 from public.payments p where p.plan_request_id = r.id),
    'serverNow', p_now);
$$;

create or replace function public.plan_call_accept(p_actor uuid, p_request uuid)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare
  v_now     timestamptz := now();
  r         public.plan_call_requests%rowtype;
  v_session uuid;
  v_quota   jsonb;
  v_pay     public.payments%rowtype;
begin
  if not private.plan_pharmacist_ok(p_actor, false) then
    raise exception 'forbidden: approved non-suspended pharmacist required';
  end if;
  -- Khoá hàng yêu cầu: dược sĩ thứ hai chờ ở đây, rồi đọc bản mới nhất (đã ACCEPTED) → 409 "already taken".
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

  -- 130: thứ tự khoá yêu cầu → thanh toán, như trigger hoàn tiền (cập nhật yêu cầu rồi request_refund).
  select * into v_pay from public.payments where plan_request_id = r.id for update;
  if found then
    if v_pay.status <> 'PAID' then
      raise exception 'conflict: request no longer available';
    end if;
    -- Phiên trả phí: không call_source, nên 099/115 không giới hạn phút hay tự đóng; kết thúc thì 082 chốt tiền.
    insert into public.consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at, topic, request_note)
    values (r.patient_id, p_actor, 'ACTIVE', v_now, v_now, r.topic, r.request_note) returning id into v_session;
    update public.payments set pharmacist_id = p_actor, session_id = v_session, updated_at = v_now where id = v_pay.id;
  elsif r.consultation_mode = 'FREE' then
    insert into public.consultation_sessions
      (patient_id, pharmacist_id, status, created_at, accepted_at, topic, request_note, consultation_mode, auto_voice)
    values (r.patient_id, p_actor, 'ACTIVE', v_now, v_now, r.topic, r.request_note, 'FREE', r.auto_voice)
    returning id into v_session;
  else
    begin
      insert into public.consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at, topic, request_note)
      values (r.patient_id, p_actor, 'ACTIVE', v_now, v_now, r.topic, r.request_note) returning id into v_session;
      v_quota := public.quota_reserve(r.patient_id, v_session, 1::smallint);
      if r.consultation_mode = 'PLAN' then
        update public.consultation_sessions set consultation_mode = 'PLAN', auto_voice = r.auto_voice,
          quota_finalized_at = case when r.auto_voice then v_now end where id = v_session;
      end if;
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
  end if;
  update public.plan_call_requests set status = 'ACCEPTED', accepted_by = p_actor, session_id = v_session,
         closed_at = v_now, close_reason = 'ACCEPTED'
   where id = r.id and status = 'OPEN' returning * into r;
  if not found then
    raise exception 'conflict: already taken';
  end if;
  return jsonb_build_object('accepted', true, 'sessionId', v_session, 'request', private.plan_request_dto(r, v_now),
    'source', coalesce(v_quota ->> 'source', r.consultation_mode, 'PAID'), 'callMinutes', v_quota -> 'callMinutes',
    'patientTokens', private.user_push_tokens(r.patient_id));
end;
$function$;

create or replace function public.call_start(p_actor uuid, p_session uuid, p_type text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.consultation_sessions;
  c public.call_records;
  v_callee uuid;
  v_role text;
begin
  if p_type is null or p_type not in ('VOICE', 'VIDEO') then
    raise exception 'invalid: type must be VOICE or VIDEO';
  end if;
  select * into s from public.consultation_sessions where id = p_session for update;
  if not found then
    raise exception 'not found: consultation';
  end if;
  if p_actor is null or p_actor not in (s.patient_id, s.pharmacist_id) then
    raise exception 'forbidden: not a participant';
  end if;
  if s.status <> 'ACTIVE' then
    raise exception 'forbidden: session is not active';
  end if;
  if p_type = 'VIDEO' and not coalesce(private.consultation_video_allowed(s), false) then
    raise exception 'forbidden: video requires a subscription or paid consultation';
  end if;
  update public.call_records set ended_at = least(now(), started_at + interval '90 seconds')
   where session_id = p_session and ended_at is null and connected_at is null
     and started_at < now() - interval '90 seconds';
  if exists (select 1 from public.call_records where session_id = p_session and ended_at is null) then
    raise exception 'conflict: a call is already in progress';
  end if;
  v_callee := case when p_actor = s.patient_id then s.pharmacist_id else s.patient_id end;
  v_role := case when v_callee = s.pharmacist_id then 'PHARMACIST' else 'PATIENT' end;
  -- 100: người được gọi đang có cuộc khác (đang nói, hoặc đổ chuông chưa quá 90 s).
  if exists (select 1 from public.call_records r
              where r.session_id <> p_session and r.ended_at is null
                and v_callee in (r.patient_id, r.pharmacist_id)
                and (r.connected_at is not null or r.started_at > now() - interval '90 seconds')) then
    raise exception 'conflict: callee busy %', v_role;
  end if;
  insert into public.call_records (session_id, pharmacist_id, patient_id, type, caller_id)
    values (p_session, s.pharmacist_id, s.patient_id, p_type, p_actor)
    returning * into c;
  if p_actor = s.patient_id and s.consultation_mode = 'PLAN' and s.quota_finalized_at is null then
    update public.consultation_sessions set quota_finalized_at = clock_timestamp() where id = s.id;
  end if;
  return jsonb_build_object('call_id', c.id, 'session_id', c.session_id, 'type', c.type,
    'caller_name', (select u.full_name from public.users u where u.id = p_actor),
    'callee_id', v_callee,
    'callee_role', v_role, -- 100
    'callee_token', (select u.fcm_token from public.users u where u.id = v_callee and u.deleted_at is null),
    -- Chỉ máy đã đăng ký (app có 091): BE gửi chỉ-data, app tự dựng thông báo reo. callee_token (app cũ,
    -- không có trong danh sách này) vẫn nhận thông báo do Android hiện như trước.
    'callee_tokens', (select coalesce(jsonb_agg(d.fcm_token), '[]'::jsonb) from public.user_devices d
                       join public.users u on u.id = d.user_id
                      where d.user_id = v_callee and u.deleted_at is null));
end $$;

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
      insert into public.consultation_sessions (patient_id, pharmacist_id, topic, request_note, status, created_at, accepted_at, consultation_mode)
      values (v_b.patient_id, v_b.pharmacist_id, v_b.topic, v_b.request_note, 'ACTIVE', v_now, v_now, v_b.consultation_mode)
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

create or replace function public.plan_booking_create(p_actor uuid, p_arguments jsonb)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_res jsonb;
  v_quote jsonb;
  v_id uuid;
  v_free boolean := false;
  v_quoted boolean := p_arguments ? 'priceVersion';
begin
  if v_quoted then
    v_quote := private.check_consultation_quote(p_actor, (p_arguments->>'pharmacistId')::uuid,
      (p_arguments->>'priceVersion')::bigint, false);
    if v_quote ->> 'code' <> '0' then return v_quote; end if;
    v_free := (v_quote #>> '{data,free}')::boolean;
  end if;
  if not v_free and public.consultation_call_source(p_actor) ->> 'source' is distinct from 'GROUP_QUOTA' then
    return jsonb_build_object('code',4002,'httpStatus',403,'message','payment required');
  end if;
  begin
    v_res := public.consultation_booking_api('create', p_actor, p_arguments);
    if (v_res ->> 'code')::integer <> 0 then
      return v_res;
    end if;
    v_id := (v_res #>> '{data,booking,id}')::uuid;
    if not v_free then
      v_res := jsonb_set(v_res, '{data,quota}', private.quota_hold_booking(p_actor, v_id));
    end if;
    if v_quoted then
      update public.consultation_bookings set consultation_mode = case when v_free then 'FREE' else 'PLAN' end
       where id = v_id;
    end if;
  exception when others then
    if sqlerrm like 'conflict: no quota left%' or sqlerrm like 'forbidden: member not allowed%' then
      return jsonb_build_object('code',4002,'httpStatus',403,'message','payment required');
    end if;
    raise;
  end;
  return v_res;
end;
$$;

create or replace function public.quota_return(p_session uuid, p_unit smallint default null, p_reason text default 'NOT_COUNTED')
returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_n integer;
  v_used boolean;
begin
  -- Unit 1 is used once the patient has taken part in the accepted session.
  select case when s.consultation_mode = 'PLAN' then s.quota_finalized_at is not null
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
    if s.quota_finalized_at is null then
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

create or replace function dfoi_consultation.session_dto(s public.consultation_sessions, p_now timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('id', s.id, 'patientId', s.patient_id, 'pharmacistId', s.pharmacist_id,
    'patientName', (select u.full_name from public.users u where u.id = s.patient_id),
    'patientAvatarUrl', (select u.avatar_url from public.users u
      where u.id = s.patient_id and u.deleted_at is null),
    'pharmacistName', (select u.full_name from public.users u where u.id = s.pharmacist_id),
    'pharmacistAvatarUrl', (select u.avatar_url from public.users u
      where u.id = s.pharmacist_id and u.deleted_at is null),
    'topic', s.topic, 'requestNote', s.request_note,
    'videoAllowed', coalesce(private.consultation_video_allowed(s), false),
    'autoVoice', s.auto_voice and not exists (select 1 from public.call_records c where c.session_id = s.id),
    'status', case when s.status = 'PENDING' and dfoi_consultation.request_expired(s.created_at,p_now)
      then 'EXPIRED' else s.status end,
    'createdAt', s.created_at, 'acceptedAt', s.accepted_at,
    'endedAt', case when s.status = 'PENDING' and dfoi_consultation.request_expired(s.created_at,p_now)
      then s.created_at + interval '15 minutes' else s.ended_at end,
    'endedBy', s.ended_by, 'cancelledBy', s.cancelled_by, 'expiresAt', s.created_at + interval '15 minutes');
$$;

create or replace function public.consult_session_json(s public.consultation_sessions)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('id', s.id, 'status', s.status, 'topic', s.topic, 'requestNote', s.request_note,
    'videoAllowed', coalesce(private.consultation_video_allowed(s), false),
    'autoVoice', s.auto_voice and not exists (select 1 from public.call_records c where c.session_id = s.id),
    'patientId', s.patient_id, 'pharmacistId', s.pharmacist_id,
    'patientName', (select u.full_name from public.users u where u.id = s.patient_id),
    'patientAvatarUrl', (select u.avatar_url from public.users u
      where u.id = s.patient_id and u.deleted_at is null),
    'pharmacistName', (select u.full_name from public.users u where u.id = s.pharmacist_id),
    'pharmacistAvatarUrl', (select u.avatar_url from public.users u
      where u.id = s.pharmacist_id and u.deleted_at is null),
    'createdAt', s.created_at, 'acceptedAt', s.accepted_at, 'endedAt', s.ended_at, 'endedBy', s.ended_by,
    'rating', s.rating, 'feedback', s.feedback);
$$;

notify pgrst, 'reload schema';
commit;
