-- DFOI-368. Huy-manual only. Additive, no rating cache backfill or complaint changes.
begin;

create or replace function public.pharmacist_reviews_filtered(
  p_actor uuid, p_limit int default 20, p_offset int default 0,
  p_min_rating int default null, p_max_rating int default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb; total bigint; items jsonb;
begin
  if not exists(select 1 from public.users where id=p_actor and role='PHARMACIST' and deleted_at is null) then
    raise exception 'forbidden: pharmacist only';
  end if;
  if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset<0
    or coalesce(p_min_rating,1) not between 1 and 5 or coalesce(p_max_rating,5) not between 1 and 5
    or coalesce(p_min_rating,1)>coalesce(p_max_rating,5) then raise exception 'invalid: review paging or filter'; end if;
  select jsonb_build_object('ratingAvg',coalesce(round(avg(rating)::numeric,2),0),'ratingCount',count(*),
    'histogram',jsonb_build_object('1',count(*) filter(where rating=1),'2',count(*) filter(where rating=2),
      '3',count(*) filter(where rating=3),'4',count(*) filter(where rating=4),'5',count(*) filter(where rating=5)))
    into result from public.consultation_sessions where pharmacist_id=p_actor and rating between 1 and 5;
  select count(*) into total from public.consultation_sessions where pharmacist_id=p_actor
    and rating between coalesce(p_min_rating,1) and coalesce(p_max_rating,5);
  select coalesce(jsonb_agg(jsonb_build_object('sessionId',x.id,'rating',x.rating,'feedback',nullif(btrim(x.feedback),''),
      'topic',x.topic,'ratedAt',x.rated_at,'patientFirstName',
      coalesce(nullif(regexp_replace(btrim(u.full_name),'^.*[[:space:]]',''),''),'Bệnh nhân'))
      order by x.rated_at desc nulls last,x.id),'[]'::jsonb) into items
    from (select * from public.consultation_sessions where pharmacist_id=p_actor
      and rating between coalesce(p_min_rating,1) and coalesce(p_max_rating,5)
      order by rated_at desc nulls last,id limit p_limit offset p_offset) x
    left join public.users u on u.id=x.patient_id;
  return result || jsonb_build_object('items',items,'filteredCount',total,'hasMore',p_offset+jsonb_array_length(items)<total);
end $$;

-- Keep the exact original RPC signature; no ambiguous default-argument overload.
create or replace function public.pharmacist_reviews(p_actor uuid,p_limit int default 20,p_offset int default 0)
returns jsonb language sql stable security definer set search_path='' as $$
  select public.pharmacist_reviews_filtered(p_actor,p_limit,p_offset,null,null);
$$;

-- Exact older own rated consultation. No patient id/full name/contact/EMR or active-room capability.
-- Chat and calls are paged independently using immutable message sequence and call ordinal.
create or replace function public.pharmacist_review_history(p_actor uuid,p_session uuid,p_after bigint default 0)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare s public.consultation_sessions; messages jsonb; calls jsonb; more boolean; next_seq bigint;
begin
  if not exists(select 1 from public.users where id=p_actor and role='PHARMACIST' and deleted_at is null) then
    raise exception 'forbidden: pharmacist only'; end if;
  select * into s from public.consultation_sessions where id=p_session and pharmacist_id=p_actor
    and status='COMPLETED' and rating between 1 and 5;
  if not found then raise exception 'forbidden: not your completed reviewed consultation'; end if;
  if p_after is null or p_after<0 then raise exception 'invalid: after'; end if;
  with page as (select id,content,message_type,message_sequence,created_at,sender_id
      from public.chat_messages where session_id=s.id and message_sequence>p_after
      order by message_sequence limit 51), numbered as (select *,row_number() over(order by message_sequence) n from page)
    select coalesce(jsonb_agg(jsonb_build_object('id',id,'content',content,'type',message_type,
      'sequence',message_sequence::text,'createdAt',created_at,'mine',sender_id=p_actor)
      order by message_sequence) filter(where n<=50),'[]'::jsonb),
      coalesce(max(message_sequence) filter(where n<=50),p_after),count(*)>50
    into messages,next_seq,more from numbered;
  -- Calls are summary-only and bounded; no room id, tokens, join or callback/device metadata.
  select coalesce(jsonb_agg(jsonb_build_object('type',type,'startedAt',started_at,
    'connectedAt',connected_at,'endedAt',ended_at) order by started_at,id),'[]'::jsonb)
    into calls from public.call_records where session_id=s.id;
  return jsonb_build_object('sessionId',s.id,'topic',s.topic,'endedAt',s.ended_at,
    'note',(public.consult_note_get(p_actor,s.id)->>'content'),'messages',messages,'calls',calls,
    'nextAfter',case when more then next_seq::text end,'readOnly',true);
end $$;

revoke all on function public.pharmacist_reviews_filtered(uuid,int,int,int,int) from public,anon,authenticated;
revoke all on function public.pharmacist_reviews(uuid,int,int) from public,anon,authenticated;
revoke all on function public.pharmacist_review_history(uuid,uuid,bigint) from public,anon,authenticated;
grant execute on function public.pharmacist_reviews_filtered(uuid,int,int,int,int) to service_role;
grant execute on function public.pharmacist_reviews(uuid,int,int) to service_role;
grant execute on function public.pharmacist_review_history(uuid,uuid,bigint) to service_role;
notify pgrst,'reload schema';
commit;
