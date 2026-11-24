-- DFOI-443/454. Retire shared quick-match pricing and fee approvals.
-- Preserve existing quick-match payments and archive the fee-request history.
begin;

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
  v_target uuid := p_pharmacist;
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
    -- Older clients can still omit pharmacistId. Pin the selected candidate now
    -- and retain planRequestId in the callback response for those clients.
    select p.user_id into v_target
      from public.pharmacist_profiles p
     where p.user_id <> p_user and private.plan_pharmacist_ok(p.user_id, true)
     order by private.free_consultation_candidate(p) desc, p.consultation_fee_vnd, p.user_id
     limit 1;
  end if;
  select * into v_fee from public.consultation_fee(v_target);
  if not found then
    return jsonb_build_object('code',4004,'httpStatus',409,'message','pharmacist unavailable');
  end if;
  if v_fee.fee_vnd = 0 then
    return jsonb_build_object('code',4205,'httpStatus',409,'message','free consultation does not require payment');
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
    values (p_user, v_target, 'CONSULTATION', coalesce(p_charge_vnd, v_fee.fee_vnd), v_fee.fee_vnd,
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

  elsif v_pay.request->>'quick' = 'true' then
    -- 130: tìm nhanh trả phí. Một bệnh nhân một yêu cầu mở / một phiên ACTIVE (112), kiểm lại vì có thể đổi
    -- trong lúc ở trang cổng; không có ai trực thì hoàn ngay thay vì để chờ rồi hết hạn.
    update public.plan_call_requests set status = 'EXPIRED', closed_at = expires_at, close_reason = 'TIMEOUT'
     where patient_id = v_pay.patient_id and status = 'OPEN' and expires_at <= v_now;
    if exists (select 1 from public.consultation_sessions s where s.patient_id = v_pay.patient_id and s.status = 'ACTIVE')
       or exists (select 1 from public.plan_call_requests r where r.patient_id = v_pay.patient_id and r.status = 'OPEN') then
      v_reason := 'REQUEST_FAILED';
    elsif not exists (select 1 from public.pharmacist_profiles p
                       where p.on_duty is true and p.user_id <> v_pay.patient_id
                         and (v_pay.pharmacist_id is null or p.user_id = v_pay.pharmacist_id)
                         and private.plan_pharmacist_ok(p.user_id, true)) then
      v_reason := 'PHARMACIST_UNAVAILABLE';
    else
      insert into public.plan_call_requests (patient_id, pharmacist_id, created_at, expires_at, topic, request_note)
      values (v_pay.patient_id, v_pay.pharmacist_id, v_now, v_now + interval '5 minutes', v_pay.request->>'topic', v_pay.request->>'requestNote')
      returning id into v_req;
      update public.payments set plan_request_id = v_req, updated_at = now() where id = v_pay.id;
      v_out := v_out || jsonb_build_object('planRequestId', v_req,
        'pharmacistTokens', coalesce((select jsonb_agg(distinct t)
            from public.pharmacist_profiles p
            cross join lateral jsonb_array_elements_text(private.user_push_tokens(p.user_id)) t
           where p.on_duty is true and p.user_id <> v_pay.patient_id and (v_pay.pharmacist_id is null or p.user_id = v_pay.pharmacist_id)
             and private.plan_pharmacist_ok(p.user_id, true)),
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

drop trigger if exists applications_min_fee on public.pharmacist_applications;
drop function if exists public.request_fee_change(integer,text);
drop function if exists public.admin_fee_change_requests(uuid,text,integer,integer);
drop function if exists public.admin_review_fee_change(uuid,uuid,boolean,text);

do $$
begin
  if to_regclass('public.pharmacist_fee_change_requests') is not null then
    alter table public.pharmacist_fee_change_requests set schema private;
    revoke all on private.pharmacist_fee_change_requests from public, anon, authenticated, service_role;
  end if;
end
$$;

alter table public.platform_settings drop column if exists consultation_price_vnd;
notify pgrst, 'reload schema';
commit;
