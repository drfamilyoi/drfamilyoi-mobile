-- Hosted read-only structure/ACL/boundary verification PASS2026-10-11; future runs remain Huy-only.
-- HUY-RUN ONLY after064. Structure/access checks without printing request or health data.
select conname,pg_get_constraintdef(oid) from pg_constraint
 where conrelid='dfoi_consultation.request_events'::regclass and conname='request_events_status_check';
-- Expected includes PENDING,CANCELLED,EXPIRED,ACTIVE,REJECTED.
select indexname,indexdef from pg_indexes where schemaname='public' and indexname='consultation_pharmacist_pending_oldest';
-- Expected pharmacist_id,created_at,id with PENDING predicate.
select r,has_function_privilege(r,'public.consultation_request_api(text,uuid,jsonb)','EXECUTE') rpc,
  has_function_privilege(r,'dfoi_consultation.pharmacist_request_api(text,uuid,jsonb)','EXECUTE') decision,
  has_function_privilege(r,'dfoi_consultation.request_expired(timestamptz,timestamptz)','EXECUTE') expiry_helper
 from unnest(array['anon','authenticated','service_role']) r;
-- Expected false/false/false; false/false/false; true/true/false.
select n.nspname,p.proname,p.prosecdef,p.proconfig from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where p.oid in ('public.consultation_request_api(text,uuid,jsonb)'::regprocedure,
  'dfoi_consultation.pharmacist_request_api(text,uuid,jsonb)'::regprocedure);
-- Wrapper INVOKER; private decision DEFINER; both search_path="".
select n.nspname,c.relname,c.relrowsecurity from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where c.oid in ('public.consultation_sessions'::regclass,'public.chat_messages'::regclass,
   'dfoi_consultation.request_events'::regclass);
-- All true. Retest063_verify.sql table AND column ACLs; no client grants should change.
do $$
declare r text;
begin
  foreach r in array array['anon','authenticated'] loop
    if has_any_column_privilege(r,'public.consultation_sessions','SELECT,INSERT,UPDATE,REFERENCES')
      or has_table_privilege(r,'public.consultation_sessions','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
      or has_any_column_privilege(r,'public.chat_messages','SELECT,INSERT,UPDATE,REFERENCES')
      or has_table_privilege(r,'public.chat_messages','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
      or has_table_privilege(r,'dfoi_consultation.request_events','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') then
      raise exception 'FAIL: unexpected client consultation privileges';
    end if;
  end loop;
end $$;
select
 dfoi_consultation.request_expired('2026-10-11T00:00:00Z','2026-10-11T00:14:59.999999Z') before_deadline,
 dfoi_consultation.request_expired('2026-10-11T00:00:00Z','2026-10-11T00:15:00Z') at_deadline,
 dfoi_consultation.request_expired('2026-10-11T00:00:00Z','2026-10-11T00:15:00.000001Z') after_deadline;
-- Expected false,true,true.
