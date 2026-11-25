-- 135 · Tư vấn miễn phí gửi chung (DFOI-445). Khoa, 24/11/2026.
--
-- Từng mang số 132 (đã chạy trên live 24/11 TRƯỚC 131–134 của Huy, DFOI-441/443/454). Đổi số khi merge dev vì trùng
-- 132_pharmacist_consultation_prices; viết lại trên 133/134 của Huy, vì 133 của Huy đã ghi đè plan_call_accept,
-- call_start, session_dto, consult_session_json trên live.
--
-- Huy (133) đã có phiên miễn phí: consultation_mode = 'FREE' khi bệnh nhân chọn một dược sĩ giá 0₫. File này chỉ
-- thêm phần 445 mà 133 không có: yêu cầu miễn phí KHÔNG chọn dược sĩ, gửi tới mọi dược sĩ đang trực có giá 0₫ hoặc
-- đã bật "Nhận khách hàng mới" (pharmacist_profiles.accepts_free_sessions). private.free_pharmacist_ok là chỗ DUY
-- NHẤT quyết định ai đủ điều kiện. Yêu cầu và phiên dùng chung consultation_mode = 'FREE' của Huy, nên không lượt,
-- không thanh toán, không thu nhập, và luật video là của Huy (private.consultation_video_allowed: phiên FREE có video
-- chỉ khi bệnh nhân có gói Gia đình / Vàng). Cột free giữ lại: yêu cầu free + pharmacist_id null = gửi chung; phiên
-- free = phiên miễn phí hoặc chat đơn thuốc (136).
--
-- Thay thân: plan_call_accept (Huy 133 + một kiểm tra), plan_call_pending (130 + lọc yêu cầu gửi chung).
-- Hàm mới: free_consult_create. Chạy sau 134. Chạy lại được. Kiểm: scripts/payments/test135.mjs
-- Gỡ: drop function public.free_consult_create(uuid, text, text, uuid[]); rồi chạy lại khối plan_call_accept của
--     133_quoted_consultation_routing và plan_call_pending của 130. Ba cột mới để lại (mặc định false) là vô hại.

-- ---- Cột
alter table public.pharmacist_profiles add column if not exists accepts_free_sessions boolean not null default false;
-- 018/020: cột của pharmacist_profiles cấp theo cột. Dược sĩ đọc + sửa cột của mình ở p36.
grant select (accepts_free_sessions), update (accepts_free_sessions) on public.pharmacist_profiles to authenticated;
alter table public.plan_call_requests add column if not exists free boolean not null default false;
alter table public.consultation_sessions add column if not exists free boolean not null default false;
-- Chat của đơn thuốc (136, DFOI-463) không tính là "phiên đang mở" của bệnh nhân. Cột thêm ở đây để
-- free_consult_create đã bỏ qua nó; khoá ngoại tới public.orders thêm ở 136.
alter table public.consultation_sessions add column if not exists order_id uuid;
-- Dòng tạo bởi bản 132 cũ (trước 133 của Huy) chỉ có free = true: gắn consultation_mode để thân của Huy hiểu.
update public.plan_call_requests set consultation_mode = 'FREE' where free and consultation_mode is null;
update public.consultation_sessions set consultation_mode = 'FREE'
 where free and order_id is null and consultation_mode is null;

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
    return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', true,
      'pharmacistTokens', '[]'::jsonb);
  end if;
  if exists (select 1 from public.consultation_sessions
              where patient_id = p_actor and status = 'ACTIVE' and order_id is null) then -- 136: chat đơn thuốc không tính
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
  insert into public.plan_call_requests (patient_id, created_at, expires_at, topic, request_note, free, consultation_mode)
  values (p_actor, v_now, v_now + interval '60 seconds', v_topic, v_note, true, 'FREE') returning * into r;
  if cardinality(v_ids) > 0 then
    update public.consultation_attachments set plan_request_id = r.id, payment_id = null where id = any(v_ids);
  end if;
  return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', false, 'source', 'FREE',
    'pharmacistTokens', coalesce((select jsonb_agg(distinct t)
        from public.pharmacist_profiles p
        cross join lateral jsonb_array_elements_text(private.user_push_tokens(p.user_id)) t
       where p.user_id <> p_actor and private.free_pharmacist_ok(p.user_id)), '[]'::jsonb));
end;
$$;
revoke execute on function public.free_consult_create(uuid, text, text, uuid[]) from public, anon, authenticated;
grant  execute on function public.free_consult_create(uuid, text, text, uuid[]) to service_role;

-- ---- Nhận (thân Huy 133 + kiểm tra yêu cầu miễn phí gửi chung)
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
  -- Khoá hàng yêu cầu: dược sĩ thứ hai chờ ở đây, rồi đọc bản mới nhất (đã ACCEPTED) → 409 "already taken".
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
  -- 135: yêu cầu miễn phí gửi chung (không chọn dược sĩ) chỉ cho dược sĩ 0₫ hoặc đã bật "Nhận khách hàng mới".
  if r.free and r.pharmacist_id is null and not private.free_pharmacist_ok(p_actor) then
    raise exception 'conflict: request no longer available';
  end if;

  -- 130: thứ tự khoá yêu cầu → thanh toán, như trigger hoàn tiền (cập nhật yêu cầu rồi request_refund).
  select * into v_pay from public.payments where plan_request_id = r.id for update;
  if found then
    if v_pay.status <> 'PAID' then
      raise exception 'conflict: request no longer available';
    end if;
    -- Phiên trả phí: không call_source, nên 099/115 không giới hạn phút hay tự đóng; kết thúc thì 082 chốt tiền.
    insert into public.consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at, topic, request_note)
    values (r.patient_id, p_actor, 'ACTIVE', v_now, v_now, r.topic, r.request_note) returning id into v_session;
    update public.payments set pharmacist_id = p_actor, session_id = v_session, updated_at = v_now where id = v_pay.id;
  elsif r.consultation_mode = 'FREE' then
    insert into public.consultation_sessions
      (patient_id, pharmacist_id, status, created_at, accepted_at, topic, request_note, consultation_mode, auto_voice, free)
    values (r.patient_id, p_actor, 'ACTIVE', v_now, v_now, r.topic, r.request_note, 'FREE', r.auto_voice, true) -- 135
    returning id into v_session;
  else
    begin
      insert into public.consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at, topic, request_note)
      values (r.patient_id, p_actor, 'ACTIVE', v_now, v_now, r.topic, r.request_note) returning id into v_session;
      v_quota := public.quota_reserve(r.patient_id, v_session, 1::smallint);
      if r.consultation_mode = 'PLAN' then
        update public.consultation_sessions set consultation_mode = 'PLAN', auto_voice = r.auto_voice,
          quota_finalized_at = case when r.auto_voice then v_now end where id = v_session;
      end if;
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
    'source', coalesce(v_quota ->> 'source', r.consultation_mode, 'PAID'), 'callMinutes', v_quota -> 'callMinutes',
    'patientTokens', private.user_push_tokens(r.patient_id));
end;
$function$;

-- ---- Hộp yêu cầu p15 (thân 130 + lọc yêu cầu miễn phí gửi chung; cờ free lấy từ plan_request_dto của Huy)
create or replace function public.plan_call_pending(p_actor uuid, p_limit integer default 50)
returns jsonb language plpgsql stable security definer set search_path = '' as $function$
declare
  v_now timestamptz := now();
  v_free boolean; -- 135
begin
  if not private.plan_pharmacist_ok(p_actor, false) then
    raise exception 'forbidden: approved non-suspended pharmacist required';
  end if;
  if not private.plan_pharmacist_ok(p_actor, true) then
    return jsonb_build_object('serverNow', v_now, 'items', '[]'::jsonb);
  end if;
  v_free := private.free_pharmacist_ok(p_actor); -- 135
  return jsonb_build_object('serverNow', v_now, 'items', coalesce((
    select jsonb_agg(private.plan_request_dto(r, v_now) || jsonb_build_object(
             'patientName', u.full_name, 'patientAvatarUrl', u.avatar_url, 'direct', r.pharmacist_id is not null,
             'attachmentCount', (select count(*) from public.consultation_attachments a
                                  where a.plan_request_id = r.id
                                     or a.payment_id = (select p.id from public.payments p where p.plan_request_id = r.id)),
             'waitingSeconds', greatest(0, floor(extract(epoch from (v_now - r.created_at))))::integer)
           order by r.created_at, r.id)
      from (select * from public.plan_call_requests r
             where r.status = 'OPEN' and r.expires_at > v_now and r.patient_id <> p_actor
               and (r.pharmacist_id is null or r.pharmacist_id = p_actor)
               and (not r.free or r.pharmacist_id is not null or v_free) -- 135
               and not exists (select 1 from public.plan_call_request_rejections j
                                where j.request_id = r.id and j.pharmacist_id = p_actor)
             order by r.created_at, r.id
             limit least(greatest(coalesce(p_limit, 50), 1), 100)) r
      join public.users u on u.id = r.patient_id), '[]'::jsonb));
end;
$function$;

-- Kiểm:
--   select count(*) from pharmacist_profiles where accepts_free_sessions;                                → số dược sĩ đã bật
--   select pg_get_functiondef('public.plan_call_accept(uuid,uuid)'::regprocedure) ~ 'free_pharmacist_ok';   → true
--   select pg_get_functiondef('public.plan_call_pending(uuid,integer)'::regprocedure) ~ 'v_free';        → true
--   select pg_get_functiondef('public.free_consult_create(uuid,text,text,uuid[])'::regprocedure) ~ 'FREE'; → true
