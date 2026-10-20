-- 074 · Bên kia luôn được báo khi cuộc gọi kết thúc (DFOI-306). Chạy SAU 072.
--
-- 072 chỉ trả other_token (để BE push CALL_ENDED) khi chính lần call_end đó đặt ended_at. Gác máy thì app
-- gọi /end và rời phòng ZegoCloud cùng lúc; nếu callback room_logout tới Supabase trước, call_event đóng
-- cuộc mà không báo ai, call_end thấy đã đóng nên cũng không → máy bên kia đổ chuông tới hẹn giờ 50 s.
-- App bị tắt lúc đang đổ chuông thì không có /end, chỉ có logout → bên kia luôn đổ chuông hết 50 s.
--
-- "Bên kia đã được báo" thành một sự kiện riêng: end_notified_at, chiếm đúng một lần bằng
--   update … set end_notified_at = now() where … and end_notified_at is null returning …
-- Ai đóng cuộc trước cũng vậy, người chiếm được trả token của người còn lại:
--   call_end            → token của người KHÔNG gọi /end;
--   call_event 'logout' → token của người KHÔNG rời phòng (hàm giờ trả jsonb thay cho void).
-- BE push khi có token. Push trùng vô hại ở app (CallRegistry.close trên cuộc đã đóng không làm gì).
--
-- Không báo: phiên kết thúc (trigger 072, đã có push CONSULT_ENDED), cuộc bỏ quên quá 90 s (call_start),
-- login quá hạn (call_event) — hẹn giờ 50 s của app đã đóng màn trước đó.
--
-- Chạy lại được. Thứ tự deploy tuỳ ý: BE cũ bỏ qua kết quả call_event và chỉ push khi ended=true (token
-- rỗng thì không gửi); BE mới với DB chưa có 074 không thấy token từ call_event nên không push thêm.
begin;

do $$
begin
  if to_regprocedure('public.call_event(uuid, uuid, text, timestamptz)') is null then
    raise exception '074: run 072 first';
  end if;
end $$;

alter table public.call_records add column if not exists end_notified_at timestamptz;
-- Cuộc đã đóng trước 074: coi như đã báo, callback gửi lại muộn không push cho cuộc cũ.
update public.call_records set end_notified_at = ended_at where ended_at is not null and end_notified_at is null;

-- Chiếm quyền báo cho cuộc đã đóng; trả token của người không phải p_actor, hoặc null nếu đã có người báo.
create or replace function private.call_claim_end_notice(p_call uuid, p_actor uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare
  c public.call_records;
begin
  update public.call_records set end_notified_at = now()
   where id = p_call and ended_at is not null and end_notified_at is null
   returning * into c;
  if not found then
    return null;
  end if;
  return (select u.fcm_token from public.users u
           where u.id = case when p_actor = c.patient_id then c.pharmacist_id else c.patient_id end
             and u.deleted_at is null);
end $$;

-- ---- Gác máy / từ chối (app) -------------------------------------------------------------------
-- ended = lần này đặt ended_at (giữ nghĩa của 072). other_token = lần này chiếm được quyền báo.
create or replace function public.call_end(p_actor uuid, p_call uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c public.call_records;
  v_changed boolean := false;
begin
  select * into c from public.call_records where id = p_call;
  if not found then
    raise exception 'not found: call';
  end if;
  if p_actor is null or p_actor not in (c.patient_id, c.pharmacist_id) then
    raise exception 'forbidden: not a participant';
  end if;
  update public.call_records set ended_at = case when connected_at is null
    then least(now(), started_at + interval '90 seconds') else greatest(now(), connected_at) end
   where id = p_call and ended_at is null
   returning * into c;
  if found then
    v_changed := true;
  else
    select * into c from public.call_records where id = p_call;
  end if;
  return jsonb_build_object('call_id', c.id, 'ended_at', c.ended_at, 'ended', v_changed,
    'other_token', private.call_claim_end_notice(p_call, p_actor));
end $$;

-- ---- Sự kiện phía máy chủ ZegoCloud ------------------------------------------------------------
-- Như 072, thêm: 'logout' chiếm quyền báo và trả {other_token} của người còn lại; mọi trường hợp khác
-- trả {} (vẫn không bao giờ raise). Đổi kiểu trả về nên phải drop trước.
drop function if exists public.call_event(uuid, uuid, text, timestamptz);
create function public.call_event(p_call uuid, p_user uuid, p_event text, p_at timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c public.call_records;
  -- Không bao giờ ở tương lai: một callback đã ký bị phát lại không đặt được mốc giờ sau này.
  v_at timestamptz := least(coalesce(p_at, now()), now());
begin
  select * into c from public.call_records where id = p_call;
  if not found or p_user is null or p_user not in (c.patient_id, c.pharmacist_id) then
    return '{}'::jsonb;
  end if;
  if p_event = 'login' then
    if c.caller_id is null then
      return '{}'::jsonb; -- dòng trước 072: không biết ai gọi, không bao giờ kết nối
    end if;
    v_at := greatest(v_at, c.started_at);
    if p_user = c.caller_id then
      update public.call_records set caller_joined_at = v_at where id = p_call and caller_joined_at is null;
    else
      update public.call_records set callee_joined_at = v_at where id = p_call and callee_joined_at is null;
    end if;
    update public.call_records set connected_at = greatest(caller_joined_at, callee_joined_at)
     -- greatest() bỏ qua NULL: phải đòi cả hai mốc, nếu không một bên vào là kết nối.
     where id = p_call and connected_at is null
       and caller_joined_at is not null and callee_joined_at is not null
       and greatest(caller_joined_at, callee_joined_at) <= started_at + interval '90 seconds'
       and (ended_at is null or ended_at >= greatest(caller_joined_at, callee_joined_at));
    -- Vào phòng khi đã quá hạn kết nối: cuộc đóng ở started_at + 90 s (xem call_join).
    update public.call_records set ended_at = started_at + interval '90 seconds'
     where id = p_call and connected_at is null and ended_at is null
       -- Chỉ khi mốc vào đầu tiên của CHÍNH người này đã quá hạn: bên đã vào sớm mà vào lại
       -- muộn (callback của bên kia đến trễ) không được đóng cuộc.
       and coalesce(case when p_user = caller_id then caller_joined_at else callee_joined_at end, v_at)
           > started_at + interval '90 seconds';
  elsif p_event = 'logout' then
    update public.call_records set ended_at = greatest(v_at, coalesce(connected_at, started_at))
     where id = p_call
       and (ended_at is null or ended_at > greatest(v_at, coalesce(connected_at, started_at)));
    return jsonb_build_object('other_token', private.call_claim_end_notice(p_call, p_user));
  end if;
  return '{}'::jsonb;
end $$;

-- ---- Quyền: chỉ service_role -------------------------------------------------------------------
revoke all on function private.call_claim_end_notice(uuid, uuid) from public, anon, authenticated;
revoke all on function public.call_end(uuid, uuid) from public, anon, authenticated;
revoke all on function public.call_event(uuid, uuid, text, timestamptz) from public, anon, authenticated;
grant execute on function public.call_end(uuid, uuid) to service_role;
grant execute on function public.call_event(uuid, uuid, text, timestamptz) to service_role;

notify pgrst, 'reload schema';
commit;

-- Kiểm sau khi chạy: cột end_notified_at có; call_event trả jsonb; chỉ service_role gọi được.
select column_name from information_schema.columns
 where table_schema = 'public' and table_name = 'call_records' and column_name = 'end_notified_at'; -- 1 dòng
select p.proname, pg_get_function_result(p.oid) as returns,                       -- jsonb, jsonb
       has_function_privilege('authenticated', p.oid, 'EXECUTE') as authenticated_can, -- false
       has_function_privilege('service_role', p.oid, 'EXECUTE') as service_role_can     -- true
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname in ('call_end', 'call_event')
 order by 1;
select count(*) from public.call_records where ended_at is not null and end_notified_at is null; -- 0
