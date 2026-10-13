-- DFOI-237 pre-064 checks only; Huy reported PASS2026-10-11 before applying064.
-- Not a post-064 check: on an already migrated database use064_verify.sql.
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
