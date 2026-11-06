-- DFOI-369. Huy-manual. Independent of 092. Existing request_api is deliberately untouched.
begin;

create table if not exists dfoi_consultation.directory_snapshots (
  id uuid primary key default gen_random_uuid(), actor_id uuid not null references public.users(id) on delete cascade,
  created_at timestamptz not null default now(), expires_at timestamptz not null default (now()+interval '15 minutes'),
  ranking_version text not null default 'ranked-v1', page_size int not null check(page_size between 1 and 100),
  population_average numeric not null
);
create index if not exists directory_snapshots_actor on dfoi_consultation.directory_snapshots(actor_id,created_at);
create index if not exists directory_snapshots_expiry on dfoi_consultation.directory_snapshots(expires_at);
create table if not exists dfoi_consultation.directory_snapshot_items (
  snapshot_id uuid not null references dfoi_consultation.directory_snapshots(id) on delete cascade,
  ordinal int not null, pharmacist_id uuid not null,
  primary key(snapshot_id,ordinal), unique(snapshot_id,pharmacist_id)
);
create table if not exists dfoi_consultation.directory_cursors (
  token uuid primary key default gen_random_uuid(),
  snapshot_id uuid not null references dfoi_consultation.directory_snapshots(id) on delete cascade,
  after_ordinal int not null check(after_ordinal>=0), unique(snapshot_id,after_ordinal)
);
alter table dfoi_consultation.directory_snapshots enable row level security;
alter table dfoi_consultation.directory_snapshot_items enable row level security;
alter table dfoi_consultation.directory_cursors enable row level security;
revoke all on dfoi_consultation.directory_snapshots,dfoi_consultation.directory_snapshot_items,
  dfoi_consultation.directory_cursors from public,anon,authenticated;

-- One current eligibility predicate and canonical consultation aggregate for both C and candidates.
create or replace function dfoi_consultation.directory_eligible()
returns table(id uuid,name text,specialties text[],on_duty boolean,years_experience int,
  rating_sum numeric,rating_count bigint,rating numeric)
language sql stable security definer set search_path='' as $$
  select u.id,u.full_name,p.specialties,coalesce(p.on_duty,false),p.years_experience,
    coalesce(r.total,0),coalesce(r.n,0),coalesce(r.average,0)
  from public.pharmacist_profiles p join public.users u on u.id=p.user_id
  join public.pharmacist_applications a on a.id=p.application_id and a.user_id=p.user_id
  left join (select pharmacist_id,sum(rating)::numeric total,count(*) n,avg(rating)::numeric average
    from public.consultation_sessions where rating between 1 and 5 group by pharmacist_id) r on r.pharmacist_id=u.id
  where a.status='APPROVED' and u.role='PHARMACIST' and u.deleted_at is null and not p.suspended;
$$;

-- The weights, m and experience cap live in this definition only. Numeric arithmetic, no rounded cursors.
create or replace function dfoi_consultation.directory_score(r numeric,v bigint,c numeric,years int)
returns numeric language sql immutable set search_path='' as $$
  select 0.7 * (((v*r+5*c)/(v+5))/5) + 0.3*(least(greatest(coalesce(years,0),0),10)::numeric/10);
$$;

-- Bounded cleanup; scheduling is Huy-manual. Called only by snapshot creation or the manual job.
create or replace function public.cleanup_directory_snapshots(p_limit int default 20)
returns int language plpgsql security definer set search_path='' as $$
declare n int;
begin
  with expired as (select id from dfoi_consultation.directory_snapshots where expires_at<=now()
    order by expires_at limit least(greatest(coalesce(p_limit,20),1),100) for update skip locked)
  delete from dfoi_consultation.directory_snapshots where id in(select id from expired);
  get diagnostics n=row_count;
  return n;
end $$;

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
    'onDuty',on_duty,'yearsExperience',years_experience,'rating',round(rating,2),'ratingCount',rating_count)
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

revoke all on function dfoi_consultation.directory_eligible() from public,anon,authenticated;
revoke all on function dfoi_consultation.directory_score(numeric,bigint,numeric,int) from public,anon,authenticated;
revoke all on function public.cleanup_directory_snapshots(int) from public,anon,authenticated;
revoke all on function public.consultation_ranked_directory_api(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.cleanup_directory_snapshots(int) to service_role;
grant execute on function public.consultation_ranked_directory_api(text,uuid,jsonb) to service_role;
notify pgrst,'reload schema';
commit;
