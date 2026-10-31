-- 084 · Lịch sử tư vấn và biên nhận cho cả hai vai (DFOI-310). Chạy sau 083. Chạy lại được.
--
-- D15: app đọc thẳng qua ba RPC này (security definer, danh tính chỉ từ auth.uid(), không nhận user id) thay
-- cho một endpoint BE: cùng một bảo đảm phía máy chủ. Người nhà không thấy gì của nhau (310 AC6).
-- Chỉ thanh toán đã trả mới có trong lịch sử (BR-new-17). Mọi số là số đã chụp lúc trả / lúc chốt
-- (payments.list_price_vnd, multiplier; details của hoá đơn): đổi giá về sau không đổi lịch sử (AC5).
-- Gọi trong SQL editor thì auth.uid() là null nên luôn rỗng — kiểm bằng JWT thật.

begin;

-- Một thẻ lịch sử. Gọi từ hai hàm dưới, sau khi đã kiểm người gọi.
create or replace function private.history_item(p_payment uuid, p_role text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $fn$
  select jsonb_build_object(
    'paymentId', p.id, 'paidAt', p.paid_at,
    'counterpart', jsonb_build_object('id', u.id, 'name', u.full_name, 'avatarUrl', u.avatar_url),
    'tier', p.tier, 'multiplier', p.multiplier, 'feeVnd', p.list_price_vnd, 'amountPaidVnd', p.amount, 'gateway', p.gateway,
    -- ponytail: kênh chỉ có từ hoá đơn (phiên đã chốt); phiên đang chạy / đã hoàn hiện không kênh.
    'channels', coalesce(i.details -> 'channels', '[]'::jsonb),
    'startedAt', coalesce(s.accepted_at, b.starts_at), 'endedAt', s.ended_at,
    'durationSeconds', case when s.ended_at is not null and s.accepted_at is not null
                            then extract(epoch from s.ended_at - s.accepted_at)::integer end,
    'sessionId', s.id, 'bookingId', b.id, 'sessionStatus', s.status, 'bookingStatus', b.status,
    'moneyStatus', case
        when p_role = 'PHARMACIST' and exists (select 1 from public.pharmacist_earnings r
                                                where r.payment_id = p.id and r.kind = 'REVERSAL') then 'REVERSED'
        when p.status = 'SETTLED' then 'SETTLED'
        when p.status = 'REFUND_PENDING' then 'REFUNDING'
        when p.status = 'REFUNDED' and p.refund_reason = 'COMPLAINT' then 'REFUNDED_COMPLAINT'
        when p.status = 'REFUNDED' then 'REFUNDED'
        else 'HELD' end,
    'refundReason', p.refund_reason, 'refundedAt', p.refunded_at, 'complaintReference', rp.reference,
    'invoiceId', i.id, 'invoiceReference', i.reference,
    'payoutId', case when p_role = 'PHARMACIST' then po.id end,
    'payoutStatus', case when p_role = 'PHARMACIST' then po.status end,
    'payoutPaidAt', case when p_role = 'PHARMACIST' then po.paid_at end)
  from public.payments p
  left join public.users u on u.id = case when p_role = 'PATIENT' then p.pharmacist_id else p.patient_id end
  left join public.consultation_bookings b on b.id = p.booking_id
  left join public.consultation_sessions s on s.id = coalesce(p.session_id, b.session_id)
  left join public.consultation_invoices i on i.payment_id = p.id
  left join public.reports rp on rp.id = p.refund_report_id
  left join public.pharmacist_earnings e on e.payment_id = p.id and e.kind = 'CONSULTATION'
  left join public.pharmacist_payouts po on po.id = e.payout_id
  where p.id = p_payment;
$fn$;
revoke execute on function private.history_item(uuid, text) from public, anon, authenticated;

-- Danh sách, mới nhất trước. p_before: con trỏ là paidAt của thẻ cuối trang trước (nextBefore).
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
  select coalesce(jsonb_agg(private.history_item(x.id, p_role) order by x.paid_at desc, x.id desc), '[]'::jsonb)
    into v_items
    from (select p.id, p.paid_at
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
             -- ponytail: con trỏ chỉ theo paid_at; hai thanh toán trùng đúng micro giây thì trang sau bỏ sót một.
             and (p_before is null or p.paid_at < p_before)
           order by p.paid_at desc, p.id desc
           limit v_n) x;
  return jsonb_build_object('items', v_items,
    'nextBefore', case when jsonb_array_length(v_items) = v_n then v_items -> (v_n - 1) -> 'paidAt' end);
end;
$fn$;

-- Một biên nhận. null khi người gọi không phải người trả hay dược sĩ của phiên (app hiện "không tìm thấy").
create or replace function public.consultation_history_item(p_payment uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  v_uid  uuid := auth.uid();
  v_p    public.payments%rowtype;
  v_inv  public.consultation_invoices%rowtype;
  v_role text;
  v_item jsonb;
begin
  select * into v_p from public.payments
   where id = p_payment and purpose = 'CONSULTATION' and paid_at is not null
     and status in ('PAID', 'SETTLED', 'REFUND_PENDING', 'REFUNDED');
  if not found then
    return null;
  end if;
  if v_p.patient_id = v_uid then
    v_role := 'PATIENT';
  elsif v_p.pharmacist_id = v_uid and (v_p.session_id is not null or v_p.booking_id is not null) then
    v_role := 'PHARMACIST';
  else
    return null;
  end if;
  select * into v_inv from public.consultation_invoices where payment_id = v_p.id;
  v_item := private.history_item(v_p.id, v_role);
  return v_item || jsonb_build_object(
    'role', v_role,
    'breakdown', jsonb_strip_nulls(jsonb_build_object(
      'baseFeeVnd', round(v_p.list_price_vnd / v_p.multiplier)::integer,   -- cùng công thức với hoá đơn của 082
      'multiplier', v_p.multiplier, 'feeVnd', v_p.list_price_vnd,
      'paid', jsonb_build_object('at', v_p.paid_at, 'gateway', v_p.gateway, 'gatewayRef', v_p.gateway_txn_id),
      'refund', case when v_p.status in ('REFUND_PENDING', 'REFUNDED') then jsonb_build_object(
          'at', v_p.refunded_at, 'destination', v_p.gateway, 'reason', v_p.refund_reason,
          'complaintReference', v_item ->> 'complaintReference', 'gatewayRef', v_p.refund_gateway_ref,
          'done', v_p.status = 'REFUNDED') end,
      'finalPaidVnd', case when v_p.status = 'REFUNDED' then 0 else v_p.amount end,
      -- Phần của dược sĩ: nguyên số trong hoá đơn, không tính lại (BR-new-18).
      'commissionRate', case when v_role = 'PHARMACIST' then v_inv.details -> 'commissionRate' end,
      'commissionVnd', case when v_role = 'PHARMACIST' then v_inv.details -> 'commissionVnd' end,
      'netVnd', case when v_role = 'PHARMACIST' then v_inv.details -> 'netVnd' end)),
    'invoice', case when v_inv.id is not null then to_jsonb(v_inv) end,
    'canRate', v_role = 'PATIENT' and v_p.status = 'SETTLED' and coalesce((select s.status = 'COMPLETED' and s.rated_at is null
                                                  from public.consultation_sessions s
                                                 where s.id = (v_item ->> 'sessionId')::uuid), false));
end;
$fn$;

-- Tổng tháng (giờ VN). Bệnh nhân: theo tháng trả tiền, bằng tổng các thẻ. Dược sĩ: sổ thu nhập của tháng.
create or replace function public.consultation_history_totals(p_role text, p_month date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  v_uid  uuid := auth.uid();
  v_m    date := date_trunc('month', coalesce(p_month, (now() at time zone 'Asia/Ho_Chi_Minh')::date))::date;
  v_from timestamptz := v_m::timestamp at time zone 'Asia/Ho_Chi_Minh';
  v_rate numeric;
  v_a    bigint;
  v_b    bigint;
begin
  if p_role = 'PATIENT' then
    select coalesce(sum(list_price_vnd) filter (where status in ('PAID', 'SETTLED')), 0),
           coalesce(sum(list_price_vnd) filter (where status in ('REFUND_PENDING', 'REFUNDED')), 0)
      into v_a, v_b
      from public.payments
     where purpose = 'CONSULTATION' and patient_id = v_uid and paid_at >= v_from and paid_at < v_from + interval '1 month';
    return jsonb_build_object('month', v_m, 'spentVnd', v_a, 'refundedVnd', v_b);
  elsif p_role = 'PHARMACIST' then
    select coalesce(sum(amount_vnd), 0) into v_a
      from public.pharmacist_earnings where pharmacist_id = v_uid and earned_month = v_m;
    select commission_rate into v_rate from public.platform_settings;
    v_rate := coalesce(v_rate, 0.3);
    v_b := round(greatest(v_a, 0) * v_rate)::bigint;               -- như claim_due_payouts của 083
    return jsonb_build_object('month', v_m, 'earnedVnd', v_a, 'commissionRate', v_rate,
      'commissionVnd', v_b, 'netVnd', v_a - v_b);
  end if;
  raise exception 'invalid: role';
end;
$fn$;

do $$
declare f text;
begin
  foreach f in array array['consultation_history(text, text, date, timestamptz, integer)',
                           'consultation_history_item(uuid)', 'consultation_history_totals(text, date)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
commit;
