-- Patient avatars for existing authorized consultation, booking, inbox and EMR reads.
-- Apply after 121 and 122. Existing ownership checks and grants are preserved.

begin;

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
    'patientAvatarUrl', case when pu.deleted_at is null then pu.avatar_url end,
    'pharmacistId', p.pharmacist_id, 'pharmacistName', hu.full_name,
    'pharmacistAvatarUrl', case when hu.deleted_at is null then hu.avatar_url end,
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

create or replace function dfoi_consultation.pharmacist_request_api(p_operation text,p_actor uuid,p_arguments jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  v_now timestamptz;
  v_limit integer := coalesce((p_arguments->>'limit')::integer,20);
  v_after_time timestamptz := (p_arguments->>'afterCreatedAt')::timestamptz;
  v_after_id uuid := (p_arguments->>'afterId')::uuid;
  v_id uuid := (p_arguments->>'id')::uuid;
  v_profile public.pharmacist_profiles;
  v_session public.consultation_sessions;
  v_items jsonb;
  v_cursor jsonb;
  v_status text;
begin
  if p_operation not in ('pending','accept','reject') or v_limit < 1 or v_limit > 100
    or (v_after_time is null) <> (v_after_id is null) then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid inbox arguments');
  end if;
  -- Current persisted authorization, held through transition. No editable/stale JWT role claims.
  -- SHARE locks serialize duty/suspension/deletion/approval changes with this decision.
  select p.* into v_profile from public.pharmacist_profiles p
    join public.users u on u.id=p.user_id
    join public.pharmacist_applications a on a.id=p.application_id and a.user_id=p.user_id
    where p.user_id=p_actor and u.role='PHARMACIST' and u.deleted_at is null and a.status='APPROVED'
    for share of p,u,a;
  if not found or v_profile.suspended is distinct from false then
    return jsonb_build_object('code',4009,'httpStatus',403,'message','approved non-suspended pharmacist required');
  end if;

  if p_operation='pending' then
    v_now := clock_timestamp();
    with page as (
      select s.id,s.patient_id,s.topic,s.request_note,s.created_at,u.full_name, case when u.deleted_at is null then u.avatar_url end as avatar_url
      from public.consultation_sessions s join public.users u on u.id=s.patient_id
      where s.pharmacist_id=p_actor and s.status='PENDING'
        and not dfoi_consultation.request_expired(s.created_at,v_now)
        and (v_after_time is null or (s.created_at,s.id) > (v_after_time,v_after_id))
      order by s.created_at,s.id limit v_limit+1
    ), numbered as (select *,row_number() over(order by created_at,id) n from page)
    select coalesce(jsonb_agg(jsonb_build_object('id',id,'patientId',patient_id,'patientName',full_name,'patientAvatarUrl',avatar_url,
      'topic',topic,'requestNote',request_note,'createdAt',created_at,'expiresAt',created_at+interval '15 minutes',
      'waitingSeconds',greatest(0,floor(extract(epoch from (v_now-created_at)))::bigint))
      order by created_at,id) filter(where n<=v_limit),'[]'::jsonb),
      case when count(*)>v_limit then
        (jsonb_agg(jsonb_build_object('createdAt',created_at,'id',id) order by created_at,id)->(v_limit-1)) end
      into v_items,v_cursor from numbered;
    return jsonb_build_object('code',0,'httpStatus',200,'message','OK','data',
      jsonb_build_object('items',v_items,'nextCursor',v_cursor,'serverNow',v_now));
  end if;

  -- Ownership in lock predicate: foreign/missing IDs have the same409 without any state disclosure.
  select * into v_session from public.consultation_sessions
    where id=v_id and pharmacist_id=p_actor for update;
  if not found then
    return jsonb_build_object('code',4010,'httpStatus',409,'message','request no longer available');
  end if;
  v_now := clock_timestamp(); -- AFTER both authorization and session locks, never transaction start time
  if v_session.status='PENDING' and dfoi_consultation.request_expired(v_session.created_at,v_now) then
    update public.consultation_sessions set status='EXPIRED',ended_at=created_at+interval '15 minutes'
      where id=v_id and pharmacist_id=p_actor and status='PENDING' returning * into v_session;
    insert into dfoi_consultation.request_events(session_id,recipient_id,recipient_role,status)
      values(v_id,v_session.patient_id,'PATIENT','EXPIRED'),(v_id,p_actor,'PHARMACIST','EXPIRED')
      on conflict do nothing;
  end if;
  if v_session.status<>'PENDING' then
    -- Return conflict so durable expiry/events COMMIT instead of rolling back on a raised exception.
    return jsonb_build_object('code',4010,'httpStatus',409,'message','request no longer available');
  end if;
  -- Huy's explicit policy2026-10-11: accepting existing requests requires current On Duty.
  -- Viewing/rejecting does not switch duty and remains available Off Duty.
  if p_operation='accept' and v_profile.on_duty is distinct from true then
    return jsonb_build_object('code',4011,'httpStatus',409,'message','On Duty required to accept');
  end if;
  v_status := case when p_operation='accept' then 'ACTIVE' else 'REJECTED' end;
  update public.consultation_sessions set status=v_status,
    accepted_at=case when v_status='ACTIVE' then v_now else null end,
    ended_at=case when v_status='REJECTED' then v_now else null end,
    ended_by=case when v_status='REJECTED' then p_actor else null end
    where id=v_id and pharmacist_id=p_actor and status='PENDING'
      and not dfoi_consultation.request_expired(created_at,v_now)
    returning * into v_session;
  if not found then
    return jsonb_build_object('code',4010,'httpStatus',409,'message','request no longer available');
  end if;
  -- Unique(session_id,recipient_id,status) plus conditional update: ONE logical patient event.
  -- Unexpected event conflict rolls back the decision rather than claiming an event was newly created.
  insert into dfoi_consultation.request_events(session_id,recipient_id,recipient_role,status)
    values(v_id,v_session.patient_id,'PATIENT',v_status);
  return jsonb_build_object('code',0,'httpStatus',200,'message','OK','data',
    jsonb_build_object('session',dfoi_consultation.session_dto(v_session,v_now),'serverNow',v_now));
end;
$$;

create or replace function public.consult_emr(p_actor uuid, p_session uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.consultation_sessions%rowtype;
  result jsonb;
begin
  select * into s from public.consultation_sessions where id = p_session;
  if not found then raise exception 'not found: session'; end if;
  if s.pharmacist_id is distinct from p_actor then raise exception 'forbidden: not the session pharmacist'; end if;
  if s.status is distinct from 'ACTIVE' then raise exception 'forbidden: session is not active'; end if;

  insert into public.emr_access_logs (pharmacist_id, patient_id, session_id)
  values (p_actor, s.patient_id, s.id);

  select jsonb_build_object(
    'patient', jsonb_build_object(
      'id', u.id, 'full_name', u.full_name,
      'avatar_url', case when u.deleted_at is null then u.avatar_url end, 'date_of_birth', hp.date_of_birth, 'gender', hp.gender,
      'blood_type', hp.blood_type, 'height_cm', hp.height_cm, 'weight_kg', hp.weight_kg),
    'allergies', case when jsonb_typeof(hp.medical_data -> 'allergies') = 'array' then hp.medical_data -> 'allergies' else '[]'::jsonb end,
    -- S10 writes medical_data.chronic, the health-record screen writes chronic_conditions: return both.
    'chronic_conditions',
      (case when jsonb_typeof(hp.medical_data -> 'chronic_conditions') = 'array' then hp.medical_data -> 'chronic_conditions' else '[]'::jsonb end)
      || (case when jsonb_typeof(hp.medical_data -> 'chronic') = 'array' then hp.medical_data -> 'chronic' else '[]'::jsonb end),
    'vitals', coalesce((
      select jsonb_agg(jsonb_build_object(
        'metric_type', v.metric_type, 'systolic', v.systolic, 'diastolic', v.diastolic,
        'heart_rate', v.heart_rate, 'glucose_value', v.glucose_value, 'glucose_context', v.glucose_context,
        'insulin_units', v.insulin_units, 'measured_at', v.measured_at) order by v.metric_type)
      from (select distinct on (metric_type) * from public.vital_readings
            where user_id = s.patient_id order by metric_type, measured_at desc) v), '[]'::jsonb),
    'medications', coalesce((
      select jsonb_agg(jsonb_build_object(
        'name', m.name, 'dosage', m.dosage, 'instructions', m.instructions, 'times', m.times) order by m.name)
      from (select coalesce(p.custom_medicine_name, d.ten_thuoc) as name, p.dosage, p.instructions,
                   coalesce((select jsonb_agg(to_char(ms.reminder_time, 'HH24:MI') order by ms.reminder_time)
                             from public.medication_schedules ms where ms.plan_id = p.id), '[]'::jsonb) as times
            from public.medication_plans p
            left join public.commercial_drugs d on d.id = p.commercial_drug_id
            where p.patient_id = s.patient_id and p.status = 'ACTIVE'
              and (now() at time zone 'Asia/Ho_Chi_Minh')::date between p.start_date and p.end_date) m), '[]'::jsonb)
  ) into result
  from public.users u
  left join public.health_profiles hp on hp.user_id = u.id
  where u.id = s.patient_id;

  if result is null then raise exception 'not found: patient'; end if;
  return result;
end $$;

commit;
