-- After066. Agent read-only checks authorized by Huy2026-10-12; no data/schema changes.
-- Metadata/aggregate checks; no private content or device tokens output.
begin transaction read only;
do $$
declare r text;
begin
  foreach r in array array['anon','authenticated','service_role'] loop
    if has_table_privilege(r,'public.chat_messages','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
      or has_any_column_privilege(r,'public.chat_messages','SELECT,INSERT,UPDATE,REFERENCES')
      or has_table_privilege(r,'dfoi_consultation.message_events','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
      or has_table_privilege(r,'dfoi_consultation.message_counters','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') then
      raise exception 'FAIL: direct table/column privilege exposed';
    end if;
    if has_function_privilege(r,'public.consultation_chat_api(text,uuid,jsonb)','EXECUTE') is distinct from (r='service_role')
      or has_function_privilege(r,'dfoi_consultation.chat_api(text,uuid,jsonb)','EXECUTE') is distinct from (r='service_role') then
      raise exception 'FAIL: chat RPC grant';
    end if;
  end loop;
  if exists(select 1 from pg_class where oid in('public.chat_messages'::regclass,
    'dfoi_consultation.message_events'::regclass,'dfoi_consultation.message_counters'::regclass) and not relrowsecurity) then
    raise exception 'FAIL: RLS disabled';
  end if;
  if exists(select 1 from public.chat_messages where message_sequence is null or message_sequence<=0) then
    raise exception 'FAIL: unnumbered history';
  end if;
  if exists(select 1 from public.chat_messages group by session_id,message_sequence having count(*)>1) then
    raise exception 'FAIL: sequence duplicate';
  end if;
  if exists(select 1 from (select session_id,max(message_sequence) n from public.chat_messages group by session_id) m
    left join dfoi_consultation.message_counters c using(session_id) where c.last_sequence is distinct from m.n) then
    raise exception 'FAIL: counter mismatch';
  end if;
  if (select count(*) from pg_trigger where tgrelid='public.chat_messages'::regclass and not tgisinternal
    and tgname in('chat_number_before_insert','chat_immutable_before_update'))<>2 then
    raise exception 'FAIL: chat triggers missing';
  end if;
end $$;
select n.nspname,p.proname,p.prosecdef,p.proconfig from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where p.oid in('public.consultation_chat_api(text,uuid,jsonb)'::regprocedure,
    'dfoi_consultation.chat_api(text,uuid,jsonb)'::regprocedure);
-- public wrapper INVOKER, private implementation DEFINER, search_path="" for both.
select conname,pg_get_constraintdef(oid) from pg_constraint where conrelid='public.chat_messages'::regclass
  and conname in('chat_message_sequence_positive','chat_session_sequence_unique');
-- Expected positive bigint + UNIQUE(session_id,message_sequence).
-- Also run064_verify.sql/063_verify.sql: predecessor grants/state/expiry must remain unchanged.
commit;
