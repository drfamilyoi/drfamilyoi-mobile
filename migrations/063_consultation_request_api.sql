-- DFOI-235. PREPARED ONLY: Huy runs scripts/consultations/063_preflight.sql first.
-- STOP on legacy rows; this file NEVER maps WAITING/null/unassigned rows.
-- Requires current users + pharmacist_profiles + approved application foundations (013/015/017).
-- One RPC = one transaction. Service-only wrapper; clients cannot impersonate p_actor.
begin;

do $$
begin
  if exists (select 1 from public.consultation_sessions
    where status is null or status not in ('PENDING','ACTIVE','REJECTED','CANCELLED','EXPIRED','COMPLETED')
      or patient_id is null or pharmacist_id is null or patient_id = pharmacist_id or created_at is null) then
    raise exception 'DFOI-235: incompatible legacy sessions; inspect preflight and obtain explicit remediation approval';
  end if;
  if exists (select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname not in ('pg_catalog','information_schema')
      and p.prosrc ~* '(consultation_sessions|chat_messages)' and p.prosecdef
      and p.prorettype <> 'trigger'::regtype
      and (has_function_privilege('anon',p.oid,'EXECUTE') or has_function_privilege('authenticated',p.oid,'EXECUTE'))) then
    raise exception 'DFOI-235: client-callable legacy definer routine references consultation data; review preflight before migration';
  end if;
end $$;

alter table public.consultation_sessions
  alter column status set default 'PENDING', alter column status set not null,
  alter column patient_id set not null, alter column pharmacist_id set not null,
  alter column created_at set not null,
  add column accepted_at timestamptz,
  add column ended_by uuid references public.users(id),
  add column request_note text,
  add constraint consultation_sessions_status_check
    check (status in ('PENDING','ACTIVE','REJECTED','CANCELLED','EXPIRED','COMPLETED')),
  add constraint consultation_sessions_distinct_participants check (patient_id <> pharmacist_id),
  add constraint consultation_sessions_ended_by_participant
    check (ended_by is null or ended_by in (patient_id, pharmacist_id)),
  add constraint consultation_sessions_request_note_length check (char_length(request_note) <= 2000);

create index consultation_patient_page on public.consultation_sessions(patient_id, id);
create index consultation_pharmacist_page on public.consultation_sessions(pharmacist_id, id);
create index consultation_pending_expiry on public.consultation_sessions(created_at, id) where status = 'PENDING';

create schema dfoi_consultation;
revoke all on schema dfoi_consultation from public, anon, authenticated;
grant usage on schema dfoi_consultation to service_role;
alter default privileges in schema dfoi_consultation revoke execute on functions from public;

-- Durable outbox: no request notes, EMR, private notes or message content.
create table dfoi_consultation.request_events (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.consultation_sessions(id),
  recipient_id uuid not null references public.users(id),
  recipient_role text not null check (recipient_role in ('PATIENT','PHARMACIST')),
  status text not null check (status in ('PENDING','CANCELLED','EXPIRED')),
  created_at timestamptz not null default clock_timestamp(),
  lease_id uuid,
  lease_until timestamptz,
  attempted_at timestamptz,
  attempts integer not null default 0,
  delivered_at timestamptz,
  outcome text check (outcome in ('SENT','NO_DEVICE','DEAD_TOKEN')),
  unique(session_id, recipient_id, status)
);
alter table dfoi_consultation.request_events enable row level security;
revoke all on dfoi_consultation.request_events from public, anon, authenticated, service_role;
create index request_events_delivery on dfoi_consultation.request_events(created_at) where delivered_at is null;

create function dfoi_consultation.session_dto(s public.consultation_sessions, p_now timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('id', s.id, 'patientId', s.patient_id, 'pharmacistId', s.pharmacist_id,
    'patientName', (select u.full_name from public.users u where u.id = s.patient_id),
    'pharmacistName', (select u.full_name from public.users u where u.id = s.pharmacist_id),
    'topic', s.topic, 'requestNote', s.request_note,
    'status', case when s.status = 'PENDING' and s.created_at + interval '15 minutes' <= p_now
      then 'EXPIRED' else s.status end,
    'createdAt', s.created_at, 'acceptedAt', s.accepted_at,
    'endedAt', case when s.status = 'PENDING' and s.created_at + interval '15 minutes' <= p_now
      then s.created_at + interval '15 minutes' else s.ended_at end,
    'endedBy', s.ended_by, 'cancelledBy', s.cancelled_by, 'expiresAt', s.created_at + interval '15 minutes');
$$;

-- Preserve existing related-user profile visibility without granting client SELECT on sessions.
-- Non-exposed, boolean-only predicate; actor is auth.uid(), never a supplied identifier.
create function dfoi_consultation.is_related_user(p_other uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and exists(select 1 from public.consultation_sessions s
    where (s.patient_id = auth.uid() and s.pharmacist_id = p_other)
       or (s.pharmacist_id = auth.uid() and s.patient_id = p_other));
$$;
revoke all on function dfoi_consultation.is_related_user(uuid) from public, anon, authenticated;
grant usage on schema dfoi_consultation to authenticated;
grant execute on function dfoi_consultation.is_related_user(uuid) to authenticated;
drop policy if exists "users read own or related" on public.users;
create policy "users read own or related" on public.users for select to authenticated using (
  (select auth.uid()) = id or dfoi_consultation.is_related_user(id)
  or exists (select 1 from public.family_relationships fr
    where (fr.caregiver_id = (select auth.uid()) and fr.patient_id = public.users.id)
       or (fr.patient_id = (select auth.uid()) and fr.caregiver_id = public.users.id))
);

-- Remove table AND column grants; table REVOKE alone does not revoke column ACLs.
-- chat_messages is pharmacist chat; ai_chat_* remains separate and untouched.
do $$
declare t text; cols text; policy_name text;
begin
  foreach t in array array['consultation_sessions','chat_messages'] loop
    execute format('alter table public.%I enable row level security', t);
    for policy_name in select polname from pg_policy where polrelid = format('public.%I',t)::regclass loop
      execute format('drop policy %I on public.%I',policy_name,t);
    end loop;
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    select string_agg(quote_ident(column_name), ',') into cols from information_schema.columns
      where table_schema = 'public' and table_name = t;
    execute format('revoke select (%s), insert (%s), update (%s), references (%s) on public.%I from public, anon, authenticated',
      cols, cols, cols, cols, t);
  end loop;
end $$;

create function dfoi_consultation.request_api(p_operation text, p_actor uuid, p_arguments jsonb)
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
      'routeId',case when e.recipient_role = 'PHARMACIST' then 'pharmacist.consultationRequests' else 'patient.consultationRequest' end,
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

revoke all on function dfoi_consultation.session_dto(public.consultation_sessions,timestamptz) from public, anon, authenticated, service_role;
revoke all on function dfoi_consultation.request_api(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function dfoi_consultation.request_api(text,uuid,jsonb) to service_role;
create function public.consultation_request_api(p_operation text, p_actor uuid, p_arguments jsonb default '{}')
returns jsonb language sql security invoker set search_path = '' as $$
  select dfoi_consultation.request_api(p_operation,p_actor,p_arguments);
$$;
revoke all on function public.consultation_request_api(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.consultation_request_api(text,uuid,jsonb) to service_role;
notify pgrst, 'reload schema';
commit;

-- Huy verification: status default PENDING, NOT NULL, six-state CHECK; accepted_at/ended_by/request_note present.
select column_name, is_nullable, column_default from information_schema.columns
 where table_schema='public' and table_name='consultation_sessions'
 and column_name in ('status','patient_id','pharmacist_id','accepted_at','ended_by','request_note');
select conname, pg_get_constraintdef(oid) from pg_constraint where conrelid='public.consultation_sessions'::regclass;
select r, has_function_privilege(r,'public.consultation_request_api(text,uuid,jsonb)','EXECUTE') rpc
 from unnest(array['anon','authenticated','service_role']) r; -- false,false,true
