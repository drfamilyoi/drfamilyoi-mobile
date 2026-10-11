-- HUY ONLY. Run after 063 on test/staging, with three disposable existing test users.
-- Replace the three UUID literals below. No FCM sent by these RPCs. All fixture writes ROLLBACK.
-- Pharmacist fixture must already have an APPROVED application, on_duty=true, suspended=false.
begin;
do $$
declare
  patient uuid := '00000000-0000-0000-0000-000000000001'; -- REPLACE with test patient
  pharmacist uuid := '00000000-0000-0000-0000-000000000002'; -- REPLACE with approved on-duty test pharmacist
  outsider uuid := '00000000-0000-0000-0000-000000000003'; -- REPLACE with another existing test patient
  reply jsonb; sid uuid; fixture public.consultation_sessions;
  fixed_time timestamptz := '2026-10-11T00:00:00Z';
  item jsonb;
begin
  reply := public.consultation_request_api('create',patient,jsonb_build_object(
    'pharmacistId',pharmacist,'topic','DFOI-235 isolated fixture','requestNote','Manual test only'));
  if reply->>'code' <> '0' then raise exception 'Create fixture refused: check disposable accounts and duty'; end if;
  sid := (reply->'data'->'session'->>'id')::uuid;
  if not exists(select 1 from dfoi_consultation.request_events where session_id=sid and status='PENDING') then
    raise exception 'Creation must atomically enqueue request event'; end if;
  reply := public.consultation_request_api('detail',outsider,jsonb_build_object('id',sid));
  if reply->>'code' <> '4005' then raise exception 'Foreign detail must be 404'; end if;
  reply := public.consultation_request_api('cancel',pharmacist,jsonb_build_object('id',sid));
  if reply->>'code' <> '4007' then raise exception 'Pharmacist cannot patient-cancel'; end if;
  reply := public.consultation_request_api('cancel',patient,jsonb_build_object('id',sid));
  if reply->'data'->'session'->>'status' <> 'CANCELLED' then raise exception 'Owner cancellation failed'; end if;
  reply := public.consultation_request_api('cancel',patient,jsonb_build_object('id',sid));
  if reply->>'code' <> '0' then raise exception 'Repeat cancellation must be idempotent'; end if;
  if (select count(*) from dfoi_consultation.request_events where session_id=sid and status='CANCELLED') <> 1 then
    raise exception 'Repeat cancellation duplicated event'; end if;

  -- Exact boundary of the production DTO function, using injected PostgreSQL time (microsecond precision).
  update public.consultation_sessions set status='PENDING',cancelled_by=null,ended_by=null,ended_at=null,
    created_at=fixed_time where id=sid returning * into fixture;
  item := dfoi_consultation.session_dto(fixture,fixed_time+interval '15 minutes'-interval '1 microsecond');
  if item->>'status' <> 'PENDING' then raise exception 'Boundary-minus must remain PENDING'; end if;
  item := dfoi_consultation.session_dto(fixture,fixed_time+interval '15 minutes');
  if item->>'status' <> 'EXPIRED' then raise exception 'Exact boundary must expire'; end if;
  item := dfoi_consultation.session_dto(fixture,fixed_time+interval '15 minutes'+interval '1 microsecond');
  if item->>'status' <> 'EXPIRED' then raise exception 'Boundary-plus must expire'; end if;

  update public.consultation_sessions set created_at=clock_timestamp()-interval '901 seconds' where id=sid;
  reply := public.consultation_request_api('list',patient,'{"status":"PENDING","limit":100}');
  if exists(select 1 from jsonb_array_elements(reply->'data'->'items') x where x->>'id'=sid::text) then
    raise exception 'Expired fixture leaked into pending list'; end if;
  reply := public.consultation_request_api('cancel',patient,jsonb_build_object('id',sid));
  if reply->>'code' <> '4006' then raise exception 'Expired cancellation must be refused'; end if;
  if (select status from public.consultation_sessions where id=sid) <> 'EXPIRED' then
    raise exception 'Expiry must persist even when cancel conflicts'; end if;
  if (select count(*) from dfoi_consultation.request_events where session_id=sid and status='EXPIRED') <> 2 then
    raise exception 'Expiry events must exist for both participants'; end if;
  raise notice 'DFOI-235 fixture actions passed; transaction will roll back';
end $$;
rollback;
-- Expect NOTICE + ROLLBACK. Do not COMMIT fixtures. A failure aborts: issue ROLLBACK manually.
