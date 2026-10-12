-- DFOI-239 PREPARED ONLY. Huy: run 066_preflight.sql, then apply ONCE, then verification.
-- Never rerun/modify 063/064. No message/provider/database operation was executed by the agent.
begin;
-- Prevent legacy/direct writers during numbering and installation. No legacy content/status conversion.
lock table public.consultation_sessions in share row exclusive mode;
lock table public.chat_messages in access exclusive mode;
do $$
declare expected record;
begin
  for expected in select * from (values
    ('dfoi_consultation.request_api(text,uuid,jsonb)','b1e7bdddda76fdd297e8bfbb37f53144'),
    ('dfoi_consultation.pharmacist_request_api(text,uuid,jsonb)','6132a115064607bfd0014063cbdc8221'),
    ('dfoi_consultation.session_dto(public.consultation_sessions,timestamp with time zone)','3ecd2748b9d126f64b57f3275c2d881a'),
    ('public.consultation_request_api(text,uuid,jsonb)','a94a5c54cd1713e416a0b0717827d751')) x(signature,fingerprint)
  loop
    if not exists(select 1 from pg_proc where oid=to_regprocedure(expected.signature)
      and md5(btrim(replace(prosrc,chr(13),''),E' \n\t\r'))=expected.fingerprint) then
      raise exception 'DFOI-239: unknown predecessor function; stop and review';
    end if;
  end loop;
  if exists(select 1 from pg_trigger where tgrelid='public.chat_messages'::regclass and not tgisinternal) then
    raise exception 'DFOI-239: existing chat trigger requires review before migration';
  end if;
  if to_regprocedure('dfoi_consultation.pharmacist_request_api(text,uuid,jsonb)') is null
    or to_regprocedure('dfoi_consultation.session_dto(public.consultation_sessions,timestamp with time zone)') is null
    or not exists(select 1 from pg_constraint where conrelid='dfoi_consultation.request_events'::regclass
      and conname='request_events_status_check' and pg_get_constraintdef(oid) like '%ACTIVE%') then
    raise exception 'DFOI-239: 063/064 prerequisite missing; stop';
  end if;
  if has_function_privilege('anon','public.consultation_request_api(text,uuid,jsonb)','EXECUTE')
    or has_function_privilege('authenticated','public.consultation_request_api(text,uuid,jsonb)','EXECUTE') then
    raise exception 'DFOI-239: predecessor ACL differs; stop';
  end if;
  if exists(select 1 from public.chat_messages m left join public.consultation_sessions s on s.id=m.session_id
    where s.id is null or m.sender_id is null or m.sender_id not in(s.patient_id,s.pharmacist_id)
      or m.created_at is null or m.message_type is distinct from 'TEXT'
      or m.content is null or m.content !~ '[^[:space:]]' or char_length(m.content)>4000) then
    raise exception 'DFOI-239: incompatible legacy messages; review preflight, never silently convert';
  end if;
end $$;

alter table public.chat_messages add column message_sequence bigint;
with numbered as (select id,row_number() over(partition by session_id order by created_at,id) n
  from public.chat_messages)
update public.chat_messages m set message_sequence=n.n from numbered n where n.id=m.id;
alter table public.chat_messages
  alter column session_id set not null, alter column sender_id set not null,
  alter column created_at set not null, alter column message_type set not null,
  alter column message_sequence set not null,
  add constraint chat_message_sequence_positive check(message_sequence>0),
  add constraint chat_session_sequence_unique unique(session_id,message_sequence);

create table dfoi_consultation.message_counters (
  session_id uuid primary key references public.consultation_sessions(id),
  last_sequence bigint not null check(last_sequence>=0)
);
insert into dfoi_consultation.message_counters select session_id,max(message_sequence)
  from public.chat_messages group by session_id;
create table dfoi_consultation.message_events (
  message_id uuid primary key references public.chat_messages(id),
  recipient_id uuid not null references public.users(id),
  created_at timestamptz not null default clock_timestamp(),
  lease_id uuid, lease_until timestamptz, lease_token text,
  attempts integer not null default 0, attempted_at timestamptz,
  next_attempt_at timestamptz, finished_at timestamptz,
  outcome text check(outcome in('SENT','NO_DEVICE','DEAD_TOKEN','RETRY'))
);
alter table dfoi_consultation.message_counters enable row level security;
alter table dfoi_consultation.message_events enable row level security;
revoke all on dfoi_consultation.message_counters,dfoi_consultation.message_events
  from public,anon,authenticated,service_role;
-- Existing chat restrictions stay closed. Revoke privileged direct writes too: only the narrow RPC writes.
revoke all on public.chat_messages from public,anon,authenticated,service_role;
do $$
declare cols text;
begin
  select string_agg(quote_ident(column_name),',') into cols from information_schema.columns
    where table_schema='public' and table_name='chat_messages';
  execute format('revoke select (%s),insert (%s),update (%s),references (%s) on public.chat_messages from public,anon,authenticated,service_role',cols,cols,cols,cols);
end $$;

-- Every insertion must take the SAME session row lock before allocating sequence.
-- A plain nextval/global identity is insufficient: allocation order can differ from commit order.
create function dfoi_consultation.number_message() returns trigger
language plpgsql security definer set search_path='' as $$
declare s public.consultation_sessions;
begin
  select * into s from public.consultation_sessions where id=new.session_id for update;
  if not found or new.sender_id not in(s.patient_id,s.pharmacist_id) or s.status<>'ACTIVE'
    or new.message_type is distinct from 'TEXT' or new.content is null
    or new.content !~ '[^[:space:]]' or char_length(new.content)>4000 then
    raise exception 'invalid chat insertion' using errcode='23514';
  end if;
  insert into dfoi_consultation.message_counters(session_id,last_sequence) values(s.id,1)
    on conflict(session_id) do update set last_sequence=dfoi_consultation.message_counters.last_sequence+1
    returning last_sequence into new.message_sequence;
  new.created_at:=clock_timestamp();
  return new;
end $$;
revoke all on function dfoi_consultation.number_message() from public,anon,authenticated,service_role;
create trigger chat_number_before_insert before insert on public.chat_messages
  for each row execute function dfoi_consultation.number_message();

-- Keep cursor/order/idempotency fields immutable; later read receipts may change is_read separately.
create function dfoi_consultation.keep_message_immutable() returns trigger
language plpgsql set search_path='' as $$
begin
  if row(new.id,new.session_id,new.sender_id,new.content,new.message_type,new.message_sequence,new.created_at)
    is distinct from row(old.id,old.session_id,old.sender_id,old.content,old.message_type,old.message_sequence,old.created_at) then
    raise exception 'chat message is immutable' using errcode='23514';
  end if;
  return new;
end $$;
revoke all on function dfoi_consultation.keep_message_immutable() from public,anon,authenticated,service_role;
create trigger chat_immutable_before_update before update on public.chat_messages
  for each row execute function dfoi_consultation.keep_message_immutable();

create function dfoi_consultation.message_dto(m public.chat_messages) returns jsonb
language sql stable set search_path='' as $$
  select jsonb_build_object('id',m.id,'sessionId',m.session_id,'senderId',m.sender_id,
    'messageType',m.message_type,'content',m.content,'sequence',m.message_sequence::text,'createdAt',m.created_at);
$$;
revoke all on function dfoi_consultation.message_dto(public.chat_messages) from public,anon,authenticated,service_role;

create function dfoi_consultation.chat_api(p_operation text,p_actor uuid,p_arguments jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  s public.consultation_sessions;
  m public.chat_messages;
  e dfoi_consultation.message_events;
  v_id uuid:=(p_arguments->>'id')::uuid;
  v_message uuid:=(p_arguments->>'messageId')::uuid;
  v_content text:=p_arguments->>'content';
  v_limit integer:=coalesce((p_arguments->>'limit')::integer,50);
  v_after bigint:=coalesce((p_arguments->>'after')::bigint,0);
  v_high bigint; v_next bigint; v_more boolean; v_items jsonb; v_data jsonb;
  v_now timestamptz; v_duplicate boolean:=false; v_recipient uuid; v_token text;
  v_outcome text:=p_arguments->>'outcome';
begin
  if p_operation is null or p_operation not in('send_message','message_history','claim_message_event','ack_message_event')
    or v_limit<1 or v_limit>100 or v_after<0 then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid chat operation or page');
  end if;
  if p_actor is null or not exists(select 1 from public.users where id=p_actor and deleted_at is null) then
    return jsonb_build_object('code',4007,'httpStatus',403,'message','account unavailable');
  end if;
  -- Missing and unrelated sessions share 403, as required by Jira48 AC5.
  -- Same lock as current decisions/cancel and future244 completion; no duty gate for ACTIVE chat.
  select * into s from public.consultation_sessions where id=v_id and p_actor in(patient_id,pharmacist_id) for update;
  if not found then return jsonb_build_object('code',4012,'httpStatus',403,'message','chat access denied'); end if;
  v_now:=clock_timestamp();

  if p_operation='send_message' then
    if v_message is null or v_content is null or v_content !~ '[^[:space:]]' or char_length(v_content)>4000 then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid message content');
    end if;
    -- Cross-session same UUID is serialized independently of its session lock.
    -- Returning only a generic conflict never reveals another message/session/content.
    perform pg_advisory_xact_lock(hashtextextended(v_message::text,239));
    select * into m from public.chat_messages where id=v_message;
    if found then
      if m.session_id<>s.id or m.sender_id<>p_actor or m.content is distinct from v_content or m.message_type<>'TEXT' then
        return jsonb_build_object('code',4014,'httpStatus',409,'message','message UUID conflict');
      end if;
      v_duplicate:=true; -- Exact retry after completion reports the saved message, never inserts/reactivates.
    else
      if s.status<>'ACTIVE' then
        return jsonb_build_object('code',4013,'httpStatus',409,'message','session is not ACTIVE');
      end if;
      insert into public.chat_messages(id,session_id,sender_id,message_type,content)
        values(v_message,s.id,p_actor,'TEXT',v_content) returning * into m;
      v_recipient:=case when p_actor=s.patient_id then s.pharmacist_id else s.patient_id end;
      insert into dfoi_consultation.message_events(message_id,recipient_id) values(m.id,v_recipient);
    end if;
    v_now:=clock_timestamp();
    v_data:=jsonb_build_object('message',dfoi_consultation.message_dto(m),'duplicate',v_duplicate,
      'session',dfoi_consultation.session_dto(s,v_now),'serverNow',v_now);

  elsif p_operation='message_history' then
    select coalesce((select last_sequence from dfoi_consultation.message_counters where session_id=s.id),0) into v_high;
    if v_after>v_high then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','cursor exceeds session history');
    end if;
    with page as (select cm as message_row,cm.message_sequence from public.chat_messages cm where session_id=s.id
      and message_sequence>v_after order by message_sequence limit v_limit+1),
    numbered as (select *,row_number() over(order by message_sequence) n from page)
    select coalesce(jsonb_agg(dfoi_consultation.message_dto(message_row)
        order by message_sequence) filter(where n<=v_limit),'[]'::jsonb),
      coalesce(max(message_sequence) filter(where n<=v_limit),v_after),count(*)>v_limit
      into v_items,v_next,v_more from numbered;
    v_data:=jsonb_build_object('items',v_items,'nextAfter',v_next::text,'hasMore',v_more,'highWater',v_high::text,
      'session',dfoi_consultation.session_dto(s,v_now),'serverNow',v_now);

  else
    select * into m from public.chat_messages where id=v_message and session_id=s.id and sender_id=p_actor;
    if not found then return jsonb_build_object('code',4012,'httpStatus',403,'message','chat access denied'); end if;
    select * into e from dfoi_consultation.message_events where message_id=m.id for update;
    if not found then return jsonb_build_object('code',0,'data',null); end if; -- legacy rows have no push event
    if p_operation='claim_message_event' then
      if e.finished_at is not null or e.lease_until>v_now or e.next_attempt_at>v_now then
        return jsonb_build_object('code',0,'data',null);
      end if;
      select fcm_token into v_token from public.users where id=e.recipient_id and deleted_at is null;
      update dfoi_consultation.message_events set lease_id=gen_random_uuid(),lease_until=v_now+interval '2 minutes',
        lease_token=v_token,attempted_at=v_now,attempts=attempts+1 where message_id=m.id returning * into e;
      v_data:=jsonb_build_object('leaseId',e.lease_id,'token',v_token,
        'senderName',left(coalesce((select nullif(full_name,'') from public.users where id=p_actor),'DrFamilyOi'),100),
        'preview',left(regexp_replace(m.content,'[[:space:]]+',' ','g'),120),'sequence',m.message_sequence::text,
        'recipientRole',case when e.recipient_id=s.patient_id then 'PATIENT' else 'PHARMACIST' end,
        'routeId',case when e.recipient_id=s.patient_id then 'patient.consultationChat' else 'pharmacist.consultationChat' end);
    else
      if v_outcome is null or v_outcome not in('SENT','NO_DEVICE','DEAD_TOKEN','RETRY') then
        return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid message event outcome');
      end if;
      if e.finished_at is null and e.lease_id=(p_arguments->>'leaseId')::uuid and e.lease_until>v_now then
        -- Never erase a new token that rotated while the provider call was in flight.
        if v_outcome='DEAD_TOKEN' then
          update public.users set fcm_token=null where id=e.recipient_id and fcm_token=e.lease_token;
        end if;
        update dfoi_consultation.message_events set outcome=v_outcome,
          finished_at=case when v_outcome='RETRY' then null else v_now end,
          next_attempt_at=case when v_outcome='RETRY' then v_now+make_interval(secs=>
            greatest(least(3600,60*power(2,least(e.attempts-1,6)))+floor(random()*30),
              coalesce((p_arguments->>'retryAfterSeconds')::integer,0))) else null end,
          lease_id=null,lease_until=null,lease_token=null where message_id=m.id;
        v_data:=jsonb_build_object('acknowledged',1);
      else v_data:=jsonb_build_object('acknowledged',0);
      end if;
    end if;
  end if;
  return jsonb_build_object('code',0,'httpStatus',200,'message','OK','data',v_data);
end $$;
revoke all on function dfoi_consultation.chat_api(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function dfoi_consultation.chat_api(text,uuid,jsonb) to service_role;
create function public.consultation_chat_api(p_operation text,p_actor uuid,p_arguments jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$
  select dfoi_consultation.chat_api(p_operation,p_actor,p_arguments);
$$;
revoke all on function public.consultation_chat_api(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.consultation_chat_api(text,uuid,jsonb) to service_role;
notify pgrst,'reload schema';
commit;
