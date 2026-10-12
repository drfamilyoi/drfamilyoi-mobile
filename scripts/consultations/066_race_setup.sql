-- HUY ONLY. Disposable staging after066. Review installed fixture triggers before executing.
-- Persistent synthetic NON-LOGIN fixtures solely for two-connection race tests. Cleanup is mandatory.
-- No passwords, tokens, provider calls or health data. Collision check aborts instead of reusing rows.
begin;
do $$
begin
  if exists(select 1 from auth.users where id in('23900000-0000-4000-8000-000000000001','23900000-0000-4000-8000-000000000002'))
    or exists(select 1 from public.users where id in('23900000-0000-4000-8000-000000000001','23900000-0000-4000-8000-000000000002'))
    or exists(select 1 from public.consultation_sessions where id in('23900000-0000-4000-8000-000000000011',
      '23900000-0000-4000-8000-000000000012','23900000-0000-4000-8000-000000000013','23900000-0000-4000-8000-000000000014')) then
    raise exception 'STOP: race fixture ID collision; clean verified fixtures or choose a new reviewed set';
  end if;
end $$;
insert into auth.users(id,email,aud,role,raw_app_meta_data,raw_user_meta_data)
  select id,'dfoi239-race-'||id::text||'@example.invalid','authenticated','authenticated','{}'::jsonb,
    '{"full_name":"DFOI239 synthetic race fixture"}'::jsonb
  from unnest(array['23900000-0000-4000-8000-000000000001'::uuid,'23900000-0000-4000-8000-000000000002'::uuid]) id;
do $$
begin
  if (select count(*) from public.users where id in('23900000-0000-4000-8000-000000000001','23900000-0000-4000-8000-000000000002'))<>2
    or exists(select 1 from public.users where id in('23900000-0000-4000-8000-000000000001','23900000-0000-4000-8000-000000000002') and fcm_token is not null) then
    raise exception 'FAIL: race fixture profile/token safety';
  end if;
end $$;
insert into public.consultation_sessions(id,patient_id,pharmacist_id,topic,status,accepted_at)
  select id,'23900000-0000-4000-8000-000000000001','23900000-0000-4000-8000-000000000002',
    'DFOI239 synthetic race fixture','ACTIVE',clock_timestamp()
  from unnest(array['23900000-0000-4000-8000-000000000011'::uuid,'23900000-0000-4000-8000-000000000012'::uuid,
    '23900000-0000-4000-8000-000000000013'::uuid,'23900000-0000-4000-8000-000000000014'::uuid]) id;
commit;
