-- BEFORE applying066. Read-only metadata/counts; prints no message/health data.
-- Huy authorized standing agent read-only checks on2026-10-12.
-- Migrations and fixture/write-capable verification remain Huy-manual.
-- STOP on any exception or incompatible_count>0; do not transform legacy data automatically.
begin transaction read only;
select current_setting('transaction_isolation') as editor_isolation;
-- Expected read committed. SQL Editor settings alone do not prove Data API settings.
select coalesce(d.datname,'ALL_DATABASES') as database_scope,
  coalesce(r.rolname,'ALL_ROLES') as role_scope, setting as isolation_setting
from pg_db_role_setting s
left join pg_database d on d.oid=s.setdatabase
left join pg_roles r on r.oid=s.setrole
cross join lateral unnest(s.setconfig) setting
where split_part(setting,'=',1)='default_transaction_isolation'
  and s.setdatabase in(0,(select oid from pg_database where datname=current_database()))
  and (s.setrole=0 or r.rolname in('authenticator','service_role'));
-- Empty is normal when defaults apply. STOP on repeatable read/serializable overrides;
-- also check Data API role/function isolation overrides before testing races.
do $$
declare expected record; r text;
begin
  for expected in select * from (values
    ('dfoi_consultation.request_api(text,uuid,jsonb)','b1e7bdddda76fdd297e8bfbb37f53144'),
    ('dfoi_consultation.pharmacist_request_api(text,uuid,jsonb)','6132a115064607bfd0014063cbdc8221'),
    ('dfoi_consultation.session_dto(public.consultation_sessions,timestamp with time zone)','3ecd2748b9d126f64b57f3275c2d881a'),
    ('public.consultation_request_api(text,uuid,jsonb)','a94a5c54cd1713e416a0b0717827d751')) x(signature,fingerprint)
  loop
    if not exists(select 1 from pg_proc where oid=to_regprocedure(expected.signature)
      and md5(btrim(replace(prosrc,chr(13),''),E' \n\t\r'))=expected.fingerprint) then
      raise exception 'FAIL: expected064 predecessor fingerprint missing/different';
    end if;
  end loop;
  if to_regprocedure('public.consultation_chat_api(text,uuid,jsonb)') is not null
    or to_regclass('dfoi_consultation.message_events') is not null
    or exists(select 1 from information_schema.columns where table_schema='public'
      and table_name='chat_messages' and column_name='message_sequence') then
    raise exception 'STOP:066 or competing chat changes already present; never rerun';
  end if;
  if exists(select 1 from pg_trigger where tgrelid='public.chat_messages'::regclass and not tgisinternal) then
    raise exception 'STOP: existing chat triggers require review';
  end if;
  foreach r in array array['anon','authenticated'] loop
    if has_table_privilege(r,'public.chat_messages','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
      or has_any_column_privilege(r,'public.chat_messages','SELECT,INSERT,UPDATE,REFERENCES')
      or has_function_privilege(r,'public.consultation_request_api(text,uuid,jsonb)','EXECUTE') then
      raise exception 'FAIL: predecessor client privileges differ';
    end if;
  end loop;
end $$;
select count(*) as incompatible_count from public.chat_messages m
  left join public.consultation_sessions s on s.id=m.session_id
  where s.id is null or m.sender_id is null or m.sender_id not in(s.patient_id,s.pharmacist_id)
    or m.created_at is null or m.message_type is distinct from 'TEXT' or m.content is null
    or m.content !~ '[^[:space:]]' or char_length(m.content)>4000;
-- Expected0. Existing valid TEXT history gets per-session ordering by(created_at,id), no content edits.
select column_name,data_type,is_nullable from information_schema.columns
  where table_schema='public' and table_name='chat_messages' order by ordinal_position;
-- Compare with checked-in schema. Review unexpected columns/constraints before applying.
select conname,pg_get_constraintdef(oid) from pg_constraint where conrelid='public.chat_messages'::regclass;
-- Check Supabase Dashboard > API settings: dfoi_consultation MUST NOT be exposed.
commit;
