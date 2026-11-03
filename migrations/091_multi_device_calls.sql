-- 091 · Cuộc gọi đổ chuông trên mọi máy đang đăng nhập; máy nghe trước thắng (DFOI-362). Chạy SAU 072 + 074.
--
-- Trước đây mỗi tài khoản có đúng một địa chỉ push (users.fcm_token): đăng nhập máy thứ hai là máy
-- đầu thôi nhận cuộc gọi, đăng xuất máy nào cũng xoá địa chỉ của máy kia.
--
--   user_devices         — một dòng mỗi (tài khoản, máy). device_id là id ngẫu nhiên app tự sinh lúc cài.
--                          RLS bật, 0 policy CỐ Ý: client chỉ đi qua register_push_device /
--                          unregister_push_device. users.fcm_token giữ nguyên cho mọi push khác.
--   call_start           — thêm callee_id + callee_tokens: mọi máy đã đăng ký của người được gọi (chỉ-data,
--                          app tự reo và tự kiểm người đang đăng nhập). callee_token cũ giữ cho app cũ.
--   call_join(p_device)  — người được gọi nghe máy: chiếm call_records.callee_device dưới khoá hàng. Máy
--                          khác của cùng người đó vào sau → 'conflict: answered on another device'.
--                          Lần chiếm đầu trả answered_tokens để BE push CALL_ANSWERED (máy khác thôi đổ chuông).
--   call_end(p_device)   — máy thua (đã có máy khác nghe) gác/từ chối/đóng màn: không làm gì. Không ai nghe
--                          thì từ chối ở bất kỳ máy nào vẫn kết thúc cuộc gọi như trước.
--   end_tokens           — call_end / call_event trả mọi máy của cả hai bên khi chiếm được quyền báo (074),
--                          để màn đổ chuông trên mọi máy đều đóng. other_token giữ cho BE cũ.
--
-- App cũ không gửi device: coi như device ''. Hai máy cùng app cũ vẫn như trước 091.
-- Thời lượng / tiền (061, 072): không đổi — chỉ máy thắng có token ZegoCloud.
--
-- Chạy lại được. CHẠY TRƯỚC khi deploy BE có DFOI-362: BE đó gửi p_device khi app mới gửi deviceId, thiếu
-- 091 thì join/end của app mới lỗi. BE cũ chạy bình thường trên 091 (tham số mới có default, khoá cũ vẫn trả).
-- Kiểm offline: cd scripts/consultations && npm install --no-save @electric-sql/pglite@0.5.8 && node test091.mjs
begin;

do $$
begin
  if to_regprocedure('private.call_claim_end_notice(uuid, uuid)') is null then
    raise exception '091: run 074 first';
  end if;
end $$;

create table if not exists public.user_devices (
  user_id uuid not null references public.users (id) on delete cascade,
  device_id text not null check (length(device_id) between 8 and 64),
  fcm_token text not null unique,
  updated_at timestamptz not null default now(),
  primary key (user_id, device_id)
);
alter table public.user_devices enable row level security;
revoke all on public.user_devices from public, anon, authenticated;

alter table public.call_records add column if not exists callee_device text;

-- ---- Địa chỉ push theo máy -----------------------------------------------------------------------
-- Token / máy này đang gắn với tài khoản khác (đăng xuất lúc mất mạng, máy dùng chung): gỡ, như 046.
create or replace function public.register_push_device(p_device text, p_token text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'forbidden: not signed in';
  end if;
  if p_device is null or length(p_device) not between 8 and 64 or coalesce(p_token, '') = '' then
    raise exception 'invalid: device and token required';
  end if;
  -- Chỉ theo token (bí mật của máy, 051 giấu khỏi người khác), KHÔNG theo device_id: bên kia của cuộc gọi
  -- đọc được call_records.callee_device (061), khớp theo id thì họ gỡ được máy của người khác.
  delete from public.user_devices
   where fcm_token = p_token
     and not (user_id = v_uid and device_id = p_device);
  insert into public.user_devices (user_id, device_id, fcm_token) values (v_uid, p_device, p_token)
  on conflict (user_id, device_id) do update set fcm_token = excluded.fcm_token, updated_at = now();
end $$;

-- Đăng xuất: gỡ máy này, và users.fcm_token chỉ khi nó đang là token của máy này (không gỡ máy khác).
-- Ở đây chứ không ở client vì 051 giấu cột fcm_token khỏi SELECT, client không lọc theo nó được.
create or replace function public.unregister_push_device(p_device text)
returns void language sql security definer set search_path = '' as $$
  update public.users u set fcm_token = null
   where u.id = auth.uid()
     and u.fcm_token = (select d.fcm_token from public.user_devices d
                         where d.user_id = auth.uid() and d.device_id = p_device);
  delete from public.user_devices where user_id = auth.uid() and device_id = p_device;
$$;

-- Mọi máy của một người, kèm users.fcm_token (app chưa cập nhật chưa có dòng user_devices).
create or replace function private.user_push_tokens(p_user uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(distinct t.tok), '[]'::jsonb) from (
    select d.fcm_token tok from public.user_devices d where d.user_id = p_user
    union
    select u.fcm_token from public.users u where u.id = p_user and u.fcm_token is not null
  ) t
  where exists (select 1 from public.users u where u.id = p_user and u.deleted_at is null);
$$;

-- ---- Báo kết thúc: 074 + mọi máy của hai bên ------------------------------------------------------
-- Đổi kiểu trả về (text → jsonb) nên phải drop; call_end và call_event bên dưới dùng bản mới.
drop function if exists private.call_claim_end_notice(uuid, uuid);
create function private.call_claim_end_notice(p_call uuid, p_actor uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c public.call_records;
  v_other uuid;
begin
  update public.call_records set end_notified_at = now()
   where id = p_call and ended_at is not null and end_notified_at is null
   returning * into c;
  if not found then
    return '{}'::jsonb;
  end if;
  v_other := case when p_actor = c.patient_id then c.pharmacist_id else c.patient_id end;
  return jsonb_build_object(
    'other_token', (select u.fcm_token from public.users u where u.id = v_other and u.deleted_at is null),
    'end_tokens', private.user_push_tokens(c.patient_id) || private.user_push_tokens(c.pharmacist_id));
end $$;

-- ---- Bắt đầu gọi (072 + callee_tokens) -----------------------------------------------------------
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
    'callee_id', v_callee,
    'callee_token', (select u.fcm_token from public.users u where u.id = v_callee and u.deleted_at is null),
    -- Chỉ máy đã đăng ký (app có 091): BE gửi chỉ-data, app tự dựng thông báo reo. callee_token (app cũ,
    -- không có trong danh sách này) vẫn nhận thông báo do Android hiện như trước.
    'callee_tokens', (select coalesce(jsonb_agg(d.fcm_token), '[]'::jsonb) from public.user_devices d
                       join public.users u on u.id = d.user_id
                      where d.user_id = v_callee and u.deleted_at is null));
end $$;

-- ---- Vào phòng: người được gọi chiếm cuộc gọi cho máy của mình -----------------------------------
drop function if exists public.call_join(uuid, uuid);
create or replace function public.call_join(p_actor uuid, p_call uuid, p_device text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c public.call_records;
  v_device text := coalesce(p_device, '');
  v_first boolean := false;
begin
  -- FOR UPDATE: hai máy bấm nghe cùng lúc thì lần lượt, máy sau thấy callee_device của máy trước.
  select * into c from public.call_records where id = p_call for update;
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
  if c.connected_at is null and c.started_at < now() - interval '90 seconds' then
    raise exception 'conflict: call has ended';
  end if;
  -- Người gọi xin lại token: không chiếm gì. Dòng trước 072 (caller_id null): như cũ.
  if c.caller_id is not null and p_actor <> c.caller_id then
    if c.callee_device is null then
      update public.call_records set callee_device = v_device where id = p_call;
      v_first := true;
    elsif c.callee_device <> v_device then
      raise exception 'conflict: answered on another device';
    end if;
  end if;
  return jsonb_build_object('call_id', c.id, 'session_id', c.session_id, 'type', c.type,
    'device', v_device,
    'answered_tokens', case when v_first then private.user_push_tokens(p_actor) else '[]'::jsonb end);
end $$;

-- ---- Gác máy / từ chối (074 + máy thua không đóng được cuộc của máy thắng) -----------------------
drop function if exists public.call_end(uuid, uuid);
create or replace function public.call_end(p_actor uuid, p_call uuid, p_device text default null)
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
  if c.caller_id is not null and p_actor <> c.caller_id
     and c.callee_device is not null and c.callee_device <> coalesce(p_device, '') then
    return jsonb_build_object('call_id', c.id, 'ended_at', c.ended_at, 'ended', false);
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
  return jsonb_build_object('call_id', c.id, 'ended_at', c.ended_at, 'ended', v_changed)
    || private.call_claim_end_notice(p_call, p_actor);
end $$;

-- ---- Sự kiện phía máy chủ ZegoCloud (074, logout trả thêm end_tokens) ----------------------------
create or replace function public.call_event(p_call uuid, p_user uuid, p_event text, p_at timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c public.call_records;
  v_at timestamptz := least(coalesce(p_at, now()), now());
begin
  select * into c from public.call_records where id = p_call;
  if not found or p_user is null or p_user not in (c.patient_id, c.pharmacist_id) then
    return '{}'::jsonb;
  end if;
  if p_event = 'login' then
    if c.caller_id is null then
      return '{}'::jsonb;
    end if;
    v_at := greatest(v_at, c.started_at);
    if p_user = c.caller_id then
      update public.call_records set caller_joined_at = v_at where id = p_call and caller_joined_at is null;
    else
      update public.call_records set callee_joined_at = v_at where id = p_call and callee_joined_at is null;
    end if;
    update public.call_records set connected_at = greatest(caller_joined_at, callee_joined_at)
     where id = p_call and connected_at is null
       and caller_joined_at is not null and callee_joined_at is not null
       and greatest(caller_joined_at, callee_joined_at) <= started_at + interval '90 seconds'
       and (ended_at is null or ended_at >= greatest(caller_joined_at, callee_joined_at));
    update public.call_records set ended_at = started_at + interval '90 seconds'
     where id = p_call and connected_at is null and ended_at is null
       and coalesce(case when p_user = caller_id then caller_joined_at else callee_joined_at end, v_at)
           > started_at + interval '90 seconds';
  elsif p_event = 'logout' then
    update public.call_records set ended_at = greatest(v_at, coalesce(connected_at, started_at))
     where id = p_call
       and (ended_at is null or ended_at > greatest(v_at, coalesce(connected_at, started_at)));
    return private.call_claim_end_notice(p_call, p_user);
  end if;
  return '{}'::jsonb;
end $$;

-- ---- Quyền ---------------------------------------------------------------------------------------
revoke all on function public.register_push_device(text, text) from public, anon;
revoke all on function public.unregister_push_device(text) from public, anon;
grant execute on function public.register_push_device(text, text) to authenticated;
grant execute on function public.unregister_push_device(text) to authenticated;
revoke all on function private.user_push_tokens(uuid) from public, anon, authenticated;
revoke all on function private.call_claim_end_notice(uuid, uuid) from public, anon, authenticated;
revoke all on function public.call_start(uuid, uuid, text) from public, anon, authenticated;
revoke all on function public.call_join(uuid, uuid, text) from public, anon, authenticated;
revoke all on function public.call_end(uuid, uuid, text) from public, anon, authenticated;
revoke all on function public.call_event(uuid, uuid, text, timestamptz) from public, anon, authenticated;
grant execute on function public.call_start(uuid, uuid, text) to service_role;
grant execute on function public.call_join(uuid, uuid, text) to service_role;
grant execute on function public.call_end(uuid, uuid, text) to service_role;
grant execute on function public.call_event(uuid, uuid, text, timestamptz) to service_role;

notify pgrst, 'reload schema';
commit;

-- Kiểm sau khi chạy:
select count(*) from pg_policies where tablename = 'user_devices';                                  -- 0 (cố ý)
select column_name from information_schema.columns
 where table_schema = 'public' and table_name = 'call_records' and column_name = 'callee_device';   -- 1 dòng
select p.proname, pg_get_function_identity_arguments(p.oid) from pg_proc p
 where p.proname in ('call_join', 'call_end', 'register_push_device', 'unregister_push_device');     -- 4 dòng, call_join/call_end có p_device
