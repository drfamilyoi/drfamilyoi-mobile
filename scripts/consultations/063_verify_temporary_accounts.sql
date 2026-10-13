-- DFOI-235 SQL verification with temporary, non-login identities; NO permanent accounts.
-- Explicitly authorized by Huy for plugin execution, 2026-10-11.
-- No password, Auth API, storage upload, FCM, cron or app startup. ALL fixture writes ROLLBACK.
-- Uses inspected auth profile/approval triggers; never disables triggers or changes schema.
begin;
do $$
declare
  patient uuid := gen_random_uuid();
  pharmacist uuid := gen_random_uuid();
  outsider uuid := gen_random_uuid();
  application uuid := gen_random_uuid();
  reply jsonb;
  sid uuid;
  second_sid uuid;
  fixture public.consultation_sessions;
  fixed_time timestamptz := '2026-10-11T00:00:00Z';
  item jsonb;
  baseline_count integer;
begin
  -- auth.users insertion invokes the existing handle_new_user profile trigger.
  -- No identities/passwords/sessions supplied: these fixtures cannot be used for login.
  insert into auth.users(id,email,aud,role,raw_app_meta_data,raw_user_meta_data)
  select id,'dfoi235-rollback-'||id::text||'@example.invalid','authenticated','authenticated','{}'::jsonb,
    jsonb_build_object('full_name','DFOI235 rollback fixture')
  from unnest(array[patient,pharmacist,outsider]) id;
  if (select count(*) from public.users where id in (patient,pharmacist,outsider)) <> 3 then
    raise exception 'FAIL: fixture profile trigger did not create three profiles';
  end if;
  if exists(select 1 from public.users where id in (patient,pharmacist,outsider) and fcm_token is not null) then
    raise exception 'FAIL: fixtures must not have notification tokens';
  end if;

  insert into public.pharmacist_applications(id,user_id,status,certificate_name,licence_number,
    certificate_path,id_document_paths,portrait_path,bank_bin,bank_name,account_number,
    account_holder_name,payment_qr_path,specialties)
  values(application,pharmacist,'PENDING','DFOI235 rollback fixture','DFOI235-TEST-'||pharmacist::text,
    pharmacist::text||'/fixture-certificate',array[pharmacist::text||'/fixture-id'],
    pharmacist::text||'/fixture-portrait','000000','TEST ONLY','TEST ONLY','DFOI235 rollback fixture',
    pharmacist::text||'/fixture-qr',array['TEST ONLY']);
  -- Exercise the existing approval trigger; no direct users.role write.
  update public.pharmacist_applications set status='APPROVED' where id=application;
  update public.pharmacist_profiles set on_duty=true where user_id=pharmacist;
  if not exists(select 1 from public.users u join public.pharmacist_profiles p on p.user_id=u.id
    where u.id=pharmacist and u.role='PHARMACIST' and p.application_id=application and p.on_duty and not p.suspended) then
    raise exception 'FAIL: approved on-duty fixture setup';
  end if;

  reply := public.consultation_request_api('create',patient,jsonb_build_object(
    'pharmacistId',pharmacist,'topic','DFOI235 rollback test','requestNote','Temporary fixture'));
  if reply->>'code' is distinct from '0' then raise exception 'FAIL: targeted creation'; end if;
  sid := (reply->'data'->'session'->>'id')::uuid;
  if sid is null or reply->'data'->'session'->>'status' is distinct from 'PENDING'
    or reply->'data'->'session'->>'patientId' is distinct from patient::text
    or reply->'data'->'session'->>'pharmacistId' is distinct from pharmacist::text then
    raise exception 'FAIL: targeted creation DTO';
  end if;
  if (select count(*) from dfoi_consultation.request_events where session_id=sid and status='PENDING'
      and recipient_id=pharmacist) <> 1 then raise exception 'FAIL: durable creation event'; end if;
  reply := public.consultation_request_api('detail',outsider,jsonb_build_object('id',sid));
  if reply->>'code' is distinct from '4005' then raise exception 'FAIL: foreign detail'; end if;
  reply := public.consultation_request_api('cancel',outsider,jsonb_build_object('id',sid));
  if reply->>'code' is distinct from '4005' then raise exception 'FAIL: foreign cancellation'; end if;
  reply := public.consultation_request_api('cancel',pharmacist,jsonb_build_object('id',sid));
  if reply->>'code' is distinct from '4007' then raise exception 'FAIL: pharmacist patient-cancel'; end if;
  reply := public.consultation_request_api('cancel',patient,jsonb_build_object('id',sid));
  if reply->'data'->'session'->>'status' is distinct from 'CANCELLED'
    or reply->'data'->'session'->>'cancelledBy' is distinct from patient::text then
    raise exception 'FAIL: owner cancellation'; end if;
  reply := public.consultation_request_api('cancel',patient,jsonb_build_object('id',sid));
  if reply->>'code' is distinct from '0' then raise exception 'FAIL: repeat cancellation'; end if;
  if (select count(*) from dfoi_consultation.request_events where session_id=sid and status='CANCELLED') <> 1 then
    raise exception 'FAIL: duplicate cancellation event'; end if;

  update public.consultation_sessions set status='PENDING',cancelled_by=null,ended_by=null,ended_at=null,
    created_at=fixed_time where id=sid returning * into fixture;
  item := dfoi_consultation.session_dto(fixture,fixed_time+interval '15 minutes'-interval '1 microsecond');
  if item->>'status' is distinct from 'PENDING' then raise exception 'FAIL: expiry before boundary'; end if;
  item := dfoi_consultation.session_dto(fixture,fixed_time+interval '15 minutes');
  if item->>'status' is distinct from 'EXPIRED' then raise exception 'FAIL: expiry exact boundary'; end if;
  item := dfoi_consultation.session_dto(fixture,fixed_time+interval '15 minutes'+interval '1 microsecond');
  if item->>'status' is distinct from 'EXPIRED' then raise exception 'FAIL: expiry after boundary'; end if;
  update public.consultation_sessions set created_at=clock_timestamp()-interval '901 seconds' where id=sid;
  reply := public.consultation_request_api('list',patient,'{"status":"PENDING","limit":100}');
  if reply->>'code' is distinct from '0' or exists(select 1 from jsonb_array_elements(reply->'data'->'items') x
    where x->>'id'=sid::text) then raise exception 'FAIL: pending filter contains expired session'; end if;
  reply := public.consultation_request_api('list',patient,'{"status":"EXPIRED","limit":100}');
  if reply->>'code' is distinct from '0' or not exists(select 1 from jsonb_array_elements(reply->'data'->'items') x
    where x->>'id'=sid::text) then raise exception 'FAIL: logical expired list'; end if;
  reply := public.consultation_request_api('cancel',patient,jsonb_build_object('id',sid));
  if reply->>'code' is distinct from '4006' then raise exception 'FAIL: expired cancellation must conflict'; end if;
  if (select status from public.consultation_sessions where id=sid) is distinct from 'EXPIRED' then
    raise exception 'FAIL: conflict rolled back durable expiry'; end if;
  if (select count(*) from dfoi_consultation.request_events where session_id=sid and status='EXPIRED') <> 2 then
    raise exception 'FAIL: expiry outbox for both participants'; end if;

  select count(*) into baseline_count from public.consultation_sessions where patient_id=patient;
  update public.pharmacist_profiles set on_duty=false where user_id=pharmacist;
  reply := public.consultation_request_api('create',patient,jsonb_build_object('pharmacistId',pharmacist,'topic','Off Duty test'));
  if reply->>'code' is distinct from '4004' then raise exception 'FAIL: stale Off-Duty creation'; end if;
  reply := public.consultation_request_api('directory',patient,'{"limit":100}');
  if reply->>'code' is distinct from '0' or not exists(select 1 from jsonb_array_elements(reply->'data'->'items') x
    where x->>'id'=pharmacist::text and x->>'onDuty'='false') then
    raise exception 'FAIL: directory must retain Off-Duty fixture'; end if;
  update public.pharmacist_profiles set on_duty=true,suspended=true where user_id=pharmacist;
  reply := public.consultation_request_api('create',patient,jsonb_build_object('pharmacistId',pharmacist,'topic','Suspension test'));
  if reply->>'code' is distinct from '4004' then raise exception 'FAIL: suspended creation'; end if;
  reply := public.consultation_request_api('directory',patient,'{"limit":100}');
  if reply->>'code' is distinct from '0' or exists(select 1 from jsonb_array_elements(reply->'data'->'items') x
    where x->>'id'=pharmacist::text) then raise exception 'FAIL: directory exposes suspended fixture'; end if;
  if (select count(*) from public.consultation_sessions where patient_id=patient) <> baseline_count then
    raise exception 'FAIL: rejected creation persisted session'; end if;
  update public.pharmacist_profiles set suspended=false where user_id=pharmacist;
  reply := public.consultation_request_api('create',patient,jsonb_build_object('pharmacistId',pharmacist,'topic','Pending concurrency one'));
  if reply->>'code' is distinct from '0' then raise exception 'FAIL: concurrency first create'; end if;
  second_sid := (reply->'data'->'session'->>'id')::uuid;
  reply := public.consultation_request_api('create',patient,jsonb_build_object('pharmacistId',pharmacist,'topic','Pending concurrency two'));
  if reply->>'code' is distinct from '0' then raise exception 'FAIL: unapproved pending cap'; end if;
  if (select count(*) from public.consultation_sessions where patient_id=patient and status='PENDING') <> 2 then
    raise exception 'FAIL: multiple pending cardinality'; end if;
  -- Restrict durable read-expiry test to this fixture; do not sweep unrelated users.
  update public.consultation_sessions set created_at=clock_timestamp()-interval '901 seconds' where id=second_sid;
  reply := public.consultation_request_api('detail',patient,jsonb_build_object('id',second_sid));
  if reply->'data'->'session'->>'status' is distinct from 'EXPIRED' then raise exception 'FAIL: detail expiry'; end if;
  raise notice 'PASS: DFOI235 temporary fixture SQL behavior checks; rolling back ALL fixtures';
end $$;
rollback;
-- These aggregate results are returned only AFTER rollback. Expected zero/zero; no real account details.
select
 (select count(*) from auth.users where email like 'dfoi235-rollback-%@example.invalid') remaining_auth_fixtures,
 (select count(*) from public.users where email like 'dfoi235-rollback-%@example.invalid') remaining_profile_fixtures;
