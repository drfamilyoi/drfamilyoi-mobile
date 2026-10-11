-- Executed successfully via Supabase plugin with Huy explicit authorization2026-10-11; all fixtures rolled back.
-- This record does not authorize future runs or persistent fixture creation.
-- HUY-RUN ONLY, disposable staging database. Review fixture triggers first.
-- Synthetic non-login identities, no tokens/providers/storage. All writes ROLLBACK.
-- Assertions fail loudly; if any fails, manually ROLLBACK the SQL editor transaction.
begin;
do $$
declare
  patient uuid := gen_random_uuid();
  pharmacist uuid := gen_random_uuid();
  other_pharmacist uuid := gen_random_uuid();
  outsider uuid := gen_random_uuid();
  selected_pharmacist uuid;
  op text;
  application uuid;
  reply jsonb;
  sid uuid;
  older_sid uuid;
  peer_sid uuid;
  expired_sid uuid;
  foreign_sid uuid;
  cursor jsonb;
  fixed_time timestamptz := '2026-10-11T00:00:00Z';
begin
  -- auth.users insertion invokes the existing handle_new_user profile trigger.
  -- No identities/passwords/sessions supplied: these fixtures cannot be used for login.
  insert into auth.users(id,email,aud,role,raw_app_meta_data,raw_user_meta_data)
  select id,'dfoi237-rollback-'||id::text||'@example.invalid','authenticated','authenticated','{}'::jsonb,
    jsonb_build_object('full_name','DFOI237 rollback fixture')
  from unnest(array[patient,pharmacist,outsider,other_pharmacist]) id;
  if (select count(*) from public.users where id in (patient,pharmacist,outsider,other_pharmacist)) <> 4 then
    raise exception 'FAIL: fixture profile trigger did not create four profiles';
  end if;
  if exists(select 1 from public.users where id in (patient,pharmacist,outsider,other_pharmacist) and fcm_token is not null) then
    raise exception 'FAIL: fixtures must not have notification tokens';
  end if;

  foreach selected_pharmacist in array array[pharmacist,other_pharmacist] loop
  application := gen_random_uuid();
  insert into public.pharmacist_applications(id,user_id,status,certificate_name,licence_number,
    certificate_path,id_document_paths,portrait_path,bank_bin,bank_name,account_number,
    account_holder_name,payment_qr_path,specialties)
  values(application,selected_pharmacist,'PENDING','DFOI237 rollback fixture','DFOI237-TEST-'||selected_pharmacist::text,
    selected_pharmacist::text||'/fixture-certificate',array[selected_pharmacist::text||'/fixture-id'],
    selected_pharmacist::text||'/fixture-portrait','000000','TEST ONLY','TEST ONLY','DFOI237 rollback fixture',
    selected_pharmacist::text||'/fixture-qr',array['TEST ONLY']);
  -- Exercise the existing approval trigger; no direct users.role write.
  update public.pharmacist_applications set status='APPROVED' where id=application;
  update public.pharmacist_profiles set on_duty=true where user_id=selected_pharmacist;
  if not exists(select 1 from public.users u join public.pharmacist_profiles p on p.user_id=u.id
    where u.id=selected_pharmacist and u.role='PHARMACIST' and p.application_id=application and p.on_duty and not p.suspended) then
    raise exception 'FAIL: approved on-duty fixture setup';
  end if;

  end loop;

  -- Three own requests: stable tied-time ordering; one expired row; a different pharmacist's request.
  reply := public.consultation_request_api('create',patient,jsonb_build_object('pharmacistId',pharmacist,'topic','DFOI237 test','requestNote','Synthetic note'));
  if reply->>'code' is distinct from '0' then raise exception 'FAIL: create prerequisite'; end if;
  sid := (reply->'data'->'session'->>'id')::uuid;
  reply := public.consultation_request_api('create',patient,jsonb_build_object('pharmacistId',pharmacist,'topic','DFOI237 older'));
  older_sid := (reply->'data'->'session'->>'id')::uuid;
  reply := public.consultation_request_api('create',patient,jsonb_build_object('pharmacistId',pharmacist,'topic','DFOI237 peer'));
  peer_sid := (reply->'data'->'session'->>'id')::uuid;
  reply := public.consultation_request_api('create',patient,jsonb_build_object('pharmacistId',pharmacist,'topic','DFOI237 expired'));
  expired_sid := (reply->'data'->'session'->>'id')::uuid;
  reply := public.consultation_request_api('create',patient,jsonb_build_object('pharmacistId',other_pharmacist,'topic','DFOI237 foreign'));
  foreign_sid := (reply->'data'->'session'->>'id')::uuid;
  if older_sid is null or peer_sid is null or expired_sid is null or foreign_sid is null then
    raise exception 'FAIL: create fixtures';
  end if;
  update public.consultation_sessions set created_at=clock_timestamp()-interval '5 minutes' where id=sid;
  update public.consultation_sessions set created_at=(select created_at from public.consultation_sessions where id=sid)
    where id=peer_sid;
  update public.consultation_sessions set created_at=clock_timestamp()-interval '10 minutes' where id=older_sid;
  update public.consultation_sessions set created_at=clock_timestamp()-interval '15 minutes' where id=expired_sid;
  reply := public.consultation_request_api('pending',pharmacist,'{"limit":1}');
  if reply->>'code' is distinct from '0' or jsonb_array_length(reply->'data'->'items')<>1
    or reply->'data'->'items'->0->>'id' is distinct from older_sid::text
    or (reply->'data'->'items'->0->>'waitingSeconds')::bigint<600 then
    raise exception 'FAIL: oldest-first inbox / waiting time';
  end if;
  cursor := reply->'data'->'nextCursor';
  reply := public.consultation_request_api('pending',pharmacist,jsonb_build_object('limit',1,
    'afterCreatedAt',cursor->>'createdAt','afterId',cursor->>'id'));
  if reply->'data'->'items'->0->>'id' is distinct from least(sid,peer_sid)::text then
    raise exception 'FAIL: tied timestamp cursor first item';
  end if;
  cursor := reply->'data'->'nextCursor';
  reply := public.consultation_request_api('pending',pharmacist,jsonb_build_object('limit',1,
    'afterCreatedAt',cursor->>'createdAt','afterId',cursor->>'id'));
  if reply->'data'->'items'->0->>'id' is distinct from greatest(sid,peer_sid)::text
    or reply->'data'->'nextCursor' is distinct from 'null'::jsonb then
    raise exception 'FAIL: tied timestamp last page, foreign/expired exclusion';
  end if;
  reply := public.consultation_request_api('pending',outsider,'{}');
  if reply->>'code' is distinct from '4009' then raise exception 'FAIL: non-pharmacist inbox'; end if;
  reply := public.consultation_request_api('accept',other_pharmacist,jsonb_build_object('id',sid));
  if reply->>'code' is distinct from '4010' then raise exception 'FAIL: wrong pharmacist'; end if;
  if (select status from public.consultation_sessions where id=sid)<>'PENDING' then raise exception 'FAIL: wrong actor mutation'; end if;

  update public.pharmacist_profiles set suspended=true where user_id=pharmacist;
  foreach op in array array['pending','accept','reject'] loop
    reply := public.consultation_request_api(op,pharmacist,jsonb_build_object('id',sid));
    if reply->>'code' is distinct from '4009' then raise exception 'FAIL: suspension gate'; end if;
  end loop;
  update public.pharmacist_profiles set suspended=false,on_duty=false where user_id=pharmacist;
  reply := public.consultation_request_api('accept',pharmacist,jsonb_build_object('id',sid));
  if reply->>'code' is distinct from '4011' or (select status from public.consultation_sessions where id=sid)<>'PENDING' then
    raise exception 'FAIL: Huy On Duty acceptance policy';
  end if;
  reply := public.consultation_request_api('pending',pharmacist,'{}');
  if reply->>'code' is distinct from '0' then raise exception 'FAIL: Off Duty inbox'; end if;
  reply := public.consultation_request_api('reject',pharmacist,jsonb_build_object('id',older_sid));
  if reply->'data'->'session'->>'status' is distinct from 'REJECTED'
    or reply->'data'->'session'->>'endedBy' is distinct from pharmacist::text
    or reply->'data'->'session'->>'endedAt' is null then raise exception 'FAIL: Off Duty reject timestamps'; end if;
  reply := public.consultation_request_api('reject',pharmacist,jsonb_build_object('id',older_sid));
  if reply->>'code' is distinct from '4010' then raise exception 'FAIL: repeated rejection'; end if;
  if (select count(*) from dfoi_consultation.request_events where session_id=older_sid and status='REJECTED' and recipient_id=patient)<>1 then
    raise exception 'FAIL: exactly one logical rejection event';
  end if;
  update public.pharmacist_profiles set on_duty=true where user_id=pharmacist;
  reply := public.consultation_request_api('accept',pharmacist,jsonb_build_object('id',sid));
  if reply->'data'->'session'->>'status' is distinct from 'ACTIVE' or reply->'data'->'session'->>'acceptedAt' is null
    or reply->'data'->'session'->>'acceptedAt' is distinct from reply->'data'->>'serverNow' then
    raise exception 'FAIL: accept status / operation timestamp';
  end if;
  foreach op in array array['accept','reject'] loop
    reply := public.consultation_request_api(op,pharmacist,jsonb_build_object('id',sid));
    if reply->>'code' is distinct from '4010' then raise exception 'FAIL: terminal decision conflict'; end if;
  end loop;
  reply := public.consultation_request_api('cancel',patient,jsonb_build_object('id',sid));
  if reply->>'code' is distinct from '4006' then raise exception 'FAIL: active cancellation race loser'; end if;
  if (select count(*) from dfoi_consultation.request_events where session_id=sid and status='ACTIVE' and recipient_id=patient)<>1 then
    raise exception 'FAIL: exactly one logical acceptance event';
  end if;
  reply := public.consultation_request_api('cancel',patient,jsonb_build_object('id',peer_sid));
  reply := public.consultation_request_api('accept',pharmacist,jsonb_build_object('id',peer_sid));
  if reply->>'code' is distinct from '4010' then raise exception 'FAIL: cancelled accept'; end if;
  reply := public.consultation_request_api('accept',pharmacist,jsonb_build_object('id',expired_sid));
  if reply->>'code' is distinct from '4010'
    or (select status from public.consultation_sessions where id=expired_sid)<>'EXPIRED'
    or (select count(*) from dfoi_consultation.request_events where session_id=expired_sid and status='EXPIRED')<>2 then
    raise exception 'FAIL: expired refusal must commit expiry and both events';
  end if;
  if exists(select 1 from dfoi_consultation.request_events where session_id in(peer_sid,expired_sid) and status='ACTIVE') then
    raise exception 'FAIL: notification for failed acceptance';
  end if;
  if dfoi_consultation.request_expired(fixed_time,fixed_time+interval '15 minutes'-interval '1 microsecond')
    or not dfoi_consultation.request_expired(fixed_time,fixed_time+interval '15 minutes')
    or not dfoi_consultation.request_expired(fixed_time,fixed_time+interval '15 minutes'+interval '1 microsecond') then
    raise exception 'FAIL: shared exact expiry boundary';
  end if;
  -- ACTIVE destination is prepared for later240; mobile screen implementation remains out of scope.
  reply := public.consultation_request_api('claim_events',null,jsonb_build_object('sessionId',sid,'limit',100));
  if not exists(select 1 from jsonb_array_elements(reply->'data') e where e->>'status'='ACTIVE'
      and e->>'recipientRole'='PATIENT' and e->>'routeId'='patient.consultationChat' and e->>'token' is null) then
    raise exception 'FAIL: patient state notification routing';
  end if;
end $$;
rollback;
