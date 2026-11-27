-- 130 · Tìm nhanh trả phí (Khoa, 18/11/2026).
--
-- Người hết lượt (gói Miễn phí từ 128) vẫn bấm "Gọi dược sĩ ngay" được: trả trước một phiên (giá chung
-- platform_settings.consultation_price_vnd, 106) qua POST /api/v1/consultations/checkout KHÔNG có pharmacistId.
-- Trả xong, confirm_payment tạo một plan_call_requests phát cho mọi dược sĩ đang trực (như 103), nối bằng
-- payments.plan_request_id. Người nhận đầu tiên (plan_call_accept) thành dược sĩ của thanh toán: phiên ACTIVE
-- không có call_source (không tính lượt, không giới hạn phút), payments.pharmacist_id + session_id được ghi,
-- và kết thúc phiên thì settle_consultation (082) ghi thu nhập + hoá đơn như mọi phiên trả phí.
-- Yêu cầu trả phí đóng mà không ai nhận (huỷ, hết hạn) → trigger plan_call_requests_refund hoàn tiền
-- (CANCELLED_BY_PATIENT / EXPIRED); cron payments-refunds trả tiền về cổng.
--
-- Yêu cầu trả phí sống 5 phút từ lúc trả (đủ để quay lại app từ trang cổng), sau đó như 112: mỗi lần app hỏi
-- (plan_call_detail) giữ thêm 60 giây.
--
-- Thay thân (lấy từ live 18/11): create_consultation_payment, confirm_payment, plan_call_accept,
-- plan_call_pending, private.plan_request_dto. Chạy lại được.
-- Chạy sau 106, 110, 112, 113. Chạy TRƯỚC khi deploy BE nhận checkout không có pharmacistId.
-- Kiểm: scripts/payments/test130.mjs

-- ---- Cột nối thanh toán ↔ yêu cầu
alter table public.payments
  add column if not exists plan_request_id uuid unique references public.plan_call_requests (id) on delete set null;

-- Thanh toán tìm nhanh chưa có dược sĩ tới lúc có người nhận.
alter table public.payments drop constraint if exists payments_consultation_shape;
alter table public.payments add constraint payments_consultation_shape check (
  purpose <> 'CONSULTATION'
  or ((pharmacist_id is not null or request ->> 'quick' = 'true') and request is not null and list_price_vnd is not null)
) not valid;

-- ---- DTO: thêm "paid" để màn chờ nói "hoàn tiền" thay vì "không mất lượt"
create or replace function private.plan_request_dto(r public.plan_call_requests, p_now timestamptz)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', r.id, 'status', private.plan_request_status(r, p_now),
    'createdAt', r.created_at, 'expiresAt', r.expires_at, 'sessionId', r.session_id,
    'remainingSeconds', greatest(0, floor(extract(epoch from (r.expires_at - p_now))))::integer,
    'waitedSeconds', greatest(0, floor(extract(epoch from (coalesce(r.closed_at, p_now) - r.created_at))))::integer,
    'closeReason', r.close_reason, 'pharmacistId', r.pharmacist_id,
    'topic', r.topic, 'requestNote', r.request_note,
    'paid', exists (select 1 from public.payments p where p.plan_request_id = r.id),
    'serverNow', p_now);
$$;

-- ---- Checkout: p_pharmacist null + p_starts_at null = tìm nhanh
create or replace function public.create_consultation_payment(
  p_user uuid, p_pharmacist uuid, p_topic text, p_note text, p_starts_at timestamptz, p_gateway text,
  p_charge_vnd integer default null
) returns jsonb language plpgsql security definer set search_path = '' as $function$
declare
  v_now   timestamptz := clock_timestamp();
  v_role  text;
  v_topic text := btrim(p_topic);
  v_fee   record;
  v_end   timestamptz;
  v_count integer;
  v_old   record;
  v_pay   public.payments%rowtype;
  v_hold  timestamptz;
  v_quick boolean := p_pharmacist is null and p_starts_at is null;
begin
  select u.role into v_role from public.users u where u.id = p_user and u.deleted_at is null;
  if not found or coalesce(v_role, '') not in ('PATIENT', 'USER', 'HOST', 'MEMBER') then
    return jsonb_build_object('code',4007,'httpStatus',403,'message','patient account required');
  end if;
  if (p_pharmacist is null and not v_quick) or p_pharmacist = p_user
     or v_topic is null or char_length(v_topic) not between 1 and 200
     or char_length(p_note) > 2000
     or p_gateway is null or p_gateway not in ('VNPAY', 'MOMO', 'PAYOS')
     or (p_charge_vnd is not null and p_charge_vnd <= 0) then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid request');
  end if;
  if v_quick then
    -- 130: chưa có dược sĩ — giá chung của 106.
    select null::smallint as tier, null::numeric as multiplier, s.consultation_price_vnd as fee_vnd
      into v_fee from public.platform_settings s limit 1;
    if not found or v_fee.fee_vnd is null then
      return jsonb_build_object('code',4009,'httpStatus',403,'message','pharmacist unavailable');
    end if;
  else
    select * into v_fee from public.consultation_fee(p_pharmacist);
    if not found then
      return jsonb_build_object('code',4009,'httpStatus',403,'message','pharmacist unavailable');
    end if;
  end if;
  -- p_charge_vnd chỉ để giảm giá khi thử (sandbox); không bao giờ thu hơn giá niêm yết.
  if p_charge_vnd > v_fee.fee_vnd then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid request');
  end if;

  if v_quick then
    -- Không cho trả khi chắc chắn không ghép được: confirm_payment cũng kiểm lại và hoàn tiền nếu đổi giữa chừng.
    perform 1 from public.users where id = p_user for no key update;
    if exists (select 1 from public.consultation_sessions s where s.patient_id = p_user and s.status = 'ACTIVE')
       or exists (select 1 from public.plan_call_requests r
                   where r.patient_id = p_user and r.status = 'OPEN' and r.expires_at > v_now) then
      return jsonb_build_object('code',4016,'httpStatus',409,'message','request or session already open');
    end if;
    if not exists (select 1 from public.pharmacist_profiles p
                    where p.on_duty is true and p.user_id <> p_user and private.plan_pharmacist_ok(p.user_id, true)) then
      return jsonb_build_object('code',4004,'httpStatus',409,'message','no pharmacist on duty');
    end if;
  elsif p_starts_at is null then
    if not exists (select 1 from public.pharmacist_profiles p where p.user_id = p_pharmacist and p.on_duty) then
      return jsonb_build_object('code',4004,'httpStatus',409,'message','CONS_009');
    end if;
  else
    -- Một bệnh nhân một lúc: giới hạn 3 lịch không bị đua (như 068).
    -- no key update: settle chốt thanh toán rồi kiểm khoá ngoại tới users (FOR KEY SHARE); for update sẽ deadlock với nó.
    perform 1 from public.users where id = p_user for no key update;
    v_now := clock_timestamp();
    update public.consultation_slot_holds set released_at = v_now
     where pharmacist_id = p_pharmacist and expires_at <= v_now and released_at is null;
    -- Bấm lại đúng khung mình đang giữ (thoát trang cổng rồi quay lại): huỷ lần mở cũ, không tự chặn mình.
    -- Nếu lần cũ vẫn thành công muộn, confirm_payment thấy CANCELLED và hoàn tiền LATE_PAYMENT.
    for v_old in
      select pm.reference from public.consultation_slot_holds h
        join public.payments pm on pm.id = h.payment_id
       where h.patient_id = p_user and h.pharmacist_id = p_pharmacist and h.starts_at = p_starts_at
         and h.released_at is null and h.expires_at > v_now and pm.status = 'PENDING'
    loop
      perform public.fail_payment(v_old.reference, 'CANCELLED', 'superseded by retry');
    end loop;
    select (select count(*) from public.consultation_bookings b
             where b.patient_id = p_user and b.ends_at > v_now
               and dfoi_consultation.booking_status(b, v_now) in ('REQUESTED', 'CONFIRMED'))
         + (select count(*) from public.consultation_slot_holds h
             where h.patient_id = p_user and h.released_at is null and h.expires_at > v_now)
      into v_count;
    if v_count >= 3 then
      return jsonb_build_object('code',4102,'httpStatus',409,'message','too many open bookings');
    end if;
    select f.ends_at into v_end from dfoi_consultation.booking_free_slots(p_pharmacist, v_now) f
     where f.starts_at = p_starts_at;
    if v_end is null then
      if exists (select 1 from public.consultation_bookings b
                  where b.pharmacist_id = p_pharmacist and b.status in ('REQUESTED', 'CONFIRMED')
                    and tstzrange(b.starts_at, b.ends_at) @> p_starts_at)
         or exists (select 1 from public.consultation_slot_holds h
                     where h.pharmacist_id = p_pharmacist and h.released_at is null and h.expires_at > v_now
                       and tstzrange(h.starts_at, h.ends_at) @> p_starts_at) then
        return jsonb_build_object('code',4101,'httpStatus',409,'message','slot taken');
      end if;
      return jsonb_build_object('code',4001,'httpStatus',400,'message','not a bookable slot');
    end if;
  end if;

  -- Khối con: va chạm khung ở bước giữ thì hàng payments cũng quay lại.
  begin
    insert into public.payments (patient_id, pharmacist_id, purpose, amount, list_price_vnd, tier, multiplier,
                                 gateway, payment_method, status, request)
    values (p_user, p_pharmacist, 'CONSULTATION', coalesce(p_charge_vnd, v_fee.fee_vnd), v_fee.fee_vnd,
            v_fee.tier, v_fee.multiplier, p_gateway, p_gateway, 'PENDING',
            jsonb_build_object('topic', v_topic, 'requestNote', nullif(btrim(p_note), ''), 'startsAt', p_starts_at)
              || case when v_quick then jsonb_build_object('quick', true) else '{}'::jsonb end)
    returning * into v_pay;
    if p_starts_at is not null then
      v_hold := v_now + interval '5 minutes';
      insert into public.consultation_slot_holds (payment_id, patient_id, pharmacist_id, starts_at, ends_at, expires_at)
      values (v_pay.id, p_user, p_pharmacist, p_starts_at, v_end, v_hold);
    end if;
  exception when exclusion_violation then
    return jsonb_build_object('code',4101,'httpStatus',409,'message','slot taken');
  end;

  return jsonb_build_object('code',0,'httpStatus',201,'message','OK','data', jsonb_build_object(
    'paymentId', v_pay.id, 'reference', v_pay.reference, 'orderCode', v_pay.order_code,
    'amount', v_pay.amount, 'createdAt', v_pay.created_at,
    'fee', jsonb_build_object('tier', v_fee.tier, 'multiplier', v_fee.multiplier, 'feeVnd', v_fee.fee_vnd),
    'holdExpiresAt', v_hold));
end;
$function$;

-- ---- Trả xong: tìm nhanh thì mở yêu cầu phát cho mọi dược sĩ đang trực
create or replace function public.confirm_payment(p_reference text, p_amount numeric, p_gateway_txn text)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare
  v_now    timestamptz := clock_timestamp();
  v_pay    public.payments%rowtype;
  v_was    text;
  v_sub    uuid;
  v_reason text;
  v_out    jsonb;
  v_res    jsonb;
  v_hold   public.consultation_slot_holds%rowtype;
  v_b      public.consultation_bookings%rowtype;
  v_count  integer;
  v_patient uuid;
  v_req    uuid;
begin
  -- Thứ tự khoá chung với create_consultation_payment: người dùng → thanh toán → khung giữ.
  -- patient_id không bao giờ đổi nên đọc trước khi khoá là an toàn.
  select patient_id into v_patient from public.payments where reference = p_reference;
  if not found then
    raise exception 'payment not found';
  end if;
  -- no key update: settle chốt thanh toán rồi kiểm khoá ngoại tới users (FOR KEY SHARE); for update sẽ deadlock với nó.
  perform 1 from public.users where id = v_patient for no key update;
  select * into v_pay from public.payments where reference = p_reference for update;
  if not found then
    raise exception 'payment not found';
  end if;
  v_now := clock_timestamp();

  if v_pay.purpose = 'SUBSCRIPTION' then
    if v_pay.status in ('PAID', 'SETTLED', 'REFUND_PENDING', 'REFUNDED') then
      return jsonb_build_object('outcome', 'ALREADY_CONFIRMED', 'purpose', 'SUBSCRIPTION', 'paymentId', v_pay.id);
    end if;
    -- Gói đã ngừng bán (Gold mở trước lúc cắt, hoặc thành công muộn): nhận tiền rồi hoàn, không cấp kỳ.
    if not coalesce((select k.sellable from public.subscription_packages k where k.code = v_pay.package), true) then
      if p_amount is distinct from v_pay.amount then
        raise exception 'amount mismatch: expected %, got %', v_pay.amount, p_amount;
      end if;
      update public.payments
         set status = 'PAID', paid_at = v_now, gateway_txn_id = p_gateway_txn, failure_reason = null, updated_at = v_now
       where id = v_pay.id;
      perform private.request_refund(v_pay.id, 'LATE_PAYMENT', null);
      return jsonb_build_object('outcome', 'CONFIRMED', 'purpose', 'SUBSCRIPTION', 'paymentId', v_pay.id,
        'patientId', v_pay.patient_id, 'refundReason', 'LATE_PAYMENT');
    end if;
    v_sub := public.activate_subscription(p_reference, p_amount, p_gateway_txn);
    return jsonb_build_object('outcome', 'CONFIRMED', 'purpose', 'SUBSCRIPTION', 'paymentId', v_pay.id,
      'subscriptionId', v_sub, 'patientId', v_pay.patient_id);
  end if;

  if v_pay.status in ('PAID', 'SETTLED', 'REFUND_PENDING', 'REFUNDED') then
    -- Kèm phiên/lịch/yêu cầu đã tạo để BE thử lại sau sập vẫn biết đường nối.
    return jsonb_strip_nulls(jsonb_build_object('outcome', 'ALREADY_CONFIRMED', 'purpose', 'CONSULTATION',
      'paymentId', v_pay.id, 'sessionId', v_pay.session_id, 'bookingId', v_pay.booking_id,
      'planRequestId', v_pay.plan_request_id));
  end if;
  if p_amount is distinct from v_pay.amount then
    raise exception 'amount mismatch: expected %, got %', v_pay.amount, p_amount;
  end if;
  v_was := v_pay.status;
  update public.payments
     set status = 'PAID', paid_at = v_now, gateway_txn_id = p_gateway_txn, failure_reason = null, updated_at = v_now
   where id = v_pay.id;

  v_out := jsonb_build_object('outcome', 'CONFIRMED', 'purpose', 'CONSULTATION', 'paymentId', v_pay.id,
    'patientId', v_pay.patient_id, 'pharmacistId', v_pay.pharmacist_id);

  if v_was in ('FAILED', 'CANCELLED') then
    v_reason := 'LATE_PAYMENT';

  elsif v_pay.pharmacist_id is null then
    -- 130: tìm nhanh trả phí. Một bệnh nhân một yêu cầu mở / một phiên ACTIVE (112), kiểm lại vì có thể đổi
    -- trong lúc ở trang cổng; không có ai trực thì hoàn ngay thay vì để chờ rồi hết hạn.
    update public.plan_call_requests set status = 'EXPIRED', closed_at = expires_at, close_reason = 'TIMEOUT'
     where patient_id = v_pay.patient_id and status = 'OPEN' and expires_at <= v_now;
    if exists (select 1 from public.consultation_sessions s where s.patient_id = v_pay.patient_id and s.status = 'ACTIVE')
       or exists (select 1 from public.plan_call_requests r where r.patient_id = v_pay.patient_id and r.status = 'OPEN') then
      v_reason := 'REQUEST_FAILED';
    elsif not exists (select 1 from public.pharmacist_profiles p
                       where p.on_duty is true and p.user_id <> v_pay.patient_id
                         and private.plan_pharmacist_ok(p.user_id, true)) then
      v_reason := 'PHARMACIST_UNAVAILABLE';
    else
      insert into public.plan_call_requests (patient_id, created_at, expires_at, topic, request_note)
      values (v_pay.patient_id, v_now, v_now + interval '5 minutes', v_pay.request->>'topic', v_pay.request->>'requestNote')
      returning id into v_req;
      update public.payments set plan_request_id = v_req, updated_at = now() where id = v_pay.id;
      v_out := v_out || jsonb_build_object('planRequestId', v_req,
        'pharmacistTokens', coalesce((select jsonb_agg(distinct t)
            from public.pharmacist_profiles p
            cross join lateral jsonb_array_elements_text(private.user_push_tokens(p.user_id)) t
           where p.on_duty is true and p.user_id <> v_pay.patient_id and private.plan_pharmacist_ok(p.user_id, true)),
          '[]'::jsonb));
    end if;

  elsif v_pay.request->>'startsAt' is null then
    -- Tức thì: cùng đường với POST /consultations cũ, nên kiểm tra ca trực/tạm ngưng là của 063.
    v_res := dfoi_consultation.request_api('create', v_pay.patient_id, jsonb_build_object(
      'pharmacistId', v_pay.pharmacist_id, 'topic', v_pay.request->>'topic', 'requestNote', v_pay.request->>'requestNote'));
    if (v_res->>'code')::integer = 0 then
      update public.payments set session_id = (v_res->'data'->'session'->>'id')::uuid, updated_at = now()
       where id = v_pay.id;
      v_out := v_out || jsonb_build_object('sessionId', v_res->'data'->'session'->>'id', 'notifySession', true);
    elsif (v_res->>'code')::integer = 4004 then
      v_reason := 'PHARMACIST_UNAVAILABLE';
    else
      v_reason := 'REQUEST_FAILED';
    end if;

  else
    -- Lịch hẹn: giữ khung hết hạn vẫn được nếu khung còn trống (D6), nên chỉ nhả giữ rồi thử tạo lịch.
    select * into v_hold from public.consultation_slot_holds where payment_id = v_pay.id for update;
    if not found then
      v_reason := 'REQUEST_FAILED';
    else
      update public.consultation_slot_holds set released_at = v_now where id = v_hold.id and released_at is null;
      -- Khoá hồ sơ dược sĩ như 068 create: tạm ngưng/đổi duyệt không chen vào giữa lúc tạo lịch.
      perform 1 from public.pharmacist_profiles p
        join public.users u on u.id = p.user_id
        join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
       where p.user_id = v_pay.pharmacist_id and u.role = 'PHARMACIST' and u.deleted_at is null
         and a.status = 'APPROVED' and not p.suspended
         for share of p;
      if not found then
        v_reason := 'PHARMACIST_UNAVAILABLE';
      elsif v_hold.starts_at - interval '1 hour' <= v_now then
        v_reason := 'SLOT_TAKEN';
      elsif exists (select 1 from public.consultation_slot_holds h
                     where h.payment_id <> v_pay.id and h.pharmacist_id = v_pay.pharmacist_id
                       and h.released_at is null and h.expires_at > v_now
                       and tstzrange(h.starts_at, h.ends_at) && tstzrange(v_hold.starts_at, v_hold.ends_at)) then
        -- Khung đang được người khác giữ còn hiệu lực: giữ hết hạn của ta không được lấy lại (D6).
        v_reason := 'SLOT_TAKEN';
      else
        -- Khi trigger §4 có mặt, quét này hoàn tiền cho lịch quá hạn của bệnh nhân khác; cron quét cùng lúc
        -- có thể deadlock — Postgres huỷ một bên, BE thử lại.
        update public.consultation_bookings set status = 'EXPIRED'
         where pharmacist_id = v_pay.pharmacist_id and status = 'REQUESTED' and expires_at <= v_now;
        select count(*) into v_count from public.consultation_bookings b
         where b.patient_id = v_pay.patient_id and b.ends_at > v_now
           and dfoi_consultation.booking_status(b, v_now) in ('REQUESTED', 'CONFIRMED');
        if v_count >= 3 then
          v_reason := 'REQUEST_FAILED';
        else
          begin
            insert into public.consultation_bookings (patient_id, pharmacist_id, starts_at, ends_at, topic, request_note,
                                                      expires_at, created_at)
            values (v_pay.patient_id, v_pay.pharmacist_id, v_hold.starts_at, v_hold.ends_at, v_pay.request->>'topic',
                    v_pay.request->>'requestNote', least(v_now + interval '24 hours', v_hold.starts_at - interval '1 hour'), v_now)
            returning * into v_b;
          exception when exclusion_violation then
            v_reason := 'SLOT_TAKEN';
          end;
          if v_reason is null then
            update public.payments set booking_id = v_b.id, updated_at = now() where id = v_pay.id;
            v_out := v_out || jsonb_build_object('bookingId', v_b.id, 'notify', jsonb_build_object(
              'token', (select u.fcm_token from public.users u where u.id = v_pay.pharmacist_id and u.deleted_at is null),
              'type', 'BOOKING_REQUESTED',
              'patientName', (select u.full_name from public.users u where u.id = v_pay.patient_id),
              'startsAt', v_b.starts_at));
          end if;
        end if;
      end if;
    end if;
  end if;

  if v_reason is not null then
    perform private.request_refund(v_pay.id, v_reason, null);
    v_out := v_out || jsonb_build_object('refundReason', v_reason);
  end if;
  return v_out;
end;
$function$;

-- ---- Nhận: yêu cầu trả phí thì gắn dược sĩ vào thanh toán thay vì trừ lượt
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
  else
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
  end if;
  update public.plan_call_requests set status = 'ACCEPTED', accepted_by = p_actor, session_id = v_session,
         closed_at = v_now, close_reason = 'ACCEPTED'
   where id = r.id and status = 'OPEN' returning * into r;
  if not found then
    raise exception 'conflict: already taken';
  end if;
  return jsonb_build_object('accepted', true, 'sessionId', v_session, 'request', private.plan_request_dto(r, v_now),
    'source', coalesce(v_quota ->> 'source', 'PAID'), 'callMinutes', v_quota -> 'callMinutes',
    'patientTokens', private.user_push_tokens(r.patient_id));
end;
$function$;

-- ---- Hộp của dược sĩ: tệp của yêu cầu trả phí nằm ở thanh toán (085), đếm cả chúng
create or replace function public.plan_call_pending(p_actor uuid, p_limit integer default 50)
returns jsonb language plpgsql stable security definer set search_path = '' as $function$
declare
  v_now timestamptz := now();
begin
  if not private.plan_pharmacist_ok(p_actor, false) then
    raise exception 'forbidden: approved non-suspended pharmacist required';
  end if;
  if not private.plan_pharmacist_ok(p_actor, true) then
    return jsonb_build_object('serverNow', v_now, 'items', '[]'::jsonb);
  end if;
  return jsonb_build_object('serverNow', v_now, 'items', coalesce((
    select jsonb_agg(private.plan_request_dto(r, v_now) || jsonb_build_object(
             'patientName', u.full_name, 'patientAvatarUrl', u.avatar_url, 'direct', r.pharmacist_id is not null,
             'attachmentCount', (select count(*) from public.consultation_attachments a
                                  where a.plan_request_id = r.id
                                     or a.payment_id = (select p.id from public.payments p where p.plan_request_id = r.id)),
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
$function$;

-- ---- Đóng mà không ai nhận → hoàn tiền
create or replace function private.plan_request_refund()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_pay uuid;
begin
  if old.status = 'OPEN' and new.status in ('EXPIRED', 'CANCELLED') then
    select id into v_pay from public.payments where plan_request_id = new.id;
    if found then
      perform private.request_refund(v_pay,
        case new.close_reason when 'PATIENT' then 'CANCELLED_BY_PATIENT' else 'EXPIRED' end, null);
    end if;
  end if;
  return null;
end;
$$;
revoke all on function private.plan_request_refund() from public, anon, authenticated;

drop trigger if exists plan_call_requests_refund on public.plan_call_requests;
create trigger plan_call_requests_refund after update of status on public.plan_call_requests
  for each row execute function private.plan_request_refund();

-- Kiểm sau khi chạy (live):
--   select column_name from information_schema.columns where table_name = 'payments' and column_name = 'plan_request_id';
--   select tgname from pg_trigger where tgname = 'plan_call_requests_refund';
--   select pg_get_functiondef('public.plan_call_accept'::regproc) like '%130:%';   -- true
--   select public.create_consultation_payment('<uid bệnh nhân>', null, 'thử', null, null, 'VNPAY');
--     -- code 4004 khi không ai trực; code 0 khi có (huỷ thanh toán đó bằng fail_payment sau khi thử)
