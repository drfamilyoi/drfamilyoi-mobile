-- 085 · Tệp đính kèm cho ghi chú yêu cầu/lịch hẹn và chat tư vấn (DFOI-335, UC-69).
--
-- Ảnh, video, tài liệu nằm trong bucket riêng tư `consultation-attachments`, đường dẫn
-- `<uid người tải>/<id tệp>/<tên tệp>` (luật số 3 của CLAUDE.md). Mỗi tệp có một dòng
-- `consultation_attachments`; client chỉ tự ghi dòng của mình khi chưa gắn vào đâu, và không bao giờ
-- tự gắn: gắn vào ghi chú qua `link_consultation_note_attachments` (thanh toán PENDING của chính mình,
-- trước khi mở cổng), gắn vào tin nhắn qua `send_message` của chat_api (BE).
--
-- Ghi chú đi theo `payment_id`: yêu cầu/lịch hẹn chỉ được tạo ở confirm_payment (082), nên lúc người dùng
-- bấm gửi chưa có phiên nào để gắn. Thanh toán đã nối `session_id` / `booking_id` thì người của phiên/lịch
-- đọc được; confirm_payment không đổi.
--
-- Tin nhắn có tệp mang `message_type = 'ATTACHMENT'`, chú thích được để trống. `message_dto` trả thêm
-- `attachments[]`; push không có chú thích thì ghi "📎 N tệp đính kèm".
--
-- Chạy sau 066 + 082. Chạy được nhiều lần. Deploy BE có `attachmentIds` sau khi chạy; app bản cũ vẫn chạy
-- (tin chữ không đổi gì), nhưng bản cũ thấy tin ATTACHMENT như tin chữ có chú thích rỗng.

begin;

-- ---- Bucket ------------------------------------------------------------------------------------
-- 50 MB = trần tải lên của gói Supabase miễn phí.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('consultation-attachments', 'consultation-attachments', false, 52428800, array[
  'image/jpeg', 'image/png', 'image/webp', 'image/gif', 'image/heic', 'image/heif',
  'video/mp4', 'video/quicktime', 'video/3gpp', 'video/webm',
  'application/pdf', 'text/plain',
  'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.ms-excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.ms-powerpoint', 'application/vnd.openxmlformats-officedocument.presentationml.presentation'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- ---- Bảng ---------------------------------------------------------------------------------------
create table if not exists public.consultation_attachments (
  id           uuid primary key,
  owner_id     uuid not null default auth.uid() references public.users (id) on delete cascade,
  storage_path text not null unique,
  file_name    text not null,
  mime_type    text not null,
  size_bytes   bigint not null,
  payment_id   uuid references public.payments (id),
  message_id   uuid references public.chat_messages (id) on delete cascade,
  created_at   timestamptz not null default now(),
  constraint consultation_attachments_one_target check (payment_id is null or message_id is null),
  constraint consultation_attachments_path check (storage_path = owner_id::text || '/' || id::text || '/' || file_name),
  constraint consultation_attachments_name check (char_length(file_name) between 1 and 200 and file_name !~ '[/\\]'),
  constraint consultation_attachments_size check (size_bytes between 1 and 52428800)
);
create index if not exists consultation_attachments_payment on public.consultation_attachments (payment_id) where payment_id is not null;
create index if not exists consultation_attachments_message on public.consultation_attachments (message_id) where message_id is not null;
create index if not exists consultation_attachments_owner on public.consultation_attachments (owner_id, created_at);

alter table public.consultation_attachments enable row level security;
revoke all on public.consultation_attachments from public, anon, authenticated;
grant select on public.consultation_attachments to authenticated;
grant insert (id, storage_path, file_name, mime_type, size_bytes) on public.consultation_attachments to authenticated;

-- Người khác đọc tệp qua consultation_note_attachments / message_dto, không qua bảng.
drop policy if exists "consultation attachments read own" on public.consultation_attachments;
create policy "consultation attachments read own" on public.consultation_attachments
  for select to authenticated using (owner_id = (select auth.uid()));

-- Chỉ ghi được dòng cho một tệp đã tải lên đúng thư mục của mình.
drop policy if exists "consultation attachments insert own" on public.consultation_attachments;
create policy "consultation attachments insert own" on public.consultation_attachments
  for insert to authenticated with check (
    owner_id = (select auth.uid()) and payment_id is null and message_id is null
    and exists (select 1 from storage.objects o
                 where o.bucket_id = 'consultation-attachments' and o.name = storage_path));

-- ---- Ai đọc được một tệp ------------------------------------------------------------------------
create or replace function private.consultation_attachment_readable(p_path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.consultation_attachments a
      left join public.payments p on p.id = a.payment_id
      left join public.consultation_sessions ps on ps.id = p.session_id
      left join public.consultation_bookings pb on pb.id = p.booking_id
      left join public.chat_messages m on m.id = a.message_id
      left join public.consultation_sessions ms on ms.id = m.session_id
     where a.storage_path = p_path
       and (a.owner_id = auth.uid()
            or auth.uid() in (ps.patient_id, ps.pharmacist_id)
            or auth.uid() in (pb.patient_id, pb.pharmacist_id)
            or auth.uid() in (ms.patient_id, ms.pharmacist_id)));
$$;
revoke all on function private.consultation_attachment_readable(text) from public, anon;
grant execute on function private.consultation_attachment_readable(text) to authenticated;

drop policy if exists "consultation attachments upload own folder" on storage.objects;
create policy "consultation attachments upload own folder" on storage.objects
  for insert to authenticated with check (
    bucket_id = 'consultation-attachments' and (storage.foldername(name))[1] = (select auth.uid())::text);

drop policy if exists "consultation attachments read participants" on storage.objects;
create policy "consultation attachments read participants" on storage.objects
  for select to authenticated using (
    bucket_id = 'consultation-attachments'
    and ((storage.foldername(name))[1] = (select auth.uid())::text
         or private.consultation_attachment_readable(name)));

-- ---- DTO ----------------------------------------------------------------------------------------
create or replace function private.consultation_attachment_dto(a public.consultation_attachments)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object('id', a.id, 'path', a.storage_path, 'name', a.file_name,
    'mimeType', a.mime_type, 'sizeBytes', a.size_bytes);
$$;
revoke all on function private.consultation_attachment_dto(public.consultation_attachments) from public, anon;
grant execute on function private.consultation_attachment_dto(public.consultation_attachments) to authenticated, service_role;

-- ---- Ghi chú: gắn và đọc ------------------------------------------------------------------------
-- App gọi ngay sau POST /api/v1/consultations/checkout, trước khi mở cổng. Gọi lại với cùng danh sách
-- là vô hại. Tối đa 5 tệp mỗi ghi chú. Tệp tải lên ở S31/S55 từ trước khi checkout, nên rời màn thanh toán
-- rồi bấm lại là một thanh toán mới với cùng tệp: tệp được chuyển từ thanh toán cũ của chính người đó khi
-- thanh toán cũ chưa thành yêu cầu/lịch hẹn (PENDING/FAILED/CANCELLED, chưa có phiên). Thanh toán cũ còn
-- PENDING mà trả muộn thì yêu cầu đó không có tệp — chấp nhận.
create or replace function public.link_consultation_note_attachments(p_payment uuid, p_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_pay public.payments%rowtype;
  v_ids uuid[] := array(select distinct x from unnest(coalesce(p_ids, '{}')) x where x is not null);
  v_ok  integer;
begin
  if v_uid is null then raise exception 'forbidden: sign in required' using errcode = '42501'; end if;
  if cardinality(v_ids) not between 1 and 5 then raise exception 'invalid: 1 to 5 attachments'; end if;
  select * into v_pay from public.payments where id = p_payment for update;
  if not found or v_pay.patient_id <> v_uid or v_pay.purpose <> 'CONSULTATION' then
    raise exception 'forbidden: not your consultation payment' using errcode = '42501';
  end if;
  if v_pay.status <> 'PENDING' or v_pay.session_id is not null or v_pay.booking_id is not null then
    raise exception 'conflict: payment is no longer pending';
  end if;
  select count(*) into v_ok from public.consultation_attachments a
   where a.id = any(v_ids) and a.owner_id = v_uid and a.message_id is null
     and (a.payment_id is null or a.payment_id = p_payment
          or exists (select 1 from public.payments op
                      where op.id = a.payment_id and op.patient_id = v_uid
                        and op.session_id is null and op.booking_id is null
                        and op.status in ('PENDING', 'FAILED', 'CANCELLED')));
  if v_ok <> cardinality(v_ids) then raise exception 'invalid: unknown or already used attachment'; end if;
  if (select count(*) from public.consultation_attachments
       where payment_id = p_payment and not (id = any(v_ids))) + cardinality(v_ids) > 5 then
    raise exception 'invalid: 1 to 5 attachments';
  end if;
  update public.consultation_attachments set payment_id = p_payment where id = any(v_ids);
  return cardinality(v_ids);
end;
$$;
revoke all on function public.link_consultation_note_attachments(uuid, uuid[]) from public, anon;
grant execute on function public.link_consultation_note_attachments(uuid, uuid[]) to authenticated;

-- Tệp của ghi chú một phiên (yêu cầu tức thì, hoặc phiên mở từ lịch hẹn) hoặc một lịch hẹn.
-- Chỉ bệnh nhân hoặc dược sĩ của phiên/lịch đó; người khác nhận mảng rỗng.
create or replace function public.consultation_note_attachments(p_session uuid default null, p_booking uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_pay uuid;
begin
  if p_booking is not null then
    select p.id into v_pay from public.consultation_bookings b
      join public.payments p on p.booking_id = b.id
     where b.id = p_booking and v_uid in (b.patient_id, b.pharmacist_id);
  elsif p_session is not null then
    select coalesce(
             (select p.id from public.payments p where p.session_id = s.id and p.purpose = 'CONSULTATION'),
             (select p.id from public.consultation_bookings b join public.payments p on p.booking_id = b.id
               where b.session_id = s.id))
      into v_pay
      from public.consultation_sessions s
     where s.id = p_session and v_uid in (s.patient_id, s.pharmacist_id);
  end if;
  if v_pay is null then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(private.consultation_attachment_dto(a) order by a.created_at, a.id)
                     from public.consultation_attachments a where a.payment_id = v_pay), '[]'::jsonb);
end;
$$;
revoke all on function public.consultation_note_attachments(uuid, uuid) from public, anon;
grant execute on function public.consultation_note_attachments(uuid, uuid) to authenticated;

-- ---- Chat: tin ATTACHMENT -----------------------------------------------------------------------
-- 065 chỉ cho tin chữ (UC-69 để sau). Tin có tệp được để trống chú thích.
alter table public.chat_messages drop constraint if exists chat_messages_text_only;
alter table public.chat_messages drop constraint if exists chat_messages_content_shape;
alter table public.chat_messages add constraint chat_messages_content_shape check (
  (message_type = 'TEXT' and char_length(content) between 1 and 4000)
  or (message_type = 'ATTACHMENT' and char_length(content) <= 4000));

create or replace function dfoi_consultation.number_message() returns trigger
language plpgsql security definer set search_path='' as $$
declare s public.consultation_sessions;
begin
  select * into s from public.consultation_sessions where id=new.session_id for update;
  if not found or new.sender_id not in(s.patient_id,s.pharmacist_id) or s.status<>'ACTIVE'
    or new.message_type is null or new.message_type not in('TEXT','ATTACHMENT') or new.content is null
    or (new.message_type='TEXT' and new.content !~ '[^[:space:]]') or char_length(new.content)>4000 then
    raise exception 'invalid chat insertion' using errcode='23514';
  end if;
  insert into dfoi_consultation.message_counters(session_id,last_sequence) values(s.id,1)
    on conflict(session_id) do update set last_sequence=dfoi_consultation.message_counters.last_sequence+1
    returning last_sequence into new.message_sequence;
  new.created_at:=clock_timestamp();
  return new;
end $$;

create or replace function dfoi_consultation.message_dto(m public.chat_messages) returns jsonb
language sql stable set search_path='' as $$
  select jsonb_build_object('id',m.id,'sessionId',m.session_id,'senderId',m.sender_id,
    'messageType',m.message_type,'content',m.content,'sequence',m.message_sequence::text,'createdAt',m.created_at,
    'attachments',coalesce((select jsonb_agg(private.consultation_attachment_dto(a) order by a.created_at,a.id)
      from public.consultation_attachments a where a.message_id=m.id),'[]'::jsonb));
$$;

-- Như 066, thêm `attachmentIds` cho send_message. Gửi lại đúng id phải cùng nội dung và cùng bộ tệp.
create or replace function dfoi_consultation.chat_api(p_operation text,p_actor uuid,p_arguments jsonb)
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
  v_files uuid[]; v_type text; v_count integer; v_preview text;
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
    if jsonb_typeof(coalesce(p_arguments->'attachmentIds','[]'::jsonb))<>'array' then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid attachments');
    end if;
    begin
      v_files:=array(select distinct x::uuid from jsonb_array_elements_text(coalesce(p_arguments->'attachmentIds','[]'::jsonb)) x);
    exception when invalid_text_representation then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid attachments');
    end;
    v_type:=case when cardinality(v_files)>0 then 'ATTACHMENT' else 'TEXT' end;
    if v_message is null or v_content is null or char_length(v_content)>4000 or cardinality(v_files)>5
      or (v_type='TEXT' and v_content !~ '[^[:space:]]') then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid message content');
    end if;
    -- Cross-session same UUID is serialized independently of its session lock.
    -- Returning only a generic conflict never reveals another message/session/content.
    perform pg_advisory_xact_lock(hashtextextended(v_message::text,239));
    select * into m from public.chat_messages where id=v_message;
    if found then
      if m.session_id<>s.id or m.sender_id<>p_actor or m.content is distinct from v_content or m.message_type<>v_type
        or array(select a.id from public.consultation_attachments a where a.message_id=m.id order by a.id)
           is distinct from array(select x from unnest(v_files) x order by x) then
        return jsonb_build_object('code',4014,'httpStatus',409,'message','message UUID conflict');
      end if;
      v_duplicate:=true; -- Exact retry after completion reports the saved message, never inserts/reactivates.
    else
      if s.status<>'ACTIVE' then
        return jsonb_build_object('code',4013,'httpStatus',409,'message','session is not ACTIVE');
      end if;
      if v_type='ATTACHMENT' then
        select count(*) into v_count from public.consultation_attachments
         where id=any(v_files) and owner_id=p_actor and payment_id is null and message_id is null;
        if v_count<>cardinality(v_files) then
          return jsonb_build_object('code',4015,'httpStatus',400,'message','unknown or already used attachment');
        end if;
      end if;
      insert into public.chat_messages(id,session_id,sender_id,message_type,content)
        values(v_message,s.id,p_actor,v_type,v_content) returning * into m;
      update public.consultation_attachments set message_id=m.id where id=any(v_files);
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
      v_preview:=btrim(regexp_replace(m.content,'[[:space:]]+',' ','g'));
      if v_preview='' then
        v_preview:='📎 '||(select count(*) from public.consultation_attachments where message_id=m.id)||' tệp đính kèm';
      end if;
      v_data:=jsonb_build_object('leaseId',e.lease_id,'token',v_token,
        'senderName',left(coalesce((select nullif(full_name,'') from public.users where id=p_actor),'DrFamilyOi'),100),
        'preview',left(v_preview,120),'sequence',m.message_sequence::text,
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

notify pgrst, 'reload schema';
commit;

-- ---- Kiểm tra -----------------------------------------------------------------------------------
-- 1) Bucket riêng tư, 50 MB:
--    select id, public, file_size_limit from storage.buckets where id = 'consultation-attachments';
-- 2) Bảng có 2 policy, storage có 2 policy của bucket:
--    select policyname, cmd from pg_policies where tablename = 'consultation_attachments';
--    select policyname, cmd from pg_policies where schemaname = 'storage' and policyname like 'consultation attachments%';
-- 3) Ràng buộc mới thay cho chat_messages_text_only (ra 1 dòng, không còn text_only):
--    select conname from pg_constraint where conrelid = 'public.chat_messages'::regclass and conname like 'chat_messages_%';
-- 4) message_dto trả `attachments` (ra true khi đã có tin):
--    select dfoi_consultation.message_dto(m) ? 'attachments' from public.chat_messages m limit 1;
