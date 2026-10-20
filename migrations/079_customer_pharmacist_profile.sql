-- MANUAL: customer-facing, allowlisted pharmacist profile and anonymous completed-session reviews.
-- Report3 section3.6.6/BR36 define rating validity; customer visibility extends that scope per Huy20Oct.
-- No patient identity, session IDs/topics/notes, contact/payout/credential documents are returned.
begin;
create or replace function public.consultation_profile_api(
  p_operation text,p_actor uuid,p_arguments jsonb default '{}'::jsonb
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  v_id uuid := (p_arguments->>'id')::uuid;
  v_offset integer := coalesce((p_arguments->>'offset')::integer,0);
  v_data jsonb;
  v_summary jsonb;
  v_reviews jsonb;
  v_count bigint;
begin
  if p_operation <> 'profile' or v_offset < 0 or v_offset > 10000 then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid profile request');
  end if;
  if not exists(select 1 from public.users where id=p_actor and deleted_at is null
    and role in ('PATIENT','USER','HOST','MEMBER')) then
    return jsonb_build_object('code',4007,'httpStatus',403,'message','customer account required');
  end if;
  select jsonb_build_object('id',u.id,'name',u.full_name,'avatarUrl',u.avatar_url,
    'bio',p.bio,'workplace',p.workplace,'specialties',coalesce(p.specialties,array[]::text[]),
    'languages',coalesce(p.languages,array[]::text[]),'yearsExperience',p.years_experience,'onDuty',p.on_duty)
    into v_data
    from public.users u join public.pharmacist_profiles p on p.user_id=u.id
    join public.pharmacist_applications a on a.id=p.application_id and a.user_id=p.user_id
    where u.id=v_id and u.role='PHARMACIST' and u.deleted_at is null and not p.suspended and a.status='APPROVED';
  if v_data is null then
    return jsonb_build_object('code',4005,'httpStatus',404,'message','pharmacist not found');
  end if;
  select count(*),jsonb_build_object('rating',coalesce(round(avg(c.rating)::numeric,2),0),'ratingCount',count(*),
    'histogram',jsonb_build_object('1',count(*) filter(where rating=1),'2',count(*) filter(where rating=2),
      '3',count(*) filter(where rating=3),'4',count(*) filter(where rating=4),'5',count(*) filter(where rating=5)))
    into v_count,v_summary from public.consultation_sessions c
    where pharmacist_id=v_id and status='COMPLETED' and rating between 1 and 5;
  select coalesce(jsonb_agg(jsonb_build_object('rating',x.rating,'feedback',nullif(btrim(x.feedback),''),
    'ratedAt',x.rated_at) order by x.rated_at desc nulls last,x.id desc),'[]'::jsonb) into v_reviews
    from(select id,rating,feedback,rated_at from public.consultation_sessions
      where pharmacist_id=v_id and status='COMPLETED' and rating between 1 and 5
      order by rated_at desc nulls last,id desc limit 20 offset v_offset) x;
  return jsonb_build_object('code',0,'data',v_data || v_summary || jsonb_build_object('reviews',v_reviews,
    'nextOffset',case when v_offset+20 < v_count then v_offset+20 else null end));
end $$;
revoke all on function public.consultation_profile_api(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.consultation_profile_api(text,uuid,jsonb) to service_role;
notify pgrst,'reload schema';
commit;
