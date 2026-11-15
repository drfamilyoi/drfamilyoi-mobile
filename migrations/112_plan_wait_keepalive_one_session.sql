-- 112_plan_wait_keepalive_one_session.sql — Huy, 12/11/2026 (fix #2).
--
-- (1) Yêu cầu dùng lượt ("Gọi dược sĩ ngay" / "Tư vấn miễn phí") chờ không giới hạn: không còn 3 phút cố định.
--     Yêu cầu sống chừng nào app còn hỏi trạng thái (màn chờ hỏi mỗi 3 giây; bấm back thì hub hỏi tiếp mỗi 5
--     giây ở nền). Mỗi lần hỏi `plan_call_detail` dời `expires_at` thêm 60 giây. App bị tắt hẳn → không ai hỏi →
--     60 giây sau yêu cầu hết hạn như cũ (pending ẩn nó, cron `plan-calls` đóng nó). Mọi chỗ đã dựa vào
--     `expires_at` (pending, accept, cancel, claim_plan_call_timeouts) giữ nguyên.
-- (2) Chỉ dược sĩ đang trong ca thấy yêu cầu: ngoài ca `plan_call_pending` trả danh sách rỗng (không lỗi).
-- (3) Mỗi người chỉ một phiên tư vấn ACTIVE một lúc — cả bệnh nhân lẫn dược sĩ, mọi đường tạo phiên (ghép nhanh,
--     nhận yêu cầu trả phí, vào lịch hẹn). Trigger báo `conflict: …` (BE trả 409 kèm câu này), khoá cố vấn theo
--     người để hai giao dịch cùng lúc không lọt; unique index một phần là chốt cuối.
--     Gửi yêu cầu dùng lượt khi đang có phiên ACTIVE: `conflict: you already have an active session`.
-- (4) Nhận yêu cầu: lệnh UPDATE cuối chỉ chạy khi yêu cầu còn OPEN (chốt phụ cho "ai bấm trước thắng", ngoài
--     khoá hàng FOR UPDATE đã có).
--
-- Chạy sau 110. Không cần deploy BE (BE đã map `conflict:` → 409). App cũ vẫn chạy: đồng hồ 3 phút của app cũ
-- đếm về 0 rồi hỏi lại, yêu cầu vẫn OPEN nên app cũ chờ tiếp.
-- Trước khi chạy: câu kiểm đầu tiên ở cuối file phải ra 0 (không ai đang có hai phiên ACTIVE).

begin;

-- ---------------------------------------------------------------- (1) chờ không giới hạn khi app còn hỏi
create or replace function public.plan_call_detail(p_actor uuid, p_request uuid)
returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_now timestamptz := now();
  r     public.plan_call_requests%rowtype;
begin
  select * into r from public.plan_call_requests where id = p_request and patient_id = p_actor;
  if not found then
    raise exception 'not found: request';
  end if;
  -- Bệnh nhân còn đang chờ (app còn hỏi): giữ yêu cầu sống thêm 60 giây.
  if private.plan_request_status(r, v_now) = 'OPEN' then
    update public.plan_call_requests set expires_at = v_now + interval '60 seconds'
     where id = r.id and status = 'OPEN' returning * into r;
  end if;
  return private.plan_request_dto(r, v_now);
end;
$$;

-- Thời gian đã chờ, để app đếm lên thay cho đếm ngược.
create or replace function private.plan_request_dto(r public.plan_call_requests, p_now timestamptz)
returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', r.id, 'status', private.plan_request_status(r, p_now),
    'createdAt', r.created_at, 'expiresAt', r.expires_at, 'sessionId', r.session_id,
    'remainingSeconds', greatest(0, floor(extract(epoch from (r.expires_at - p_now))))::integer,
    'waitedSeconds', greatest(0, floor(extract(epoch from (coalesce(r.closed_at, p_now) - r.created_at))))::integer,
    'closeReason', r.close_reason, 'pharmacistId', r.pharmacist_id,
    'topic', r.topic, 'requestNote', r.request_note,
    'serverNow', p_now);
$$;
revoke all on function private.plan_request_dto(public.plan_call_requests, timestamptz) from public, anon, authenticated;

-- 110 + hạn ban đầu 60 giây (dời mỗi lần hỏi) + chặn khi đang có phiên ACTIVE.
create or replace function public.plan_call_create(p_actor uuid, p_pharmacist uuid default null,
                                                   p_topic text default null, p_note text default null,
                                                   p_attachments uuid[] default null)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_now   timestamptz := now();
  r       public.plan_call_requests%rowtype;
  v_src   jsonb;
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
    return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', true, 'pharmacistTokens', '[]'::jsonb);
  end if;
  if exists (select 1 from public.consultation_sessions where patient_id = p_actor and status = 'ACTIVE') then
    raise exception 'conflict: you already have an active session';
  end if;
  if p_pharmacist is not null and (p_pharmacist = p_actor or not private.plan_pharmacist_ok(p_pharmacist, true)) then
    raise exception 'conflict: pharmacist not on duty';
  end if;
  v_src := public.consultation_call_source(p_actor);
  if v_src ->> 'source' = 'NONE' then
    raise exception 'conflict: no plan calls left';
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
  insert into public.plan_call_requests (patient_id, pharmacist_id, created_at, expires_at, topic, request_note)
  values (p_actor, p_pharmacist, v_now, v_now + interval '60 seconds', v_topic, v_note) returning * into r;
  if cardinality(v_ids) > 0 then
    update public.consultation_attachments set plan_request_id = r.id, payment_id = null where id = any(v_ids);
  end if;
  return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', false,
    'source', v_src ->> 'source', 'callMinutes', v_src -> 'maxCallMinutes',
    'pharmacistTokens', coalesce((select jsonb_agg(distinct t)
        from public.pharmacist_profiles p
        cross join lateral jsonb_array_elements_text(private.user_push_tokens(p.user_id)) t
       where p.on_duty is true and p.user_id <> p_actor and private.plan_pharmacist_ok(p.user_id, true)
         and (p_pharmacist is null or p.user_id = p_pharmacist)), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------- (2) chỉ dược sĩ trong ca thấy yêu cầu
create or replace function public.plan_call_pending(p_actor uuid, p_limit integer default 50)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_now timestamptz := now();
begin
  if not private.plan_pharmacist_ok(p_actor, false) then
    raise exception 'forbidden: approved non-suspended pharmacist required';
  end if;
  if not private.plan_pharmacist_ok(p_actor, true) then
    return jsonb_build_object('serverNow', v_now, 'items', '[]'::jsonb);
  end if;
  return jsonb_build_object('serverNow', v_now, 'items', coalesce((
    select jsonb_agg(private.plan_request_dto(r, v_now) || jsonb_build_object(
             'patientName', u.full_name, 'patientAvatarUrl', u.avatar_url, 'direct', r.pharmacist_id is not null,
             'attachmentCount', (select count(*) from public.consultation_attachments a where a.plan_request_id = r.id),
             'waitingSeconds', greatest(0, floor(extract(epoch from (v_now - r.created_at))))::integer)
           order by r.created_at, r.id)
      from (select * from public.plan_call_requests r
             where r.status = 'OPEN' and r.expires_at > v_now and r.patient_id <> p_actor
               and (r.pharmacist_id is null or r.pharmacist_id = p_actor)
               and not exists (select 1 from public.plan_call_request_rejections j
                                where j.request_id = r.id and j.pharmacist_id = p_actor)
             order by r.created_at, r.id
             limit least(greatest(coalesce(p_limit, 50), 1), 100)) r
      join public.users u on u.id = r.patient_id), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------- (3) một phiên ACTIVE mỗi người
create or replace function private.one_active_session()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status <> 'ACTIVE' or (tg_op = 'UPDATE' and old.status = 'ACTIVE') then
    return new;
  end if;
  -- Khoá theo người, cùng thứ tự cho mọi giao dịch (tránh deadlock), giữ tới hết giao dịch: hai lần nhận/vào
  -- phiên cùng lúc của cùng một người chạy lần lượt, lần sau thấy phiên của lần trước.
  perform pg_advisory_xact_lock(hashtextextended('active-session:' || x::text, 0))
     from unnest(array[least(new.patient_id, new.pharmacist_id), greatest(new.patient_id, new.pharmacist_id)]) x
    where x is not null;
  if exists (select 1 from public.consultation_sessions s
              where s.pharmacist_id = new.pharmacist_id and s.status = 'ACTIVE' and s.id <> new.id) then
    raise exception 'conflict: pharmacist already in another session';
  end if;
  if exists (select 1 from public.consultation_sessions s
              where s.patient_id = new.patient_id and s.status = 'ACTIVE' and s.id <> new.id) then
    raise exception 'conflict: patient already in another session';
  end if;
  return new;
end;
$$;
revoke all on function private.one_active_session() from public, anon, authenticated;

drop trigger if exists consultation_sessions_one_active on public.consultation_sessions;
create trigger consultation_sessions_one_active
  before insert or update of status on public.consultation_sessions
  for each row execute function private.one_active_session();

create unique index if not exists consultation_sessions_one_active_pharmacist
  on public.consultation_sessions (pharmacist_id) where status = 'ACTIVE';
create unique index if not exists consultation_sessions_one_active_patient
  on public.consultation_sessions (patient_id) where status = 'ACTIVE';

-- ---------------------------------------------------------------- (4) nhận: chốt phụ "ai trước thắng"
create or replace function public.plan_call_accept(p_actor uuid, p_request uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_now     timestamptz := now();
  r         public.plan_call_requests%rowtype;
  v_session uuid;
  v_quota   jsonb;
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
  update public.plan_call_requests set status = 'ACCEPTED', accepted_by = p_actor, session_id = v_session,
         closed_at = v_now, close_reason = 'ACCEPTED'
   where id = r.id and status = 'OPEN' returning * into r;
  if not found then
    raise exception 'conflict: already taken';
  end if;
  return jsonb_build_object('accepted', true, 'sessionId', v_session, 'request', private.plan_request_dto(r, v_now),
    'source', v_quota ->> 'source', 'callMinutes', v_quota -> 'callMinutes',
    'patientTokens', private.user_push_tokens(r.patient_id));
end;
$$;

do $$
declare f text;
begin
  foreach f in array array['plan_call_create(uuid, uuid, text, text, uuid[])', 'plan_call_pending(uuid, integer)',
                           'plan_call_accept(uuid, uuid)', 'plan_call_detail(uuid, uuid)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
commit;

-- Kiểm (SQL editor):
--   Trước khi chạy — phải ra 0:
--   select count(*) from (select pharmacist_id from public.consultation_sessions where status = 'ACTIVE'
--     group by 1 having count(*) > 1 union all select patient_id from public.consultation_sessions
--     where status = 'ACTIVE' group by 1 having count(*) > 1) x;
--   Sau khi chạy:
--   select provolatile from pg_proc where proname = 'plan_call_detail';                         → v
--   select tgname from pg_trigger where tgname = 'consultation_sessions_one_active';             → 1 dòng
--   select indexname from pg_indexes where indexname like 'consultation_sessions_one_active_%';   → 2 dòng
--   select public.plan_call_pending('<id dược sĩ đang NGOÀI ca>') -> 'items';                    → []
--   Gỡ: drop trigger consultation_sessions_one_active on public.consultation_sessions;
--       drop index consultation_sessions_one_active_pharmacist, consultation_sessions_one_active_patient;
--       rồi chạy lại 110.
