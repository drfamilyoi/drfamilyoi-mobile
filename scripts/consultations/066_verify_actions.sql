-- AFTER066 and trigger review. Huy specifically authorized agent execution2026-10-12.
-- Behavior assertions PASS; ROLLBACK completed; fixture Auth/profile/session counts0.
-- Future execution still requires write authorization, not merely read-only permission.
-- Synthetic non-login Auth fixtures, no passwords/real tokens/PHI/providers. All writes ROLLBACK.
-- Unique intentionally invalid token strings below are used only in this SQL transaction, never sent.
-- On any exception manually ROLLBACK before proceeding.
begin;
do $$
declare
  a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
  sid uuid:=gen_random_uuid(); sid2 uuid:=gen_random_uuid(); mid uuid:=gen_random_uuid(); mid2 uuid:=gen_random_uuid(); mid3 uuid:=gen_random_uuid();
  r jsonb; e jsonb; e2 jsonb; state text; cursor_text text;
  old_token text:='dfoi239-not-a-device-'||gen_random_uuid()::text;
  new_token text:='dfoi239-not-a-device-'||gen_random_uuid()::text;
begin
  insert into auth.users(id,email,aud,role,raw_app_meta_data,raw_user_meta_data)
    select id,'dfoi239-rollback-'||id::text||'@example.invalid','authenticated','authenticated','{}'::jsonb,
      jsonb_build_object('full_name','DFOI239 synthetic fixture') from unnest(array[a,b,outsider]) id;
  if (select count(*) from public.users where id in(a,b,outsider))<>3
    or exists(select 1 from public.users where id in(a,b,outsider) and fcm_token is not null) then
    raise exception 'FAIL: safe fixture profiles';
  end if;
  -- Trusted fixture setup only; chat participant auth is independent of pharmacist directory eligibility.
  insert into public.consultation_sessions(id,patient_id,pharmacist_id,topic,status,accepted_at)
    values(sid,a,b,'DFOI239 rollback synthetic','ACTIVE',clock_timestamp()),
      (sid2,a,b,'DFOI239 rollback synthetic peer','ACTIVE',clock_timestamp());
  foreach state in array array['send_message','message_history'] loop
    r:=public.consultation_chat_api(state,outsider,jsonb_build_object('id',sid,'messageId',mid,'content','Synthetic text'));
    if r->>'code'<>'4012' or r->>'httpStatus'<>'403' then raise exception 'FAIL: unrelated403'; end if;
  end loop;
  r:=public.consultation_chat_api('send_message',a,jsonb_build_object('id',sid,'messageId',mid,'content','Synthetic text'));
  if r->>'code'<>'0' or r->'data'->>'duplicate'<>'false' or r->'data'->'message'->>'sequence'<>'1' then
    raise exception 'FAIL: first send';
  end if;
  r:=public.consultation_chat_api('send_message',a,jsonb_build_object('id',sid,'messageId',mid,'content','Synthetic text'));
  if r->>'code'<>'0' or r->'data'->>'duplicate'<>'true'
    or (select count(*) from public.chat_messages where session_id=sid)<>1
    or (select count(*) from dfoi_consultation.message_events where message_id=mid)<>1 then
    raise exception 'FAIL: exact UUID retry/message/event cardinality';
  end if;
  r:=public.consultation_chat_api('send_message',a,jsonb_build_object('id',sid,'messageId',mid,'content','Different text'));
  if r->>'code'<>'4014' or r ? 'data' then raise exception 'FAIL: content conflict/privacy'; end if;
  r:=public.consultation_chat_api('send_message',b,jsonb_build_object('id',sid,'messageId',mid,'content','Synthetic text'));
  if r->>'code'<>'4014' then raise exception 'FAIL: sender conflict'; end if;
  r:=public.consultation_chat_api('send_message',a,jsonb_build_object('id',sid2,'messageId',mid,'content','Synthetic text'));
  if r->>'code'<>'4014' then raise exception 'FAIL: session conflict'; end if;
  r:=public.consultation_chat_api('send_message',b,jsonb_build_object('id',sid,'messageId',mid2,'content','Synthetic reply'));
  if r->'data'->'message'->>'sequence'<>'2' then raise exception 'FAIL: sequence2'; end if;
  r:=public.consultation_chat_api('message_history',b,jsonb_build_object('id',sid,'limit',1));
  if r->'data'->>'hasMore'<>'true' or r->'data'->>'nextAfter'<>'1'
    or r->'data'->>'highWater'<>'2' or r->'data'->'items'->0->>'id'<>mid::text then
    raise exception 'FAIL: first history page';
  end if;
  cursor_text:=r->'data'->>'nextAfter';
  r:=public.consultation_chat_api('message_history',a,jsonb_build_object('id',sid,'after',cursor_text,'limit',1));
  if r->'data'->>'hasMore'<>'false' or r->'data'->>'nextAfter'<>'2'
    or r->'data'->'items'->0->>'id'<>mid2::text then raise exception 'FAIL: second history page'; end if;
  r:=public.consultation_chat_api('message_history',a,jsonb_build_object('id',sid,'after','2'));
  if jsonb_array_length(r->'data'->'items')<>0 or r->'data'->>'nextAfter'<>'2' then
    raise exception 'FAIL: empty incremental page retains cursor';
  end if;
  r:=public.consultation_chat_api('message_history',a,jsonb_build_object('id',sid,'after','3'));
  if r->>'code'<>'4001' then raise exception 'FAIL: future cursor refused'; end if;
  -- Only the actual sender can claim/ack its event.
  r:=public.consultation_chat_api('claim_message_event',b,jsonb_build_object('id',sid,'messageId',mid));
  if r->>'code'<>'4012' then raise exception 'FAIL: foreign event claim'; end if;
  e:=public.consultation_chat_api('claim_message_event',a,jsonb_build_object('id',sid,'messageId',mid))->'data';
  if e->>'leaseId' is null or e->>'token' is not null or e->>'recipientRole'<>'PHARMACIST'
    or e->>'routeId'<>'pharmacist.consultationChat' then raise exception 'FAIL: claim/routing/no device'; end if;
  e2:=public.consultation_chat_api('claim_message_event',a,jsonb_build_object('id',sid,'messageId',mid))->'data';
  if e2<>'null'::jsonb then raise exception 'FAIL: simultaneous live lease'; end if;
  r:=public.consultation_chat_api('ack_message_event',a,jsonb_build_object('id',sid,'messageId',mid,'leaseId',gen_random_uuid(),'outcome','SENT'));
  if r->'data'->>'acknowledged'<>'0' then raise exception 'FAIL: stale ack'; end if;
  r:=public.consultation_chat_api('ack_message_event',a,jsonb_build_object('id',sid,'messageId',mid,'leaseId',e->>'leaseId','outcome','RETRY','retryAfterSeconds',300));
  if r->'data'->>'acknowledged'<>'1'
    or not exists(select 1 from dfoi_consultation.message_events where message_id=mid
      and finished_at is null and outcome='RETRY' and next_attempt_at>=attempted_at+interval '300 seconds'
      and lease_id is null and lease_token is null) then raise exception 'FAIL: durable delayed retry'; end if;
  e2:=public.consultation_chat_api('claim_message_event',a,jsonb_build_object('id',sid,'messageId',mid))->'data';
  if e2<>'null'::jsonb then raise exception 'FAIL: retry backoff'; end if;
  -- Trusted fixture adjustment simulates elapsed time, no waiting or provider.
  update dfoi_consultation.message_events set next_attempt_at=clock_timestamp()-interval '1 second' where message_id=mid;
  e:=public.consultation_chat_api('claim_message_event',a,jsonb_build_object('id',sid,'messageId',mid))->'data';
  r:=public.consultation_chat_api('ack_message_event',a,jsonb_build_object('id',sid,'messageId',mid,'leaseId',e->>'leaseId','outcome','NO_DEVICE'));
  if r->'data'->>'acknowledged'<>'1' then raise exception 'FAIL: terminal NO_DEVICE'; end if;
  e2:=public.consultation_chat_api('claim_message_event',a,jsonb_build_object('id',sid,'messageId',mid))->'data';
  if e2<>'null'::jsonb then raise exception 'FAIL: terminal event resent'; end if;
  if (select attempts from dfoi_consultation.message_events where message_id=mid)<>2 then raise exception 'FAIL: attempts count'; end if;
  -- Expired lease recovery, stale-ack rejection and rotated-token compare-and-clear.
  update public.users set fcm_token=old_token where id=a;
  e:=public.consultation_chat_api('claim_message_event',b,jsonb_build_object('id',sid,'messageId',mid2))->'data';
  update dfoi_consultation.message_events set lease_until=clock_timestamp()-interval '1 second' where message_id=mid2;
  r:=public.consultation_chat_api('ack_message_event',b,jsonb_build_object('id',sid,'messageId',mid2,'leaseId',e->>'leaseId','outcome','SENT'));
  if r->'data'->>'acknowledged'<>'0' then raise exception 'FAIL: expired lease ack'; end if;
  e2:=public.consultation_chat_api('claim_message_event',b,jsonb_build_object('id',sid,'messageId',mid2))->'data';
  if e2->>'leaseId' is null or e2->>'leaseId'=e->>'leaseId' then raise exception 'FAIL: expired lease reclaim'; end if;
  update public.users set fcm_token=new_token where id=a;
  r:=public.consultation_chat_api('ack_message_event',b,jsonb_build_object('id',sid,'messageId',mid2,'leaseId',e2->>'leaseId','outcome','DEAD_TOKEN'));
  if r->'data'->>'acknowledged'<>'1' or (select fcm_token from public.users where id=a) is distinct from new_token then
    raise exception 'FAIL: rotated token was removed';
  end if;
  r:=public.consultation_chat_api('send_message',b,jsonb_build_object('id',sid,'messageId',mid3,'content','Synthetic dead-token check'));
  e:=public.consultation_chat_api('claim_message_event',b,jsonb_build_object('id',sid,'messageId',mid3))->'data';
  r:=public.consultation_chat_api('ack_message_event',b,jsonb_build_object('id',sid,'messageId',mid3,'leaseId',e->>'leaseId','outcome','DEAD_TOKEN'));
  if r->'data'->>'acknowledged'<>'1' or (select fcm_token from public.users where id=a) is not null then
    raise exception 'FAIL: matching dead token not cleared';
  end if;
  -- Completion invariant simulation, NOT implementation/evidence of later244 endpoint.
  update public.consultation_sessions set status='COMPLETED',ended_at=clock_timestamp(),ended_by=a where id=sid;
  r:=public.consultation_chat_api('send_message',a,jsonb_build_object('id',sid,'messageId',mid,'content','Synthetic text'));
  if r->>'code'<>'0' or r->'data'->>'duplicate'<>'true' or r->'data'->'session'->>'status'<>'COMPLETED' then
    raise exception 'FAIL: completed exact retry'; end if;
  r:=public.consultation_chat_api('message_history',b,jsonb_build_object('id',sid));
  if jsonb_array_length(r->'data'->'items')<>3 or r->'data'->'session'->>'status'<>'COMPLETED' then
    raise exception 'FAIL: preserved completed history'; end if;
  foreach state in array array['PENDING','REJECTED','CANCELLED','EXPIRED','COMPLETED'] loop
    update public.consultation_sessions set status=state where id=sid2;
    r:=public.consultation_chat_api('send_message',a,jsonb_build_object('id',sid2,'messageId',gen_random_uuid(),'content','Synthetic blocked'));
    if r->>'code'<>'4013' then raise exception 'FAIL: inactive new message'; end if;
  end loop;
  begin
    update public.chat_messages set content='Changed' where id=mid;
    raise exception 'FAIL: mutation accepted';
  exception when check_violation then null;
  end;
  if (select count(*) from public.chat_messages where session_id in(sid,sid2))<>3 then raise exception 'FAIL: final cardinality'; end if;
  raise notice 'PASS DFOI239 rollback behavior assertions (not concurrent/API/device evidence)';
end $$;
rollback;
