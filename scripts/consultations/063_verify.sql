-- HUY ONLY. After 063; safe structural checks, no private row contents.
select c.relname,c.relrowsecurity from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where (n.nspname='public' and c.relname in ('consultation_sessions','chat_messages'))
 or (n.nspname='dfoi_consultation' and c.relname='request_events'); -- true
select r,t,has_table_privilege(r,'public.'||t,'SELECT,INSERT,UPDATE,DELETE') table_access,
 has_any_column_privilege(r,'public.'||t,'SELECT,INSERT,UPDATE,REFERENCES') column_access
 from unnest(array['anon','authenticated']) r cross join unnest(array['consultation_sessions','chat_messages']) t;
-- All false. Tests with authenticated/anon Data API below must still fail (permission denied).
select r,has_function_privilege(r,'public.consultation_request_api(text,uuid,jsonb)','EXECUTE') rpc
 from unnest(array['anon','authenticated','service_role']) r; -- false,false,true
select n.nspname,p.proname,r,has_function_privilege(r,p.oid,'EXECUTE') allowed
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 cross join unnest(array['anon','authenticated']) r where n.nspname='dfoi_consultation';
-- Only authenticated is_related_user may be true; all other client function access false.
select status,count(*) from public.consultation_sessions group by status;
select count(*) invalid_rows from public.consultation_sessions where status is null
 or status not in ('PENDING','ACTIVE','REJECTED','CANCELLED','EXPIRED','COMPLETED')
 or patient_id is null or pharmacist_id is null; -- zero
select status,outcome,count(*) from dfoi_consultation.request_events group by status,outcome;
