-- DFOI-237: applied by Huy2026-10-11; hosted verification PASS. Do not rerun on that database.
-- For a new environment apply once AFTER063 and064_preflight.sql.
-- Incremental: preserves063 request/create/cancel/expiry/lease operations and all client restrictions.
begin;
-- Guard the checked063 predecessor before this single-apply migration.
-- Fingerprints match checked-in063 bodies (line endings/outer whitespace normalized).
-- STOP on failure: do not overwrite unknown hosted routines or rerun063.
do $$
begin
  if not exists (select 1 from pg_proc p where p.oid=to_regprocedure('dfoi_consultation.request_api(text,uuid,jsonb)') and md5(btrim(replace(p.prosrc,chr(13),''),E' \n\t\r'))='fbb01ff311971f872d50560301f80cc1') then raise exception 'DFOI-237: unknown or missing 063 function dfoi_consultation.request_api; stop and review'; end if;
  if not exists (select 1 from pg_proc p where p.oid=to_regprocedure('dfoi_consultation.session_dto(public.consultation_sessions,timestamp with time zone)') and md5(btrim(replace(p.prosrc,chr(13),''),E' \n\t\r'))='bfd47b861386bf0c40c61846d9a4a825') then raise exception 'DFOI-237: unknown or missing 063 function dfoi_consultation.session_dto; stop and review'; end if;
  if not exists (select 1 from pg_proc p where p.oid=to_regprocedure('public.consultation_request_api(text,uuid,jsonb)') and md5(btrim(replace(p.prosrc,chr(13),''),E' \n\t\r'))='b08b0d04824c562e0e69d58e0f288bc2') then raise exception 'DFOI-237: unknown or missing 063 function public.consultation_request_api; stop and review'; end if;
  if to_regclass('dfoi_consultation.request_events') is null then
    raise exception 'DFOI-237: migration063 outbox missing';
  end if;
  if has_function_privilege('anon','public.consultation_request_api(text,uuid,jsonb)','EXECUTE')
    or has_function_privilege('authenticated','public.consultation_request_api(text,uuid,jsonb)','EXECUTE')
    or not has_function_privilege('service_role','public.consultation_request_api(text,uuid,jsonb)','EXECUTE') then
    raise exception 'DFOI-237: unexpected RPC grants';
  end if;
  if not exists(select 1 from pg_constraint where conrelid='dfoi_consultation.request_events'::regclass
    and conname='request_events_status_check' and contype='c'
    and pg_get_constraintdef(oid) like '%PENDING%' and pg_get_constraintdef(oid) like '%CANCELLED%'
    and pg_get_constraintdef(oid) like '%EXPIRED%' and pg_get_constraintdef(oid) not like '%ACTIVE%') then
    raise exception 'DFOI-237: unexpected outbox status constraint';
  end if;
end $$;

alter table dfoi_consultation.request_events drop constraint request_events_status_check;
alter table dfoi_consultation.request_events add constraint request_events_status_check
  check(status in ('PENDING','CANCELLED','EXPIRED','ACTIVE','REJECTED'));
create index consultation_pharmacist_pending_oldest
  on public.consultation_sessions(pharmacist_id,created_at,id) where status='PENDING';

-- Same deadline as063, including exact-boundary expiry. Shared by DTO and237 checks.
create function dfoi_consultation.request_expired(p_created timestamptz,p_now timestamptz)
returns boolean language sql immutable set search_path='' as $$
  select p_created + interval '15 minutes' <= p_now;
$$;

revoke all on function dfoi_consultation.request_expired(timestamptz,timestamptz)
  from public,anon,authenticated,service_role;

create or replace function dfoi_consultation.session_dto(s public.consultation_sessions, p_now timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('id', s.id, 'patientId', s.patient_id, 'pharmacistId', s.pharmacist_id,
    'patientName', (select u.full_name from public.users u where u.id = s.patient_id),
    'pharmacistName', (select u.full_name from public.users u where u.id = s.pharmacist_id),
    'topic', s.topic, 'requestNote', s.request_note,
    'status', case when s.status = 'PENDING' and dfoi_consultation.request_expired(s.created_at,p_now)
      then 'EXPIRED' else s.status end,
    'createdAt', s.created_at, 'acceptedAt', s.accepted_at,
    'endedAt', case when s.status = 'PENDING' and dfoi_consultation.request_expired(s.created_at,p_now)
      then s.created_at + interval '15 minutes' else s.ended_at end,
    'endedBy', s.ended_by, 'cancelledBy', s.cancelled_by, 'expiresAt', s.created_at + interval '15 minutes');
$$;

create function dfoi_consultation.pharmacist_request_api(p_operation text,p_actor uuid,p_arguments jsonb)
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
      select s.id,s.patient_id,s.topic,s.request_note,s.created_at,u.full_name
      from public.consultation_sessions s join public.users u on u.id=s.patient_id
      where s.pharmacist_id=p_actor and s.status='PENDING'
        and not dfoi_consultation.request_expired(s.created_at,v_now)
        and (v_after_time is null or (s.created_at,s.id) > (v_after_time,v_after_id))
      order by s.created_at,s.id limit v_limit+1
    ), numbered as (select *,row_number() over(order by created_at,id) n from page)
    select coalesce(jsonb_agg(jsonb_build_object('id',id,'patientId',patient_id,'patientName',full_name,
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
revoke all on function dfoi_consultation.pharmacist_request_api(text,uuid,jsonb)
  from public,anon,authenticated;
grant execute on function dfoi_consultation.pharmacist_request_api(text,uuid,jsonb) to service_role;

-- Only063 change below: ACTIVE patient event destination; all prior operation logic retained.
create or replace function dfoi_consultation.request_api(p_operation text, p_actor uuid, p_arguments jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_now timestamptz := clock_timestamp();
  v_limit integer := coalesce((p_arguments->>'limit')::integer, 20);
  v_after uuid := (p_arguments->>'afterId')::uuid;
  v_id uuid := (p_arguments->>'id')::uuid;
  v_session public.consultation_sessions;
  v_pharmacist public.pharmacist_profiles;
  v_target uuid;
  v_role text;
  v_status text := p_arguments->>'status';
  v_items jsonb;
  v_next uuid;
  v_count integer;
  v_code integer := 0;
  v_http integer := 200;
  v_message text := 'OK';
  v_data jsonb;
begin
  if v_limit < 1 or v_limit > 100 then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid limit');
  end if;
  if p_operation in ('directory','create','list','detail','cancel') then
    select u.role into v_role from public.users u where u.id = p_actor and u.deleted_at is null;
    if not found then return jsonb_build_object('code',4007,'httpStatus',403,'message','account unavailable'); end if;
  elsif p_operation not in ('sweep','claim_events','ack_event') then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','unsupported operation');
  end if;

  if p_operation = 'directory' then
    with page as (
      select u.id, u.full_name, p.specialties, coalesce(u.rating_avg,0) rating,
        coalesce(u.rating_count,0) rating_count, p.on_duty
      from public.pharmacist_profiles p join public.users u on u.id = p.user_id
      join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
      where a.status = 'APPROVED' and u.role = 'PHARMACIST' and u.deleted_at is null and not p.suspended
        and (v_after is null or u.id > v_after)
      order by u.id limit v_limit + 1
    ), numbered as (select *, row_number() over(order by id) n from page)
    select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',full_name,'specialties',specialties,
      'rating',rating,'ratingCount',rating_count,'onDuty',on_duty) order by id) filter(where n <= v_limit),'[]'),
      case when count(*) > v_limit then (array_agg(id order by id))[v_limit] end
      into v_items, v_next from numbered;
    v_data := jsonb_build_object('items',v_items,'nextAfterId',v_next,'serverNow',v_now);

  elsif p_operation = 'create' then
    -- Patient role from current database, not stale or user-editable JWT metadata.
    if v_role not in ('PATIENT','USER','HOST','MEMBER') then
      return jsonb_build_object('code',4007,'httpStatus',403,'message','patient account required');
    end if;
    v_target := (p_arguments->>'pharmacistId')::uuid;
    if v_target is null or v_target = p_actor or nullif(btrim(p_arguments->>'topic'),'') is null
      or char_length(btrim(p_arguments->>'topic')) > 200 or char_length(p_arguments->>'requestNote') > 2000 then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid request');
    end if;
    -- Lock profile and approval/user rows: serializes creation with duty/suspension/review changes.
    select p.* into v_pharmacist from public.pharmacist_profiles p
      join public.users u on u.id = p.user_id
      join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
      where p.user_id = v_target and u.role = 'PHARMACIST' and u.deleted_at is null and a.status = 'APPROVED'
      for share of p,u,a;
    if not found or not v_pharmacist.on_duty or v_pharmacist.suspended then
      return jsonb_build_object('code',4004,'httpStatus',409,'message','CONS_009');
    end if;
    v_now := clock_timestamp();
    insert into public.consultation_sessions(patient_id,pharmacist_id,topic,request_note,status,created_at)
      values(p_actor,v_target,btrim(p_arguments->>'topic'),nullif(btrim(p_arguments->>'requestNote'),''),'PENDING',v_now)
      returning * into v_session;
    insert into dfoi_consultation.request_events(session_id,recipient_id,recipient_role,status)
      values(v_session.id,v_target,'PHARMACIST','PENDING');
    v_data := jsonb_build_object('session',dfoi_consultation.session_dto(v_session,v_now),'serverNow',v_now);

  elsif p_operation in ('detail','cancel') then
    select * into v_session from public.consultation_sessions
      where id = v_id and p_actor in (patient_id,pharmacist_id) for update;
    if not found then return jsonb_build_object('code',4005,'httpStatus',404,'message','session not found'); end if;
    if p_operation = 'cancel' and (v_session.patient_id <> p_actor or v_role not in ('PATIENT','USER','HOST','MEMBER')) then
      return jsonb_build_object('code',4007,'httpStatus',403,'message','patient owner required');
    end if;
    v_now := clock_timestamp(); -- evaluate AFTER acquiring row lock, including an expiry crossed while waiting
    if v_session.status = 'PENDING' and v_session.created_at + interval '15 minutes' <= v_now then
      update public.consultation_sessions set status = 'EXPIRED', ended_at = created_at + interval '15 minutes'
        where id = v_id returning * into v_session;
      insert into dfoi_consultation.request_events(session_id,recipient_id,recipient_role,status)
        values(v_id,v_session.patient_id,'PATIENT','EXPIRED'),(v_id,v_session.pharmacist_id,'PHARMACIST','EXPIRED')
        on conflict do nothing;
    end if;
    if p_operation = 'cancel' then
      if v_session.status = 'PENDING' then
        update public.consultation_sessions set status = 'CANCELLED', cancelled_by = p_actor,
          ended_by = p_actor, ended_at = v_now where id = v_id returning * into v_session;
        insert into dfoi_consultation.request_events(session_id,recipient_id,recipient_role,status)
          values(v_id,v_session.pharmacist_id,'PHARMACIST','CANCELLED') on conflict do nothing;
      elsif v_session.status <> 'CANCELLED' then
        -- RETURN a conflict, don't RAISE: the expiry transition/outbox must commit despite refusal.
        return jsonb_build_object('code',4006,'httpStatus',409,'message','request no longer pending');
      end if;
    end if;
    v_data := jsonb_build_object('session',dfoi_consultation.session_dto(v_session,v_now),'serverNow',v_now);

  elsif p_operation = 'list' then
    if v_status is not null and v_status not in ('PENDING','ACTIVE','REJECTED','CANCELLED','EXPIRED','COMPLETED') then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid status');
    end if;
    -- Logical expiry on EVERY read, including filters; durable transition/outbox is performed by detail/cancel/sweep.
    with page as (
      select s as session_row, s.id from public.consultation_sessions s where p_actor in (s.patient_id,s.pharmacist_id)
        and (v_after is null or s.id > v_after)
        and (v_status is null or v_status = case when s.status = 'PENDING' and s.created_at + interval '15 minutes' <= v_now
          then 'EXPIRED' else s.status end)
      order by s.id limit v_limit + 1
    ), numbered as (select id, dfoi_consultation.session_dto(session_row,v_now) dto, row_number() over(order by id) n from page)
    select coalesce(jsonb_agg(dto order by id) filter(where n <= v_limit),'[]'),
      case when count(*) > v_limit then (array_agg(id order by id))[v_limit] end
      into v_items,v_next from numbered;
    v_data := jsonb_build_object('items',v_items,'nextAfterId',v_next,'serverNow',v_now);

  elsif p_operation = 'sweep' then
    with due as (select id from public.consultation_sessions
      where status = 'PENDING' and created_at + interval '15 minutes' <= v_now
      order by created_at,id for update skip locked limit v_limit),
    changed as (update public.consultation_sessions s set status = 'EXPIRED', ended_at = s.created_at + interval '15 minutes'
      from due where s.id = due.id and s.status = 'PENDING' returning s.*),
    events as (insert into dfoi_consultation.request_events(session_id,recipient_id,recipient_role,status)
      select c.id,r.id,r.role,'EXPIRED' from changed c
        cross join lateral (values(c.patient_id,'PATIENT'),(c.pharmacist_id,'PHARMACIST')) r(id,role)
      on conflict do nothing returning id)
    select count(*) into v_count from changed;
    v_data := jsonb_build_object('expired',v_count);

  elsif p_operation = 'claim_events' then
    with due as (select e.id from dfoi_consultation.request_events e
      where e.delivered_at is null and (e.lease_until is null or e.lease_until <= v_now)
        and ((p_arguments->>'sessionId') is null or e.session_id = (p_arguments->>'sessionId')::uuid)
      order by e.created_at,e.id for update skip locked limit v_limit),
    claimed as (update dfoi_consultation.request_events e set lease_id = gen_random_uuid(),
      lease_until = v_now + interval '2 minutes', attempted_at = v_now, attempts = attempts + 1
      from due where e.id = due.id returning e.*)
    select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'leaseId',e.lease_id,'sessionId',e.session_id,
      'status',e.status,'recipientRole',e.recipient_role,
      'routeId',case when e.recipient_role = 'PHARMACIST' then 'pharmacist.consultationRequests'
        when e.status = 'ACTIVE' then 'patient.consultationChat' else 'patient.consultationRequest' end,
      'token',u.fcm_token) order by e.created_at,e.id),'[]') into v_data
      from claimed e left join public.users u on u.id = e.recipient_id and u.deleted_at is null;

  elsif p_operation = 'ack_event' then
    if p_arguments->>'outcome' not in ('SENT','NO_DEVICE','DEAD_TOKEN') then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid outcome');
    end if;
    update dfoi_consultation.request_events set delivered_at = v_now, outcome = p_arguments->>'outcome'
      where id = v_id and lease_id = (p_arguments->>'leaseId')::uuid and delivered_at is null;
    get diagnostics v_count = row_count;
    v_data := jsonb_build_object('acknowledged',v_count);
  end if;
  return jsonb_build_object('code',v_code,'httpStatus',v_http,'message',v_message,'data',v_data);
end;
$$;

-- Preserve the established public RPC signature and063 behavior. Private schema stays unexposed.
create or replace function public.consultation_request_api(p_operation text,p_actor uuid,p_arguments jsonb default '{}')
returns jsonb language sql security invoker set search_path='' as $$
  select case when p_operation in ('pending','accept','reject')
    then dfoi_consultation.pharmacist_request_api(p_operation,p_actor,p_arguments)
    else dfoi_consultation.request_api(p_operation,p_actor,p_arguments) end;
$$;
revoke all on function public.consultation_request_api(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.consultation_request_api(text,uuid,jsonb) to service_role;
notify pgrst,'reload schema';
commit;
