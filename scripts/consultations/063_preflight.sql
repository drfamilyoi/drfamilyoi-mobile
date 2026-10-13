-- HUY ONLY. Read-only preflight; do NOT execute through an agent.
-- Return aggregate/structure results only, not names, tokens, notes or health data.
select status, (patient_id is null) missing_patient, (pharmacist_id is null) unassigned,
  (created_at is null) missing_created_at, count(*)
 from public.consultation_sessions group by 1,2,3,4 order by 1;
select count(*) incompatible_rows from public.consultation_sessions
 where status is null or status not in ('PENDING','ACTIVE','REJECTED','CANCELLED','EXPIRED','COMPLETED')
 or patient_id is null or pharmacist_id is null or patient_id=pharmacist_id or created_at is null;
select table_name,column_name,data_type,is_nullable,column_default from information_schema.columns
 where table_schema='public' and table_name in ('consultation_sessions','pharmacist_profiles','pharmacist_applications','users')
 and column_name in ('id','user_id','application_id','status','patient_id','pharmacist_id','created_at',
 'accepted_at','ended_by','request_note','on_duty','suspended','specialties','role','deleted_at','rating_avg','rating_count');
select conname,pg_get_constraintdef(oid) from pg_constraint where conrelid='public.consultation_sessions'::regclass;
select schemaname,tablename,policyname,roles,cmd,qual,with_check from pg_policies
 where tablename in ('consultation_sessions','chat_messages','users');
select grantee,table_name,column_name,privilege_type from information_schema.column_privileges
 where table_schema='public' and table_name in ('consultation_sessions','chat_messages');
-- Review ALL dependency routines, including any indirect wrappers. Direct source scan is a starting point only.
select n.nspname,p.proname,pg_get_function_identity_arguments(p.oid) arguments,p.prosecdef,
 has_function_privilege('anon',p.oid,'EXECUTE') anon_execute,
 has_function_privilege('authenticated',p.oid,'EXECUTE') client_execute
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname not in ('pg_catalog','information_schema') and p.prosrc ~* '(consultation_sessions|chat_messages)';
select role,count(*) from public.users group by role;
select count(*) approved_directory_foundations from public.pharmacist_profiles p
 join public.users u on u.id=p.user_id
 join public.pharmacist_applications a on a.id=p.application_id and a.user_id=p.user_id
 where a.status='APPROVED' and u.role='PHARMACIST' and u.deleted_at is null and not p.suspended;
-- Expected: incompatible_rows=0; new columns/schema/function names absent before first apply.
-- If WAITING/null/unassigned rows or unknown constraints/routines exist, STOP.
-- Huy must review/remediate with an explicitly approved mapping/archive plan; none is supplied here.
