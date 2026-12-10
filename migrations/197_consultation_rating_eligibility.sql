begin;

create or replace function private.can_rate_consultation(s public.consultation_sessions)
returns boolean language sql stable security definer set search_path = '' as $$
  select s.status = 'COMPLETED' and s.rating is null and s.order_id is null and s.prescription_purchase_id is null
    and not exists (select 1 from public.payments p where p.session_id = s.id
      and p.purpose = 'CONSULTATION' and p.status <> 'SETTLED')
    and (not exists (select 1 from public.consultation_bookings b where b.session_id = s.id)
      or private.pharmacist_took_part(s.id));
$$;
revoke all on function private.can_rate_consultation(public.consultation_sessions) from public, anon, authenticated;
grant execute on function private.can_rate_consultation(public.consultation_sessions) to service_role;

create or replace function public.consult_rate(p_actor uuid, p_session uuid, p_rating int, p_feedback text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.consultation_sessions;
  v_feedback text := nullif(btrim(coalesce(p_feedback, '')), '');
  v_avg numeric;
  v_count int;
begin
  if p_rating is null or p_rating not between 1 and 5 or char_length(v_feedback) > 1000 then
    raise exception 'invalid: rating must be 1-5, comment at most 1000 characters';
  end if;
  select * into s from public.consultation_sessions where id = p_session for update;
  if not found or p_actor is distinct from s.patient_id then
    raise exception 'forbidden: only the patient rates a consultation';
  end if;
  if s.status <> 'COMPLETED' then
    raise exception 'conflict: PAY_001 consultation not completed';
  end if;
  if s.rating is not null then
    raise exception 'conflict: already rated';
  end if;
  if not private.can_rate_consultation(s) then
    raise exception 'conflict: phiên tư vấn không đủ điều kiện đánh giá';
  end if;
  -- Khoá hàng của dược sĩ TRƯỚC khi đếm: hai lượt đánh giá song song cho cùng dược sĩ phải đếm
  -- lần lượt, không thì lượt sau ghi đè điểm thiếu lượt trước.
  perform 1 from public.users u where u.id = s.pharmacist_id for no key update;
  update public.consultation_sessions set rating = p_rating, feedback = v_feedback, rated_at = clock_timestamp()
    where id = p_session;
  select round(avg(c.rating)::numeric, 2), count(*)::int into v_avg, v_count
    from public.consultation_sessions c where c.pharmacist_id = s.pharmacist_id and c.rating is not null;
  update public.users u set rating_avg = v_avg, rating_count = v_count where u.id = s.pharmacist_id;
  return jsonb_build_object('sessionId', p_session, 'rating', p_rating, 'ratingAvg', v_avg, 'ratingCount', v_count);
end $$;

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
    'rating', s.rating, 'feedback', s.feedback, 'canRate', private.can_rate_consultation(s));
$$;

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
    'canRate', v_role = 'PATIENT' and coalesce((select private.can_rate_consultation(s)
                                                  from public.consultation_sessions s
                                                 where s.id = (v_item ->> 'sessionId')::uuid), false));
end;
$fn$;

notify pgrst, 'reload schema';
commit;

-- Kiểm: select id, private.can_rate_consultation(s) from public.consultation_sessions s where status = 'COMPLETED' limit 5;
