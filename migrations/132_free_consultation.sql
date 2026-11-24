-- 132 · Tư vấn miễn phí mới (DFOI-445). Khoa, 24/11/2026.
--
-- Ai cũng tư vấn miễn phí được, không giới hạn: nhắn tin + gọi thoại, không video, không trừ lượt, không thanh
-- toán, dược sĩ không được trả tiền. Chỉ tới dược sĩ đang trực có giá 0₫ (DFOI-443) hoặc đã bật "Nhận khách hàng
-- mới" (pharmacist_profiles.accepts_free_sessions). private.free_pharmacist_ok là chỗ DUY NHẤT quyết định ai đủ
-- điều kiện — DFOI-443/454 đổi luật giá thì sửa ở đó.
--
-- Dựng trên đường ghép nhanh (103/130): yêu cầu = plan_call_requests.free, người nhận đầu tiên đủ điều kiện có
-- phiên ACTIVE consultation_sessions.free, KHÔNG có call_source. Không call_source → claim_plan_call_timeouts
-- không đụng (không giới hạn phút, không tự kết thúc khi rảnh), settle_plan_session trả về ngay. Không thanh
-- toán → settle_consultation trả về ngay. Kết thúc phiên như phiên trả phí: một bên bấm Kết thúc.
--
-- Thay thân (lấy từ live 24/11): plan_call_accept, plan_call_pending (130), call_start (100),
-- dfoi_consultation.session_dto, consult_session_json. Hàm mới: free_consult_create.
-- Chạy sau 130. Chạy TRƯỚC khi deploy BE có `free` ở POST /plan-calls. App cũ không bị ảnh hưởng.
-- Chạy lại được. Kiểm: scripts/payments/test132.mjs
-- Gỡ: drop function public.free_consult_create(uuid, text, text, uuid[]); rồi chạy lại 130 (accept/pending)
--     và khối call_start của 100. Ba cột mới để lại (mặc định false) là vô hại.

-- ---- Cột
alter table public.pharmacist_profiles add column if not exists accepts_free_sessions boolean not null default false;
-- 018/020: cột của pharmacist_profiles cấp theo cột. Dược sĩ đọc + sửa cột của mình ở p36.
grant select (accepts_free_sessions), update (accepts_free_sessions) on public.pharmacist_profiles to authenticated;
alter table public.plan_call_requests add column if not exists free boolean not null default false;
alter table public.consultation_sessions add column if not exists free boolean not null default false;
-- Chat của đơn thuốc (133, DFOI-463) không tính là "phiên đang mở" của bệnh nhân. Cột thêm ở đây để
-- free_consult_create đã bỏ qua nó; khoá ngoại tới public.orders thêm ở 133.
alter table public.consultation_sessions add column if not exists order_id uuid;

-- ---- Ai nhận phiên miễn phí
create or replace function private.free_pharmacist_ok(p_actor uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.plan_pharmacist_ok(p_actor, true)
     and exists (select 1 from public.pharmacist_profiles p
                  where p.user_id = p_actor and (p.consultation_fee_vnd = 0 or p.accepts_free_sessions));
$$;
revoke all on function private.free_pharmacist_ok(uuid) from public, anon, authenticated;

-- ---- Bệnh nhân gửi yêu cầu miễn phí (BE: POST /api/v1/consultations/plan-calls {free: true, topic, note, attachmentIds})
-- Như plan_call_create (112), trừ: không chọn dược sĩ, không kiểm lượt, không ai đủ điều kiện thì từ chối ngay.
create or replace function public.free_consult_create(p_actor uuid, p_topic text default null, p_note text default null,
                                                      p_attachments uuid[] default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_now   timestamptz := now();
  r       public.plan_call_requests%rowtype;
  v_topic text := nullif(btrim(coalesce(p_topic, '')), '');
  v_note  text := nullif(btrim(coalesce(p_note, '')), '');
  v_ids   uuid[] := array(select distinct x from unnest(coalesce(p_attachments, '{}')) x where x is not null);
  v_ok    integer;
begin
  if p_actor is null then
    raise exception 'forbidden: not signed in';
  end if;
  perform 1 from public.users where id = p_actor and deleted_at is null for update;
  if not found then
    raise exception 'forbidden: not signed in';
  end if;
  if char_length(v_topic) > 200 then raise exception 'invalid: topic must be 1 to 200 characters'; end if;
  if char_length(v_note) > 2000 then raise exception 'invalid: note must be at most 2000 characters'; end if;
  if cardinality(v_ids) > 5 then raise exception 'invalid: at most 5 attachments'; end if;
  update public.plan_call_requests set status = 'EXPIRED', closed_at = expires_at, close_reason = 'TIMEOUT'
   where patient_id = p_actor and status = 'OPEN' and expires_at <= v_now;
  select * into r from public.plan_call_requests where patient_id = p_actor and status = 'OPEN';
  if found then
    update public.plan_call_requests set expires_at = v_now + interval '60 seconds' where id = r.id returning * into r;
    return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', true, 'free', r.free,
      'pharmacistTokens', '[]'::jsonb);
  end if;
  if exists (select 1 from public.consultation_sessions
              where patient_id = p_actor and status = 'ACTIVE' and order_id is null) then -- 132: chat đơn thuốc không tính
    raise exception 'conflict: you already have an active session';
  end if;
  if not exists (select 1 from public.pharmacist_profiles p
                  where p.user_id <> p_actor and private.free_pharmacist_ok(p.user_id)) then
    raise exception 'conflict: no free pharmacist';
  end if;
  if cardinality(v_ids) > 0 then
    select count(*) into v_ok from public.consultation_attachments a
     where a.id = any(v_ids) and a.owner_id = p_actor and a.message_id is null
       and (a.payment_id is null or exists (select 1 from public.payments op
                                             where op.id = a.payment_id and op.patient_id = p_actor
                                               and op.session_id is null and op.booking_id is null
                                               and op.status in ('PENDING', 'FAILED', 'CANCELLED')))
       and (a.plan_request_id is null or exists (select 1 from public.plan_call_requests o
                                                  where o.id = a.plan_request_id and o.patient_id = p_actor
                                                    and o.session_id is null and o.status <> 'OPEN'));
    if v_ok <> cardinality(v_ids) then raise exception 'invalid: unknown or already used attachment'; end if;
  end if;
  insert into public.plan_call_requests (patient_id, created_at, expires_at, topic, request_note, free)
  values (p_actor, v_now, v_now + interval '60 seconds', v_topic, v_note, true) returning * into r;
  if cardinality(v_ids) > 0 then
    update public.consultation_attachments set plan_request_id = r.id, payment_id = null where id = any(v_ids);
  end if;
  return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', false, 'source', 'FREE', 'free', true,
    'pharmacistTokens', coalesce((select jsonb_agg(distinct t)
        from public.pharmacist_profiles p
        cross join lateral jsonb_array_elements_text(private.user_push_tokens(p.user_id)) t
       where p.user_id <> p_actor and private.free_pharmacist_ok(p.user_id)), '[]'::jsonb));
end;
$$;
revoke execute on function public.free_consult_create(uuid, text, text, uuid[]) from public, anon, authenticated;
grant  execute on function public.free_consult_create(uuid, text, text, uuid[]) to service_role;

-- ---- Nhận (thân 130 + nhánh free)
create or replace function public.plan_call_accept(p_actor uuid, p_request uuid)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare
  v_now     timestamptz := now();
  r         public.plan_call_requests%rowtype;
  v_session uuid;
  v_quota   jsonb;
  v_pay     public.payments%rowtype;
begin
  if not private.plan_pharmacist_ok(p_actor, false) then
    raise exception 'forbidden: approved non-suspended pharmacist required';
  end if;
  select * into r from public.plan_call_requests where id = p_request for update;
  if not found then
    raise exception 'not found: request';
  end if;
  if r.status = 'ACCEPTED' then
    raise exception 'conflict: already taken';
  end if;
  if private.plan_request_status(r, v_now) <> 'OPEN' then
    raise exception 'conflict: request no longer available';
  end if;
  if r.patient_id = p_actor then
    raise exception 'forbidden: cannot accept your own request';
  end if;
  if (r.pharmacist_id is not null and r.pharmacist_id <> p_actor)
     or exists (select 1 from public.plan_call_request_rejections where request_id = r.id and pharmacist_id = p_actor) then
    raise exception 'conflict: request no longer available';
  end if;
  if not private.plan_pharmacist_ok(p_actor, true) then
    raise exception 'conflict: on duty required to accept';
  end if;
  -- 132: yêu cầu miễn phí chỉ cho dược sĩ 0₫ hoặc đã bật "Nhận khách hàng mới".
  if r.free and not private.free_pharmacist_ok(p_actor) then
    raise exception 'conflict: request no longer available';
  end if;

  select * into v_pay from public.payments where plan_request_id = r.id for update;
  if found then
    if v_pay.status <> 'PAID' then
      raise exception 'conflict: request no longer available';
    end if;
    insert into public.consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at, topic, request_note)
    values (r.patient_id, p_actor, 'ACTIVE', v_now, v_now, r.topic, r.request_note) returning id into v_session;
    update public.payments set pharmacist_id = p_actor, session_id = v_session, updated_at = v_now where id = v_pay.id;
  elsif r.free then
    -- 132: phiên miễn phí — không call_source, không quota_reserve, không thanh toán.
    insert into public.consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at, topic,
                                              request_note, free)
    values (r.patient_id, p_actor, 'ACTIVE', v_now, v_now, r.topic, r.request_note, true) returning id into v_session;
  else
    begin
      insert into public.consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at, topic, request_note)
      values (r.patient_id, p_actor, 'ACTIVE', v_now, v_now, r.topic, r.request_note) returning id into v_session;
      v_quota := public.quota_reserve(r.patient_id, v_session, 1::smallint);
    exception when others then
      if sqlerrm like 'no quota left%' or sqlerrm like 'member not allowed%'
         or sqlerrm like 'conflict: no quota left%' or sqlerrm like 'forbidden: member not allowed%' then
        update public.plan_call_requests set status = 'CANCELLED', closed_at = v_now, close_reason = 'NO_QUOTA'
         where id = r.id;
        return jsonb_build_object('accepted', false, 'reason', 'NO_QUOTA', 'request', private.plan_request_dto(
          (select x from public.plan_call_requests x where x.id = r.id), v_now));
      end if;
      raise;
    end;
  end if;
  update public.plan_call_requests set status = 'ACCEPTED', accepted_by = p_actor, session_id = v_session,
         closed_at = v_now, close_reason = 'ACCEPTED'
   where id = r.id and status = 'OPEN' returning * into r;
  if not found then
    raise exception 'conflict: already taken';
  end if;
  return jsonb_build_object('accepted', true, 'sessionId', v_session, 'request', private.plan_request_dto(r, v_now),
    'source', coalesce(v_quota ->> 'source', case when r.free then 'FREE' else 'PAID' end), -- 132
    'callMinutes', v_quota -> 'callMinutes',
    'patientTokens', private.user_push_tokens(r.patient_id));
end;
$function$;

-- ---- Hộp yêu cầu p15 (thân 130 + lọc free + cờ free)
create or replace function public.plan_call_pending(p_actor uuid, p_limit integer default 50)
returns jsonb language plpgsql stable security definer set search_path = '' as $function$
declare
  v_now timestamptz := now();
  v_free boolean; -- 132
begin
  if not private.plan_pharmacist_ok(p_actor, false) then
    raise exception 'forbidden: approved non-suspended pharmacist required';
  end if;
  if not private.plan_pharmacist_ok(p_actor, true) then
    return jsonb_build_object('serverNow', v_now, 'items', '[]'::jsonb);
  end if;
  v_free := private.free_pharmacist_ok(p_actor); -- 132
  return jsonb_build_object('serverNow', v_now, 'items', coalesce((
    select jsonb_agg(private.plan_request_dto(r, v_now) || jsonb_build_object(
             'patientName', u.full_name, 'patientAvatarUrl', u.avatar_url, 'direct', r.pharmacist_id is not null,
             'free', r.free, -- 132
             'attachmentCount', (select count(*) from public.consultation_attachments a
                                  where a.plan_request_id = r.id
                                     or a.payment_id = (select p.id from public.payments p where p.plan_request_id = r.id)),
             'waitingSeconds', greatest(0, floor(extract(epoch from (v_now - r.created_at))))::integer)
           order by r.created_at, r.id)
      from (select * from public.plan_call_requests r
             where r.status = 'OPEN' and r.expires_at > v_now and r.patient_id <> p_actor
               and (r.pharmacist_id is null or r.pharmacist_id = p_actor)
               and (not r.free or v_free) -- 132
               and not exists (select 1 from public.plan_call_request_rejections j
                                where j.request_id = r.id and j.pharmacist_id = p_actor)
             order by r.created_at, r.id
             limit least(greatest(coalesce(p_limit, 50), 1), 100)) r
      join public.users u on u.id = r.patient_id), '[]'::jsonb));
end;
$function$;

-- ---- Gọi (thân 100 trên live + chặn video ở phiên miễn phí)
create or replace function public.call_start(p_actor uuid, p_session uuid, p_type text)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare
  s public.consultation_sessions;
  c public.call_records;
  v_callee uuid;
  v_role text;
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
  -- 132: phiên miễn phí (và phiên của đơn thuốc, 133) chỉ nhắn tin + gọi thoại.
  if s.free and p_type = 'VIDEO' then
    raise exception 'forbidden: video is not available in a free session';
  end if;
  update public.call_records set ended_at = least(now(), started_at + interval '90 seconds')
   where session_id = p_session and ended_at is null and connected_at is null
     and started_at < now() - interval '90 seconds';
  if exists (select 1 from public.call_records where session_id = p_session and ended_at is null) then
    raise exception 'conflict: a call is already in progress';
  end if;
  v_callee := case when p_actor = s.patient_id then s.pharmacist_id else s.patient_id end;
  v_role := case when v_callee = s.pharmacist_id then 'PHARMACIST' else 'PATIENT' end;
  -- 100: người được gọi đang có cuộc khác (đang nói, hoặc đổ chuông chưa quá 90 s).
  if exists (select 1 from public.call_records r
              where r.session_id <> p_session and r.ended_at is null
                and v_callee in (r.patient_id, r.pharmacist_id)
                and (r.connected_at is not null or r.started_at > now() - interval '90 seconds')) then
    raise exception 'conflict: callee busy %', v_role;
  end if;
  insert into public.call_records (session_id, pharmacist_id, patient_id, type, caller_id)
    values (p_session, s.pharmacist_id, s.patient_id, p_type, p_actor)
    returning * into c;
  return jsonb_build_object('call_id', c.id, 'session_id', c.session_id, 'type', c.type,
    'caller_name', (select u.full_name from public.users u where u.id = p_actor),
    'callee_id', v_callee,
    'callee_role', v_role, -- 100
    'callee_token', (select u.fcm_token from public.users u where u.id = v_callee and u.deleted_at is null),
    'callee_tokens', (select coalesce(jsonb_agg(d.fcm_token), '[]'::jsonb) from public.user_devices d
                       join public.users u on u.id = d.user_id
                      where d.user_id = v_callee and u.deleted_at is null));
end $function$;

-- ---- JSON phiên: thêm "free" để app ẩn nút video (thân lấy từ live 24/11)
create or replace function dfoi_consultation.session_dto(s public.consultation_sessions, p_now timestamptz)
returns jsonb language sql stable set search_path = '' as $function$
  select jsonb_build_object('id', s.id, 'patientId', s.patient_id, 'pharmacistId', s.pharmacist_id,
    'patientName', (select u.full_name from public.users u where u.id = s.patient_id),
    'patientAvatarUrl', (select u.avatar_url from public.users u
      where u.id = s.patient_id and u.deleted_at is null),
    'pharmacistName', (select u.full_name from public.users u where u.id = s.pharmacist_id),
    'pharmacistAvatarUrl', (select u.avatar_url from public.users u
      where u.id = s.pharmacist_id and u.deleted_at is null),
    'topic', s.topic, 'requestNote', s.request_note,
    'status', case when s.status = 'PENDING' and dfoi_consultation.request_expired(s.created_at,p_now)
      then 'EXPIRED' else s.status end,
    'createdAt', s.created_at, 'acceptedAt', s.accepted_at,
    'endedAt', case when s.status = 'PENDING' and dfoi_consultation.request_expired(s.created_at,p_now)
      then s.created_at + interval '15 minutes' else s.ended_at end,
    'endedBy', s.ended_by, 'cancelledBy', s.cancelled_by, 'expiresAt', s.created_at + interval '15 minutes',
    'free', s.free); -- 132
$function$;

create or replace function public.consult_session_json(s public.consultation_sessions)
returns jsonb language sql stable set search_path = '' as $function$
  select jsonb_build_object('id', s.id, 'status', s.status, 'topic', s.topic, 'requestNote', s.request_note,
    'patientId', s.patient_id, 'pharmacistId', s.pharmacist_id,
    'patientName', (select u.full_name from public.users u where u.id = s.patient_id),
    'patientAvatarUrl', (select u.avatar_url from public.users u
      where u.id = s.patient_id and u.deleted_at is null),
    'pharmacistName', (select u.full_name from public.users u where u.id = s.pharmacist_id),
    'pharmacistAvatarUrl', (select u.avatar_url from public.users u
      where u.id = s.pharmacist_id and u.deleted_at is null),
    'createdAt', s.created_at, 'acceptedAt', s.accepted_at, 'endedAt', s.ended_at, 'endedBy', s.ended_by,
    'rating', s.rating, 'feedback', s.feedback,
    'free', s.free); -- 132
$function$;

-- Kiểm:
--   select count(*) from pharmacist_profiles where accepts_free_sessions;                         → 0 lúc đầu
--   select pg_get_functiondef('public.call_start(uuid,uuid,text)'::regprocedure) ~ 'free session'; → true
--   select pg_get_functiondef('public.plan_call_pending(uuid,integer)'::regprocedure) ~ 'v_free';  → true
--   select dfoi_consultation.session_dto(s, now()) ? 'free' from consultation_sessions s limit 1;  → true
