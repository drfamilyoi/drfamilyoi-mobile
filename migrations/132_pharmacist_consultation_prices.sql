-- DFOI-443. Existing accounts with a valid stored price keep it.
-- Anyone without a valid price needs guided setup before being discoverable.
begin;

alter table public.pharmacist_profiles
  add column consultation_setup_completed_at timestamptz,
  add column consultation_fee_version bigint not null default 1;

drop trigger if exists profiles_min_fee on public.pharmacist_profiles;
alter table public.pharmacist_profiles drop constraint if exists consultation_fee_step;
alter table public.pharmacist_profiles alter column consultation_fee_vnd drop not null;

update public.pharmacist_profiles
   set consultation_setup_completed_at = now()
 where consultation_fee_vnd between 0 and 50000 and consultation_fee_vnd % 1000 = 0;
update public.pharmacist_profiles
   set consultation_fee_vnd = null
 where consultation_setup_completed_at is null;

alter table public.pharmacist_profiles add constraint consultation_fee_step
  check (consultation_fee_vnd between 0 and 50000 and consultation_fee_vnd % 1000 = 0);

grant select (consultation_setup_completed_at, consultation_fee_version) on public.pharmacist_profiles to authenticated;

create or replace function private.plan_pharmacist_ok(p_actor uuid, p_on_duty boolean)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.pharmacist_profiles p
    join public.users u on u.id = p.user_id
    join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
    where p.user_id = p_actor and u.role = 'PHARMACIST' and u.deleted_at is null
      and a.status = 'APPROVED' and p.suspended is not true
      and p.consultation_setup_completed_at is not null and p.consultation_fee_vnd is not null
      and (not p_on_duty or p.on_duty is true)
  );
$$;
revoke all on function private.plan_pharmacist_ok(uuid,boolean) from public, anon, authenticated;

create function public.self_set_consultation_fee(p_fee integer, p_finish_setup boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_actor uuid := auth.uid();
  v_profile public.pharmacist_profiles%rowtype;
begin
  if p_fee is null or p_fee not between 0 and 50000 or p_fee % 1000 <> 0 then
    raise exception 'invalid consultation fee' using errcode = '22023';
  end if;
  select p.* into v_profile from public.pharmacist_profiles p
    join public.users u on u.id = p.user_id
    join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
    where p.user_id = v_actor and u.role = 'PHARMACIST' and u.deleted_at is null
      and a.status = 'APPROVED' and p.suspended is not true
    for no key update of p;
  if not found then
    raise exception 'approved pharmacist required' using errcode = '42501';
  end if;
  if v_profile.consultation_setup_completed_at is null
     and (p_finish_setup is not true or v_profile.on_duty is not true) then
    raise exception 'complete pharmacist setup first' using errcode = '42501';
  end if;
  update public.pharmacist_profiles
     set consultation_fee_vnd = p_fee,
         consultation_fee_version = consultation_fee_version
           + case when consultation_fee_vnd is distinct from p_fee then 1 else 0 end,
         consultation_setup_completed_at = coalesce(consultation_setup_completed_at, now())
   where user_id = v_actor returning * into v_profile;
  return jsonb_build_object('feeVnd', v_profile.consultation_fee_vnd,
                           'priceVersion', v_profile.consultation_fee_version);
end;
$$;
revoke all on function public.self_set_consultation_fee(integer,boolean) from public, anon, authenticated;
grant execute on function public.self_set_consultation_fee(integer,boolean) to authenticated;

create or replace function public.consultation_fees(p_pharmacists uuid[])
returns table (pharmacist_id uuid, tier smallint, multiplier numeric, fee_vnd integer)
language sql stable security definer set search_path = '' as $$
  select p.user_id, null::smallint, null::numeric, p.consultation_fee_vnd
    from public.pharmacist_profiles p
   where p.user_id = any (p_pharmacists) and private.plan_pharmacist_ok(p.user_id, false)
$$;

create function private.free_consultation_candidate(p public.pharmacist_profiles)
returns boolean language sql stable set search_path = '' as $$
  select p.consultation_fee_vnd = 0
$$;
revoke all on function private.free_consultation_candidate(public.pharmacist_profiles) from public, anon, authenticated;

create function public.consultation_price_quote(p_actor uuid, p_pharmacist uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_quote jsonb;
begin
  if not exists (select 1 from public.users where id = p_actor and deleted_at is null
    and role in ('PATIENT', 'USER', 'HOST', 'MEMBER')) then
    return jsonb_build_object('code', 4007, 'httpStatus', 403, 'message', 'patient account required');
  end if;
  select jsonb_build_object('pharmacistId', p.user_id, 'pharmacistName', u.full_name,
                            'feeVnd', p.consultation_fee_vnd, 'priceVersion', p.consultation_fee_version,
                            'free', private.free_consultation_candidate(p))
    into v_quote
    from public.pharmacist_profiles p join public.users u on u.id = p.user_id
   where p.user_id <> p_actor and (p_pharmacist is null or p.user_id = p_pharmacist)
     and private.plan_pharmacist_ok(p.user_id, p_pharmacist is null)
   order by private.free_consultation_candidate(p) desc, p.consultation_fee_vnd, p.user_id
   limit 1;
  if v_quote is null then
    return jsonb_build_object('code', 4004, 'httpStatus', 409, 'message', 'pharmacist unavailable');
  end if;
  return jsonb_build_object('code', 0, 'httpStatus', 200, 'data', v_quote);
end;
$$;
revoke all on function public.consultation_price_quote(uuid,uuid) from public, anon, authenticated;
grant execute on function public.consultation_price_quote(uuid,uuid) to service_role;

-- Legacy fee approvals can no longer overwrite an account's self-set price.
revoke execute on function public.request_fee_change(integer,text) from authenticated;

-- Existing entry points, with setup eligibility and pharmacy projection.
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
  where a.status='APPROVED' and u.role='PHARMACIST' and u.deleted_at is null and not p.suspended and p.consultation_setup_completed_at is not null and p.consultation_fee_vnd is not null;
$$;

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
    'avatarUrl',(select u.avatar_url from public.users u where u.id=numbered.id),
    'pharmacyName',(select f.name from public.pharmacies f where f.pharmacist_id=numbered.id),
    'pharmacyAddress',(select f.address from public.pharmacies f where f.pharmacist_id=numbered.id))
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
    'bio',p.bio,'workplace',p.workplace,'pharmacyName',f.name,'pharmacyAddress',f.address,'specialties',coalesce(p.specialties,array[]::text[]),
    'languages',coalesce(p.languages,array[]::text[]),'yearsExperience',p.years_experience,'onDuty',p.on_duty)
    into v_data
    from public.users u join public.pharmacist_profiles p on p.user_id=u.id
    join public.pharmacist_applications a on a.id=p.application_id and a.user_id=p.user_id
    left join public.pharmacies f on f.pharmacist_id=p.user_id
    where p.consultation_setup_completed_at is not null and p.consultation_fee_vnd is not null and u.id=v_id and u.role='PHARMACIST' and u.deleted_at is null and not p.suspended and a.status='APPROVED';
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

create or replace function dfoi_consultation.request_api(p_operation text, p_actor uuid, p_arguments jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_now timestamptz := clock_timestamp();
  v_limit integer := coalesce((p_arguments->>'limit')::integer, 20);
  v_after uuid := (p_arguments->>'afterId')::uuid;
  v_id uuid := (p_arguments->>'id')::uuid;
  v_session public.consultation_sessions;
  v_pharmacist public.pharmacist_profiles;
  v_target uuid;
  v_role text;
  v_status text := p_arguments->>'status';
  v_items jsonb;
  v_next uuid;
  v_count integer;
  v_code integer := 0;
  v_http integer := 200;
  v_message text := 'OK';
  v_data jsonb;
begin
  if v_limit < 1 or v_limit > 100 then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid limit');
  end if;
  if p_operation in ('directory','create','list','detail','cancel') then
    select u.role into v_role from public.users u where u.id = p_actor and u.deleted_at is null;
    if not found then return jsonb_build_object('code',4007,'httpStatus',403,'message','account unavailable'); end if;
  elsif p_operation not in ('sweep','claim_events','ack_event') then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','unsupported operation');
  end if;

  if p_operation = 'directory' then
    with page as (
      select u.id, u.full_name, p.specialties, coalesce(u.rating_avg,0) rating,
        coalesce(u.rating_count,0) rating_count, p.on_duty, f.name pharmacy_name, f.address pharmacy_address
      from public.pharmacist_profiles p join public.users u on u.id = p.user_id
      join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
      left join public.pharmacies f on f.pharmacist_id=p.user_id
      where p.consultation_setup_completed_at is not null and p.consultation_fee_vnd is not null
        and a.status = 'APPROVED' and u.role = 'PHARMACIST' and u.deleted_at is null and not p.suspended
        and (v_after is null or u.id > v_after)
      order by u.id limit v_limit + 1
    ), numbered as (select *, row_number() over(order by id) n from page)
    select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',full_name,'specialties',specialties,
      'rating',rating,'ratingCount',rating_count,'onDuty',on_duty,
      'pharmacyName',pharmacy_name,'pharmacyAddress',pharmacy_address) order by id) filter(where n <= v_limit),'[]'),
      case when count(*) > v_limit then (array_agg(id order by id))[v_limit] end
      into v_items, v_next from numbered;
    v_data := jsonb_build_object('items',v_items,'nextAfterId',v_next,'serverNow',v_now);

  elsif p_operation = 'create' then
    -- Patient role from current database, not stale or user-editable JWT metadata.
    if v_role not in ('PATIENT','USER','HOST','MEMBER') then
      return jsonb_build_object('code',4007,'httpStatus',403,'message','patient account required');
    end if;
    v_target := (p_arguments->>'pharmacistId')::uuid;
    if v_target is null or v_target = p_actor or nullif(btrim(p_arguments->>'topic'),'') is null
      or char_length(btrim(p_arguments->>'topic')) > 200 or char_length(p_arguments->>'requestNote') > 2000 then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid request');
    end if;
    -- Lock profile and approval/user rows: serializes creation with duty/suspension/review changes.
    select p.* into v_pharmacist from public.pharmacist_profiles p
      join public.users u on u.id = p.user_id
      join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
      where p.user_id = v_target and u.role = 'PHARMACIST' and u.deleted_at is null and a.status = 'APPROVED'
      for share of p,u,a;
    if not found or not v_pharmacist.on_duty or v_pharmacist.suspended
       or v_pharmacist.consultation_setup_completed_at is null or v_pharmacist.consultation_fee_vnd is null then
      return jsonb_build_object('code',4004,'httpStatus',409,'message','CONS_009');
    end if;
    v_now := clock_timestamp();
    insert into public.consultation_sessions(patient_id,pharmacist_id,topic,request_note,status,created_at)
      values(p_actor,v_target,btrim(p_arguments->>'topic'),nullif(btrim(p_arguments->>'requestNote'),''),'PENDING',v_now)
      returning * into v_session;
    insert into dfoi_consultation.request_events(session_id,recipient_id,recipient_role,status)
      values(v_session.id,v_target,'PHARMACIST','PENDING');
    v_data := jsonb_build_object('session',dfoi_consultation.session_dto(v_session,v_now),'serverNow',v_now);

  elsif p_operation in ('detail','cancel') then
    select * into v_session from public.consultation_sessions
      where id = v_id and p_actor in (patient_id,pharmacist_id) for update;
    if not found then return jsonb_build_object('code',4005,'httpStatus',404,'message','session not found'); end if;
    if p_operation = 'cancel' and (v_session.patient_id <> p_actor or v_role not in ('PATIENT','USER','HOST','MEMBER')) then
      return jsonb_build_object('code',4007,'httpStatus',403,'message','patient owner required');
    end if;
    v_now := clock_timestamp(); -- evaluate AFTER acquiring row lock, including an expiry crossed while waiting
    if v_session.status = 'PENDING' and v_session.created_at + interval '15 minutes' <= v_now then
      update public.consultation_sessions set status = 'EXPIRED', ended_at = created_at + interval '15 minutes'
        where id = v_id returning * into v_session;
      insert into dfoi_consultation.request_events(session_id,recipient_id,recipient_role,status)
        values(v_id,v_session.patient_id,'PATIENT','EXPIRED'),(v_id,v_session.pharmacist_id,'PHARMACIST','EXPIRED')
        on conflict do nothing;
    end if;
    if p_operation = 'cancel' then
      if v_session.status = 'PENDING' then
        update public.consultation_sessions set status = 'CANCELLED', cancelled_by = p_actor,
          ended_by = p_actor, ended_at = v_now where id = v_id returning * into v_session;
        insert into dfoi_consultation.request_events(session_id,recipient_id,recipient_role,status)
          values(v_id,v_session.pharmacist_id,'PHARMACIST','CANCELLED') on conflict do nothing;
      elsif v_session.status <> 'CANCELLED' then
        -- RETURN a conflict, don't RAISE: the expiry transition/outbox must commit despite refusal.
        return jsonb_build_object('code',4006,'httpStatus',409,'message','request no longer pending');
      end if;
    end if;
    v_data := jsonb_build_object('session',dfoi_consultation.session_dto(v_session,v_now),'serverNow',v_now);

  elsif p_operation = 'list' then
    if v_status is not null and v_status not in ('PENDING','ACTIVE','REJECTED','CANCELLED','EXPIRED','COMPLETED') then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid status');
    end if;
    -- Logical expiry on EVERY read, including filters; durable transition/outbox is performed by detail/cancel/sweep.
    with page as (
      select s as session_row, s.id from public.consultation_sessions s where p_actor in (s.patient_id,s.pharmacist_id)
        and (v_after is null or s.id > v_after)
        and (v_status is null or v_status = case when s.status = 'PENDING' and s.created_at + interval '15 minutes' <= v_now
          then 'EXPIRED' else s.status end)
      order by s.id limit v_limit + 1
    ), numbered as (select id, dfoi_consultation.session_dto(session_row,v_now) dto, row_number() over(order by id) n from page)
    select coalesce(jsonb_agg(dto order by id) filter(where n <= v_limit),'[]'),
      case when count(*) > v_limit then (array_agg(id order by id))[v_limit] end
      into v_items,v_next from numbered;
    v_data := jsonb_build_object('items',v_items,'nextAfterId',v_next,'serverNow',v_now);

  elsif p_operation = 'sweep' then
    with due as (select id from public.consultation_sessions
      where status = 'PENDING' and created_at + interval '15 minutes' <= v_now
      order by created_at,id for update skip locked limit v_limit),
    changed as (update public.consultation_sessions s set status = 'EXPIRED', ended_at = s.created_at + interval '15 minutes'
      from due where s.id = due.id and s.status = 'PENDING' returning s.*),
    events as (insert into dfoi_consultation.request_events(session_id,recipient_id,recipient_role,status)
      select c.id,r.id,r.role,'EXPIRED' from changed c
        cross join lateral (values(c.patient_id,'PATIENT'),(c.pharmacist_id,'PHARMACIST')) r(id,role)
      on conflict do nothing returning id)
    select count(*) into v_count from changed;
    v_data := jsonb_build_object('expired',v_count);

  elsif p_operation = 'claim_events' then
    with due as (select e.id from dfoi_consultation.request_events e
      where e.delivered_at is null and (e.lease_until is null or e.lease_until <= v_now)
        and ((p_arguments->>'sessionId') is null or e.session_id = (p_arguments->>'sessionId')::uuid)
      order by e.created_at,e.id for update skip locked limit v_limit),
    claimed as (update dfoi_consultation.request_events e set lease_id = gen_random_uuid(),
      lease_until = v_now + interval '2 minutes', attempted_at = v_now, attempts = attempts + 1
      from due where e.id = due.id returning e.*)
    select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'leaseId',e.lease_id,'sessionId',e.session_id,
      'status',e.status,'recipientRole',e.recipient_role,
      'routeId',case when e.recipient_role = 'PHARMACIST' then 'pharmacist.consultationRequests'
        when e.status = 'ACTIVE' then 'patient.consultationChat' else 'patient.consultationRequest' end,
      'token',u.fcm_token) order by e.created_at,e.id),'[]') into v_data
      from claimed e left join public.users u on u.id = e.recipient_id and u.deleted_at is null;

  elsif p_operation = 'ack_event' then
    if p_arguments->>'outcome' not in ('SENT','NO_DEVICE','DEAD_TOKEN') then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid outcome');
    end if;
    update dfoi_consultation.request_events set delivered_at = v_now, outcome = p_arguments->>'outcome'
      where id = v_id and lease_id = (p_arguments->>'leaseId')::uuid and delivered_at is null;
    get diagnostics v_count = row_count;
    v_data := jsonb_build_object('acknowledged',v_count);
  end if;
  return jsonb_build_object('code',v_code,'httpStatus',v_http,'message',v_message,'data',v_data);
end;
$$;

create or replace function dfoi_consultation.booking_free_slots(p_pharmacist uuid, p_now timestamptz)
returns table(starts_at timestamptz, ends_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $fn$
  with prof as (
    select make_interval(mins => p.booking_slot_minutes) len
      from public.pharmacist_profiles p
      join public.users u on u.id = p.user_id
      join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
     where p.user_id = p_pharmacist and u.role = 'PHARMACIST' and u.deleted_at is null
       and p.consultation_setup_completed_at is not null and p.consultation_fee_vnd is not null
       and a.status = 'APPROVED' and not p.suspended
  ), days as (
    select (p_now at time zone 'Asia/Ho_Chi_Minh')::date + i as d from generate_series(0, 6) i
  ), windows as (
    select (days.d + w.starts_at) at time zone 'Asia/Ho_Chi_Minh' as ws,
           (days.d + w.ends_at) at time zone 'Asia/Ho_Chi_Minh' as we
      from days
      join public.availability_periods w on w.user_id = p_pharmacist and w.weekday = extract(isodow from days.d)
  ), slots as (
    select s, s + prof.len as e
      from windows, prof, generate_series(windows.ws, windows.we - prof.len, prof.len) s
  )
  select distinct slots.s, slots.e
    from slots
   where slots.s >= p_now + interval '1 hour'
     and not exists (
       select 1 from public.consultation_bookings b
        where b.pharmacist_id = p_pharmacist
          and b.status in ('REQUESTED','CONFIRMED')
          and dfoi_consultation.booking_status(b, p_now) in ('REQUESTED','CONFIRMED')
          and tstzrange(b.starts_at, b.ends_at) && tstzrange(slots.s, slots.e))
     and not exists (
       select 1 from public.consultation_slot_holds h
        where h.pharmacist_id = p_pharmacist and h.released_at is null and h.expires_at > p_now
          and tstzrange(h.starts_at, h.ends_at) && tstzrange(slots.s, slots.e))
   order by slots.s;
$fn$;

notify pgrst, 'reload schema';
commit;
