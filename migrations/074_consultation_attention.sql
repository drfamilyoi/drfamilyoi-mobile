-- MANUAL deployment. New objects only; existing booking/chat RPCs are unchanged.
-- Run in Supabase SQL Editor, then deploy backend/mobile and schedule the job
-- using 075_consultation_attention_cron.sql. Never expose this RPC to client roles.
begin;
create table if not exists dfoi_consultation.room_receipts (
  session_id uuid not null references public.consultation_sessions(id) on delete cascade,
  user_id uuid not null references public.users(id) on delete cascade,
  seen_sequence bigint not null default 0 check (seen_sequence >= 0),
  entered_at timestamptz not null default now(),
  primary key (session_id,user_id)
);
create table if not exists dfoi_consultation.booking_due_notifications (
  booking_id uuid not null references public.consultation_bookings(id) on delete cascade,
  recipient_id uuid not null references public.users(id) on delete cascade,
  lease_id uuid,
  lease_until timestamptz,
  next_attempt_at timestamptz not null default now(),
  sent_at timestamptz,
  attempts integer not null default 0,
  primary key (booking_id,recipient_id)
);
alter table dfoi_consultation.room_receipts enable row level security;
alter table dfoi_consultation.booking_due_notifications enable row level security;
revoke all on dfoi_consultation.room_receipts,dfoi_consultation.booking_due_notifications from public,anon,authenticated;

create or replace function public.consultation_attention_api(
  p_operation text,p_actor uuid,p_arguments jsonb default '{}'::jsonb
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  v_now timestamptz := clock_timestamp();
  v_session public.consultation_sessions;
  v_id uuid;
  v_seq bigint;
  v_customer boolean := false;
  v_pharmacist boolean := false;
  v_due boolean := false;
  v_next timestamptz;
  v_items jsonb;
begin
  if p_operation in ('summary','entered') then
    if p_actor is null or not exists(select 1 from public.users where id=p_actor and deleted_at is null) then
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
    -- Each appointment is cleared only after BOTH participants enter its actual room.
    select exists(select 1 from public.consultation_bookings b
      where p_actor in (b.patient_id,b.pharmacist_id) and b.status='CONFIRMED'
        and b.starts_at <= v_now and b.ends_at > v_now
        and not exists(select 1 from public.consultation_sessions s where s.id=b.session_id and s.status='COMPLETED')
        and not (exists(select 1 from dfoi_consultation.room_receipts r where r.session_id=b.session_id and r.user_id=b.patient_id)
             and exists(select 1 from dfoi_consultation.room_receipts r where r.session_id=b.session_id and r.user_id=b.pharmacist_id))) into v_due;
    select min(b.starts_at) into v_next from public.consultation_bookings b
      where p_actor in (b.patient_id,b.pharmacist_id) and b.status='CONFIRMED' and b.starts_at > v_now
        and not exists(select 1 from public.consultation_sessions s where s.id=b.session_id and s.status='COMPLETED')
        and not (exists(select 1 from dfoi_consultation.room_receipts r where r.session_id=b.session_id and r.user_id=b.patient_id)
             and exists(select 1 from dfoi_consultation.room_receipts r where r.session_id=b.session_id and r.user_id=b.pharmacist_id));
    select exists(select 1 from public.consultation_sessions s
      where s.pharmacist_id=p_actor and ((s.status='PENDING' and not dfoi_consultation.request_expired(s.created_at,v_now)) or (s.status='ACTIVE' and (
        -- Accepted text requests remain flagged until both have opened the room.
        (not exists(select 1 from public.consultation_bookings b where b.session_id=s.id)
          and (not exists(select 1 from dfoi_consultation.room_receipts r where r.session_id=s.id and r.user_id=s.patient_id)
            or not exists(select 1 from dfoi_consultation.room_receipts r where r.session_id=s.id and r.user_id=s.pharmacist_id)))
        or exists(select 1 from public.chat_messages m where m.session_id=s.id and m.sender_id=s.patient_id
          and m.message_sequence > least(
            coalesce((select r.seen_sequence from dfoi_consultation.room_receipts r where r.session_id=s.id and r.user_id=s.patient_id),0),
            coalesce((select r.seen_sequence from dfoi_consultation.room_receipts r where r.session_id=s.id and r.user_id=s.pharmacist_id),0)))
      )))) into v_pharmacist;
    return jsonb_build_object('code',0,'data',jsonb_build_object(
      'appointmentDue',v_due,'pharmacistMessage',v_pharmacist,
      'nextAppointmentAt',v_next,'serverNow',v_now));
  elsif p_operation='claim_due' then
    insert into dfoi_consultation.booking_due_notifications(booking_id,recipient_id)
      select b.id,u.id from public.consultation_bookings b
      cross join lateral (values(b.patient_id),(b.pharmacist_id)) u(id)
      where b.status='CONFIRMED' and b.starts_at <= v_now and b.ends_at > v_now
        and not exists(select 1 from public.consultation_sessions s where s.id=b.session_id and s.status='COMPLETED')
        and not (exists(select 1 from dfoi_consultation.room_receipts r where r.session_id=b.session_id and r.user_id=b.patient_id)
             and exists(select 1 from dfoi_consultation.room_receipts r where r.session_id=b.session_id and r.user_id=b.pharmacist_id))
      on conflict do nothing;
    with due as (
      select n.booking_id,n.recipient_id from dfoi_consultation.booking_due_notifications n
      join public.consultation_bookings b on b.id=n.booking_id
      join public.users u on u.id=n.recipient_id
      where n.sent_at is null and n.next_attempt_at <= v_now and (n.lease_until is null or n.lease_until <= v_now)
        and b.status='CONFIRMED' and b.starts_at <= v_now and b.ends_at > v_now
        and u.deleted_at is null and coalesce(u.fcm_token,'') <> ''
        and not exists(select 1 from public.consultation_sessions s where s.id=b.session_id and s.status='COMPLETED')
        and not (exists(select 1 from dfoi_consultation.room_receipts r where r.session_id=b.session_id and r.user_id=b.patient_id)
             and exists(select 1 from dfoi_consultation.room_receipts r where r.session_id=b.session_id and r.user_id=b.pharmacist_id))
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
