begin;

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
    'canJoin', p.status <> 'CANCELLED' and (p.session_id is not null
      or (p.status = 'CONFIRMED' and p_now >= p.starts_at - interval '5 minutes' and p_now < p.ends_at))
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
    'payment', (select jsonb_build_object('status', pm.status, 'amountVnd', pm.amount,
                'refundSimulated', pm.refund_gateway_ref like 'SBRF-%')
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

create or replace function private.mark_simulated_payment_event() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_order uuid;
  v_simulated boolean;
begin
  select order_id, refund_gateway_ref like 'SBRF-%' into v_order, v_simulated
    from public.payments where id = new.payment_id;
  new.data := coalesce(new.data, '{}'::jsonb) ||
    jsonb_strip_nulls(jsonb_build_object('simulated', v_simulated, 'orderId', v_order));
  return new;
end;
$$;
revoke all on function private.mark_simulated_payment_event() from public, anon, authenticated;
drop trigger if exists mark_simulated_payment_event on public.payment_events;
create trigger mark_simulated_payment_event before insert on public.payment_events
  for each row when (new.type = 'PAYMENT_REFUNDED') execute function private.mark_simulated_payment_event();
commit;

-- Kiểm: select data->>'simulated' from public.payment_events where type = 'PAYMENT_REFUNDED' order by created_at desc limit 5;
