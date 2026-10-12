-- HUY ONLY. After both connections COMMIT/ROLLBACK and close. Exact synthetic fixture cleanup.
begin;
do $$
begin
  if exists(select 1 from auth.users where id in('23900000-0000-4000-8000-000000000001','23900000-0000-4000-8000-000000000002')
    and email is distinct from 'dfoi239-race-'||id::text||'@example.invalid')
    or exists(select 1 from auth.identities where user_id in('23900000-0000-4000-8000-000000000001','23900000-0000-4000-8000-000000000002'))
    or exists(select 1 from auth.sessions where user_id in('23900000-0000-4000-8000-000000000001','23900000-0000-4000-8000-000000000002')) then
    raise exception 'STOP: fixture identity differs or can login; inspect/revoke before cleanup';
  end if;
  if exists(select 1 from public.consultation_sessions where id in('23900000-0000-4000-8000-000000000011',
    '23900000-0000-4000-8000-000000000012','23900000-0000-4000-8000-000000000013','23900000-0000-4000-8000-000000000014')
    and (patient_id<>'23900000-0000-4000-8000-000000000001' or pharmacist_id<>'23900000-0000-4000-8000-000000000002'
      or topic<>'DFOI239 synthetic race fixture')) then raise exception 'STOP: unexpected fixture session'; end if;
end $$;
delete from dfoi_consultation.message_events where message_id in(select id from public.chat_messages where session_id in(
  '23900000-0000-4000-8000-000000000011','23900000-0000-4000-8000-000000000012',
  '23900000-0000-4000-8000-000000000013','23900000-0000-4000-8000-000000000014'));
delete from public.chat_messages where session_id in('23900000-0000-4000-8000-000000000011',
  '23900000-0000-4000-8000-000000000012','23900000-0000-4000-8000-000000000013','23900000-0000-4000-8000-000000000014');
delete from dfoi_consultation.message_counters where session_id in('23900000-0000-4000-8000-000000000011',
  '23900000-0000-4000-8000-000000000012','23900000-0000-4000-8000-000000000013','23900000-0000-4000-8000-000000000014');
delete from dfoi_consultation.request_events where session_id in('23900000-0000-4000-8000-000000000011',
  '23900000-0000-4000-8000-000000000012','23900000-0000-4000-8000-000000000013','23900000-0000-4000-8000-000000000014');
delete from public.consultation_sessions where id in('23900000-0000-4000-8000-000000000011',
  '23900000-0000-4000-8000-000000000012','23900000-0000-4000-8000-000000000013','23900000-0000-4000-8000-000000000014');
delete from public.users where id in('23900000-0000-4000-8000-000000000001','23900000-0000-4000-8000-000000000002');
delete from auth.users where id in('23900000-0000-4000-8000-000000000001','23900000-0000-4000-8000-000000000002');
commit;
select count(*) remaining_fixture_auth from auth.users
  where id in('23900000-0000-4000-8000-000000000001','23900000-0000-4000-8000-000000000002');
select count(*) remaining_fixture_sessions from public.consultation_sessions where id in('23900000-0000-4000-8000-000000000011',
  '23900000-0000-4000-8000-000000000012','23900000-0000-4000-8000-000000000013','23900000-0000-4000-8000-000000000014');
-- Both expected0. Also confirm fixture profiles0; no original user/session touched.
