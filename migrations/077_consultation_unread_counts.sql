-- MANUAL: run after 076. Adds unread message counts by session to the attention summary.
-- Preserves existing per-recipient receipts, reminder outbox and permissions.
begin;
create or replace function public.consultation_attention_api(
  p_operation text,p_actor uuid,p_arguments jsonb default '{}'::jsonb
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  v_now timestamptz := clock_timestamp();
  v_session public.consultation_sessions;
  v_role text;
  v_message boolean := false;
  v_unread jsonb := '{}'::jsonb;
  v_seq bigint;
  v_customer boolean := false;
  v_pharmacist boolean := false;
  v_due boolean := false;
  v_next timestamptz;
  v_items jsonb;
begin
  if p_operation in ('summary','entered') then
    select role into v_role from public.users where id=p_actor and deleted_at is null;
    if not found then
      return jsonb_build_object('code',4007,'httpStatus',403,'message','account unavailable');
    end if;
  elsif p_operation not in ('claim_due','finish_due') then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','unsupported operation');
  end if;
  if p_operation='entered' then
    select * into v_session from public.consultation_sessions
      where id=(p_arguments->>'sessionId')::uuid and p_actor in (patient_id,pharmacist_id);
    if not found then
      return jsonb_build_object('code',4005,'httpStatus',404,'message','session not found');
    end if;
    if v_session.status <> 'ACTIVE' then
      return jsonb_build_object('code',0,'data','{}'::jsonb);
    end if;
    -- The client acknowledges only history actually rendered, never unseen new messages.
    v_seq := (p_arguments->>'sequence')::bigint;
    if v_seq is null or v_seq < 0 or v_seq > coalesce((select max(message_sequence) from public.chat_messages where session_id=v_session.id),0) then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid sequence');
    end if;
    insert into dfoi_consultation.room_receipts(session_id,user_id,seen_sequence)
      values(v_session.id,p_actor,v_seq)
      on conflict(session_id,user_id) do update
      set seen_sequence=greatest(room_receipts.seen_sequence,excluded.seen_sequence);
    return jsonb_build_object('code',0,'data','{}'::jsonb);
  elsif p_operation='summary' then
    -- Attention is recipient-scoped: reading clears only your own indicator.
    select exists(select 1 from public.consultation_bookings b
      where p_actor in (b.patient_id,b.pharmacist_id) and b.status='CONFIRMED'
        and b.starts_at <= v_now and b.ends_at > v_now
        and not exists(select 1 from public.consultation_sessions s where s.id=b.session_id and s.status <> 'ACTIVE')
        and not exists(select 1 from dfoi_consultation.room_receipts r where r.session_id=b.session_id and r.user_id=p_actor)) into v_due;
    select min(b.starts_at) into v_next from public.consultation_bookings b
      where p_actor in (b.patient_id,b.pharmacist_id) and b.status='CONFIRMED' and b.starts_at > v_now
        and not exists(select 1 from public.consultation_sessions s where s.id=b.session_id and s.status <> 'ACTIVE')
        and not exists(select 1 from dfoi_consultation.room_receipts r where r.session_id=b.session_id and r.user_id=p_actor);
    select coalesce(jsonb_object_agg(unread.session_id::text,unread.message_count),'{}'::jsonb)
      into v_unread from (
        select s.id as session_id,count(*) as message_count
        from public.consultation_sessions s
        join public.chat_messages m on m.session_id=s.id
        where p_actor in (s.patient_id,s.pharmacist_id) and s.status='ACTIVE'
          and m.sender_id = case when p_actor=s.patient_id then s.pharmacist_id else s.patient_id end
          and m.message_sequence > coalesce((select r.seen_sequence from dfoi_consultation.room_receipts r
            where r.session_id=s.id and r.user_id=p_actor),0)
        group by s.id
      ) unread;
    v_message := v_unread <> '{}'::jsonb;
    v_customer := v_role <> 'PHARMACIST' and v_message;
    v_pharmacist := v_role = 'PHARMACIST' and (v_message or exists(
      select 1 from public.consultation_sessions s where s.pharmacist_id=p_actor
        and s.status='PENDING' and not dfoi_consultation.request_expired(s.created_at,v_now)));
    return jsonb_build_object('code',0,'data',jsonb_build_object(
      'appointmentDue',v_due,'patientMessage',v_customer,'pharmacistMessage',v_pharmacist,
      'unreadBySession',v_unread,'nextAppointmentAt',v_next,'serverNow',v_now));
  elsif p_operation='claim_due' then
    insert into dfoi_consultation.booking_due_notifications(booking_id,recipient_id)
      select b.id,u.id from public.consultation_bookings b
      cross join lateral (values(b.patient_id),(b.pharmacist_id)) u(id)
      where b.status='CONFIRMED' and b.starts_at <= v_now and b.ends_at > v_now
        and not exists(select 1 from public.consultation_sessions s where s.id=b.session_id and s.status <> 'ACTIVE')
        and not exists(select 1 from dfoi_consultation.room_receipts r where r.session_id=b.session_id and r.user_id=u.id)
      on conflict do nothing;
    with due as (
      select n.booking_id,n.recipient_id from dfoi_consultation.booking_due_notifications n
      join public.consultation_bookings b on b.id=n.booking_id
      join public.users u on u.id=n.recipient_id
      where n.sent_at is null and n.next_attempt_at <= v_now and (n.lease_until is null or n.lease_until <= v_now)
        and b.status='CONFIRMED' and b.starts_at <= v_now and b.ends_at > v_now
        and u.deleted_at is null and coalesce(u.fcm_token,'') <> ''
        and not exists(select 1 from public.consultation_sessions s where s.id=b.session_id and s.status <> 'ACTIVE')
        and not exists(select 1 from dfoi_consultation.room_receipts r where r.session_id=b.session_id and r.user_id=u.id)
      order by b.starts_at,n.booking_id,n.recipient_id limit 10 for update of n skip locked
    ), claimed as (
      update dfoi_consultation.booking_due_notifications n set lease_id=gen_random_uuid(),lease_until=v_now+interval '10 minutes',attempts=attempts+1
      from due where n.booking_id=due.booking_id and n.recipient_id=due.recipient_id returning n.*
    ) select coalesce(jsonb_agg(jsonb_build_object('bookingId',c.booking_id,'recipientId',c.recipient_id,'leaseId',c.lease_id,
      'token',u.fcm_token,'role',case when c.recipient_id=b.pharmacist_id then 'PHARMACIST' else 'PATIENT' end)), '[]'::jsonb)
      into v_items from claimed c join public.users u on u.id=c.recipient_id join public.consultation_bookings b on b.id=c.booking_id;
    return jsonb_build_object('code',0,'data',jsonb_build_object('items',v_items));
  else
    update dfoi_consultation.booking_due_notifications set
      sent_at=case when p_arguments->>'success'='true' then v_now else sent_at end,
      next_attempt_at=v_now+interval '1 minute',lease_id=null,lease_until=null
      where booking_id=(p_arguments->>'bookingId')::uuid and recipient_id=(p_arguments->>'recipientId')::uuid
        and lease_id=(p_arguments->>'leaseId')::uuid and sent_at is null;
    return jsonb_build_object('code',0,'data','{}'::jsonb);
  end if;
end $$;
revoke all on function public.consultation_attention_api(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.consultation_attention_api(text,uuid,jsonb) to service_role;
commit;
