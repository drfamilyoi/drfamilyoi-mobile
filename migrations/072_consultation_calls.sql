-- 072 · Cuộc gọi thoại/video trong phiên tư vấn qua ZegoCloud (DFOI-56 / DFOI-255). Chạy SAU 061 + 065.
--
-- 061 đã có bảng call_records và view payable_calls (30.000₫ cho phiên có cuộc kết nối ≥ 60 giây).
-- File này thêm đường ghi duy nhất vào bảng đó, chỉ service_role:
--
--   call_start  — một bên của phiên ACTIVE bấm gọi: tạo dòng, BE cấp token ZegoCloud + push cho bên kia.
--   call_join   — bên kia bấm nghe (hoặc bên gọi xin lại token): kiểm quyền, BE cấp token.
--   call_end    — app gác máy / từ chối. Chỉ RÚT NGẮN được cuộc gọi, không bao giờ kéo dài.
--   call_event  — callback phía máy chủ của ZegoCloud (room_login / room_logout). connected_at CHỈ
--                 đến từ đây. App không bao giờ báo thời lượng.
--   connected_at = lúc CẢ HAI đã vào phòng (061), trong 90 giây đầu; hết 90 giây chưa kết nối là cuộc
--   đã đóng ở started_at + 90 s. Hẹn giờ đổ chuông 45 s của app không còn là chốt chặn tiền dược sĩ.
--   Trigger trên consultation_sessions: phiên rời ACTIVE (kết thúc, huỷ…) thì đóng cuộc đang mở.
--
-- Phòng ZegoCloud = id của cuộc gọi (token chỉ vào được đúng phòng đó), user ZegoCloud = id người dùng.
--
-- Lỗi: tiền tố 'invalid:' (400), 'forbidden:' (403), 'not found:' (404), 'conflict:' (409) như 065
-- (ConsultationRpc.java). call_event không bao giờ raise: ZegoCloud gửi lại khi lỗi.
--
-- Chạy lại được. TRƯỚC khi chạy (index một-cuộc-mở-mỗi-phiên), câu này phải ra 0 dòng:
--   select session_id from public.call_records where ended_at is null group by 1 having count(*) > 1;
begin;

do $$
begin
  if to_regclass('public.call_records') is null then
    raise exception '072: run 061 (call_records) first';
  end if;
end $$;

alter table public.call_records add column if not exists caller_id uuid references public.users (id);
-- Mốc vào phòng của từng bên, chỉ từ callback đã ký. connected_at = mốc muộn hơn của hai cột này.
alter table public.call_records add column if not exists caller_joined_at timestamptz;
alter table public.call_records add column if not exists callee_joined_at timestamptz;

-- Mỗi phiên tối đa một cuộc đang mở. call_start khoá phiên trước khi kiểm, index này là lưới cuối.
create unique index if not exists call_records_one_open_per_session
  on public.call_records (session_id) where ended_at is null;

-- ---- Bắt đầu gọi -------------------------------------------------------------------------------
create or replace function public.call_start(p_actor uuid, p_session uuid, p_type text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.consultation_sessions;
  c public.call_records;
  v_callee uuid;
begin
  if p_type is null or p_type not in ('VOICE', 'VIDEO') then
    raise exception 'invalid: type must be VOICE or VIDEO';
  end if;
  -- FOR UPDATE: hai bên bấm gọi cùng lúc thì lần lượt; consult_end cũng khoá hàng này.
  select * into s from public.consultation_sessions where id = p_session for update;
  if not found then
    raise exception 'not found: consultation';
  end if;
  if p_actor is null or p_actor not in (s.patient_id, s.pharmacist_id) then
    raise exception 'forbidden: not a participant';
  end if;
  if s.status <> 'ACTIVE' then
    raise exception 'forbidden: session is not active';
  end if;
  -- Cuộc đổ chuông bị bỏ quên (app chết trước khi gác máy, chưa kết nối): sau 90 giây không còn
  -- chặn cuộc mới, đóng ở đúng mốc hết hạn. Chưa kết nối nên không có thời lượng nào bị mất hay bị cộng.
  update public.call_records set ended_at = least(now(), started_at + interval '90 seconds')
   where session_id = p_session and ended_at is null and connected_at is null
     and started_at < now() - interval '90 seconds';
  if exists (select 1 from public.call_records where session_id = p_session and ended_at is null) then
    raise exception 'conflict: a call is already in progress';
  end if;
  insert into public.call_records (session_id, pharmacist_id, patient_id, type, caller_id)
    values (p_session, s.pharmacist_id, s.patient_id, p_type, p_actor)
    returning * into c;
  v_callee := case when p_actor = s.patient_id then s.pharmacist_id else s.patient_id end;
  return jsonb_build_object('call_id', c.id, 'session_id', c.session_id, 'type', c.type,
    'caller_name', (select u.full_name from public.users u where u.id = p_actor),
    'callee_token', (select u.fcm_token from public.users u where u.id = v_callee and u.deleted_at is null));
end $$;

-- ---- Vào phòng (nhận cuộc gọi, hoặc người gọi xin lại token) -----------------------------------
create or replace function public.call_join(p_actor uuid, p_call uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  c public.call_records;
begin
  select * into c from public.call_records where id = p_call;
  if not found then
    raise exception 'not found: call';
  end if;
  if p_actor is null or p_actor not in (c.patient_id, c.pharmacist_id) then
    raise exception 'forbidden: not a participant';
  end if;
  if not exists (select 1 from public.consultation_sessions s where s.id = c.session_id and s.status = 'ACTIVE') then
    raise exception 'forbidden: session is not active';
  end if;
  if c.ended_at is not null then
    raise exception 'conflict: call has ended';
  end if;
  -- Quá 90 giây mà chưa kết nối: cuộc đã đóng ở started_at + 90 s, không cấp token nữa. RAISE huỷ mọi
  -- thứ hàm này ghi, nên mốc đóng do người ghi kế tiếp đặt (call_event, call_end, call_start, trigger
  -- đều dùng least(now(), started_at + 90 s)); call_event không bao giờ kết nối cuộc quá hạn đó.
  if c.connected_at is null and c.started_at < now() - interval '90 seconds' then
    raise exception 'conflict: call has ended';
  end if;
  return jsonb_build_object('call_id', c.id, 'session_id', c.session_id, 'type', c.type);
end $$;

-- ---- Gác máy / từ chối (app) -------------------------------------------------------------------
-- Bấm lại khi đã kết thúc trả về mốc cũ, ended=false (BE không push lần nữa).
create or replace function public.call_end(p_actor uuid, p_call uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c public.call_records;
  v_changed boolean := false;
  v_other uuid;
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
  v_other := case when p_actor = c.patient_id then c.pharmacist_id else c.patient_id end;
  return jsonb_build_object('call_id', c.id, 'ended_at', c.ended_at, 'ended', v_changed,
    'other_token', case when v_changed then
      (select u.fcm_token from public.users u where u.id = v_other and u.deleted_at is null) end);
end $$;

-- ---- Sự kiện phía máy chủ ZegoCloud ------------------------------------------------------------
-- 'login' ghi mốc vào phòng của bên đó (caller_joined_at / callee_joined_at, lần đầu). Cuộc gọi kết nối
-- khi CẢ HAI đã vào: connected_at = mốc muộn hơn, nếu không quá started_at + 90 s. Một bên ngồi một mình
-- trong phòng không bao giờ ra tiền. 'logout' của bất kỳ bên nào = cuộc gọi kết thúc. Cuộc/người lạ thì
-- bỏ qua im lặng: ZegoCloud gửi lại khi nhận lỗi, và một phòng không phải cuộc gọi của ta thì gửi lại cũng
-- vô ích.
--
-- Callback tới muộn (ZegoCloud gửi lại tới ~1 phút) vẫn được tính theo GIỜ CỦA SỰ KIỆN, không theo thứ tự tới:
--   * logout có mốc sớm hơn ended_at hiện có (app /end, trigger, đóng cuộc bỏ quên) thì kéo ended_at về sớm
--     hơn — chỉ rút ngắn, không bao giờ kéo dài;
--   * login tới sau khi cuộc đã đóng vẫn được ghi, và vẫn kết nối nếu mốc cả-hai-đã-vào trước lúc đóng.
create or replace function public.call_event(p_call uuid, p_user uuid, p_event text, p_at timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare
  c public.call_records;
  -- Không bao giờ ở tương lai: một callback đã ký bị phát lại không đặt được mốc giờ sau này.
  v_at timestamptz := least(coalesce(p_at, now()), now());
begin
  select * into c from public.call_records where id = p_call;
  if not found or p_user is null or p_user not in (c.patient_id, c.pharmacist_id) then
    return;
  end if;
  if p_event = 'login' then
    if c.caller_id is null then
      return; -- dòng trước 072: không biết ai gọi, không bao giờ kết nối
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
  end if;
end $$;

-- ---- Phiên rời ACTIVE thì đóng cuộc đang mở (AC6) ----------------------------------------------
create or replace function public.call_records_close_on_session_end()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  update public.call_records set ended_at = case when connected_at is null
    then least(now(), started_at + interval '90 seconds') else greatest(now(), connected_at) end
   where session_id = new.id and ended_at is null;
  return null;
end $$;

drop trigger if exists call_records_close_on_session_end on public.consultation_sessions;
create trigger call_records_close_on_session_end
  after update of status on public.consultation_sessions
  for each row when (old.status = 'ACTIVE' and new.status <> 'ACTIVE')
  execute function public.call_records_close_on_session_end();

-- ---- Quyền: chỉ service_role -------------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array[
    'call_start(uuid, uuid, text)', 'call_join(uuid, uuid)', 'call_end(uuid, uuid)',
    'call_event(uuid, uuid, text, timestamptz)', 'call_records_close_on_session_end()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array[
    'call_start(uuid, uuid, text)', 'call_join(uuid, uuid)', 'call_end(uuid, uuid)',
    'call_event(uuid, uuid, text, timestamptz)'] loop
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
commit;

-- Kiểm sau khi chạy: 4 hàm, chỉ service_role gọi được; có 3 cột caller_id / caller_joined_at /
-- callee_joined_at và trigger đóng cuộc gọi.
select p.proname,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') as authenticated_can, -- false
       has_function_privilege('service_role', p.oid, 'EXECUTE') as service_role_can     -- true
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname in ('call_start', 'call_join', 'call_end', 'call_event')
 order by 1;
select column_name from information_schema.columns
 where table_schema = 'public' and table_name = 'call_records'
   and column_name in ('caller_id', 'caller_joined_at', 'callee_joined_at'); -- 3 dòng
select tgname from pg_trigger
 where tgrelid = 'public.consultation_sessions'::regclass and tgname = 'call_records_close_on_session_end'; -- 1 dòng
