-- Expose the pharmacist's existing public profile photo through the
-- ranked directory (093) and authorized consultation detail/chat (064/066).
-- Apply after those migrations. Existing function permissions are preserved.

begin;

create or replace function public.consultation_ranked_directory_api(p_operation text,p_actor uuid,p_arguments jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  lim int := coalesce((p_arguments->>'limit')::int,20);
  token_text text := p_arguments->>'cursor';
  snap dfoi_consultation.directory_snapshots;
  start_ord int := 0;
  end_ord int;
  items jsonb;
  more boolean;
  next_token uuid;
  first_token uuid;
  c numeric;
  eligible_count int;
begin
  if p_operation is distinct from 'ranked_directory' or lim not between 1 and 100
    or p_arguments ? 'afterId' then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid ranked directory query'); end if;
  if not exists(select 1 from public.users where id=p_actor and deleted_at is null) then
    return jsonb_build_object('code',4007,'httpStatus',403,'message','account unavailable'); end if;

  if token_text is null then
    -- Same actor's parallel refreshes cannot exceed the three-snapshot bound.
    perform pg_advisory_xact_lock(hashtextextended(p_actor::text,369));
    perform public.cleanup_directory_snapshots(20);
    delete from dfoi_consultation.directory_snapshots where id in
      (select id from dfoi_consultation.directory_snapshots where actor_id=p_actor
       order by created_at desc,id offset 2);
    -- A hard bound fails explicitly; never silently truncate the eligible directory.
    select count(*) into eligible_count from dfoi_consultation.directory_eligible();
    if eligible_count>10000 then
      return jsonb_build_object('code',4403,'httpStatus',503,'message','directory snapshot capacity exceeded'); end if;
    insert into dfoi_consultation.directory_snapshots(actor_id,page_size,population_average)
      values(p_actor,lim,3) returning * into snap;
    -- One materialized population freezes C and ordering together, even with concurrent rating updates.
    with eligible as materialized(select * from dfoi_consultation.directory_eligible()),
      population as(select coalesce(sum(rating_sum)/nullif(sum(rating_count),0),3) average from eligible),
      saved as (insert into dfoi_consultation.directory_snapshot_items(snapshot_id,ordinal,pharmacist_id)
        select snap.id,row_number() over(order by e.on_duty desc,
          dfoi_consultation.directory_score(e.rating,e.rating_count,p.average,e.years_experience) desc,
          e.rating_count desc,coalesce(e.years_experience,0) desc,e.id)::int,e.id
        from eligible e cross join population p returning 1)
      select average into c from population;
    update dfoi_consultation.directory_snapshots set population_average=c where id=snap.id;
    -- Guard a concurrent population increase as well (raising rolls the entire creation back).
    if (select count(*) from dfoi_consultation.directory_snapshot_items where snapshot_id=snap.id)>10000 then
      raise exception 'directory snapshot capacity exceeded'; end if;
  else
    if token_text !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid directory cursor'); end if;
    select s.* into snap
      from dfoi_consultation.directory_cursors t join dfoi_consultation.directory_snapshots s on s.id=t.snapshot_id
      where t.token=token_text::uuid and s.actor_id=p_actor for share of s;
    if not found then
      return jsonb_build_object('code',4401,'httpStatus',410,'message','DIRECTORY_SNAPSHOT_EXPIRED'); end if;
    select after_ordinal into start_ord from dfoi_consultation.directory_cursors where token=token_text::uuid;
    if snap.expires_at<=now() then
      return jsonb_build_object('code',4401,'httpStatus',410,'message','DIRECTORY_SNAPSHOT_EXPIRED'); end if;
    if snap.ranking_version<>'ranked-v1' or snap.page_size<>lim then
      return jsonb_build_object('code',4402,'httpStatus',400,'message','directory cursor query mismatch'); end if;
  end if;

  -- Only currently eligible rows are hydrated. Ordinal advancement skips removed rows without looping.
  with page as (select i.ordinal,e.* from dfoi_consultation.directory_snapshot_items i
    join dfoi_consultation.directory_eligible() e on e.id=i.pharmacist_id
    where i.snapshot_id=snap.id and i.ordinal>start_ord order by i.ordinal limit lim+1),
    numbered as(select *,row_number() over(order by ordinal) n from page)
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name,'specialties',coalesce(specialties,'{}'::text[]),
    'onDuty',on_duty,'yearsExperience',years_experience,'rating',round(rating,2),'ratingCount',rating_count,
    'avatarUrl',(select u.avatar_url from public.users u where u.id=numbered.id))
    order by ordinal) filter(where n<=lim),'[]'::jsonb),
    coalesce(max(ordinal) filter(where n<=lim),start_ord),count(*)>lim into items,end_ord,more from numbered;

  insert into dfoi_consultation.directory_cursors(snapshot_id,after_ordinal) values(snap.id,0)
    on conflict(snapshot_id,after_ordinal) do update set after_ordinal=excluded.after_ordinal returning token into first_token;
  if more then
    insert into dfoi_consultation.directory_cursors(snapshot_id,after_ordinal) values(snap.id,end_ord)
      on conflict(snapshot_id,after_ordinal) do update set after_ordinal=excluded.after_ordinal returning token into next_token;
  end if;
  return jsonb_build_object('code',0,'message','OK','httpStatus',200,'data',jsonb_build_object(
    'items',items,'nextCursor',next_token,'snapshotCursor',first_token,'expiresAt',snap.expires_at,'serverNow',clock_timestamp()));
end $$;

create or replace function dfoi_consultation.session_dto(s public.consultation_sessions, p_now timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('id', s.id, 'patientId', s.patient_id, 'pharmacistId', s.pharmacist_id,
    'patientName', (select u.full_name from public.users u where u.id = s.patient_id),
    'pharmacistName', (select u.full_name from public.users u where u.id = s.pharmacist_id),
    'pharmacistAvatarUrl', (select u.avatar_url from public.users u
      where u.id = s.pharmacist_id and u.deleted_at is null),
    'topic', s.topic, 'requestNote', s.request_note,
    'status', case when s.status = 'PENDING' and dfoi_consultation.request_expired(s.created_at,p_now)
      then 'EXPIRED' else s.status end,
    'createdAt', s.created_at, 'acceptedAt', s.accepted_at,
    'endedAt', case when s.status = 'PENDING' and dfoi_consultation.request_expired(s.created_at,p_now)
      then s.created_at + interval '15 minutes' else s.ended_at end,
    'endedBy', s.ended_by, 'cancelledBy', s.cancelled_by, 'expiresAt', s.created_at + interval '15 minutes');
$$;

commit;
