-- 168_quick_match_handoff (DFOI-492)
--
-- "Tư vấn ngay" ở S31 (ghép nhanh, bệnh nhân không chọn dược sĩ):
--
-- 1. Thứ tự chọn: miễn phí → giá thấp → điểm đánh giá (trung bình rồi số lượt) → rảnh lâu nhất (phiên gần nhất cũ
--    nhất) → ngẫu nhiên. Dược sĩ đã từ chối / để quá giờ yêu cầu nhanh của chính bệnh nhân này trong 10 phút xếp cuối.
--    Trước đó: miễn phí → giá → user_id (cùng giá thì luôn cùng một người, bỏ qua đánh giá).
-- 2. Mỗi dược sĩ có 60 giây. Không nhận hoặc từ chối → chính yêu cầu đó chuyển sang người kế tiếp (giữ chủ đề, ghi
--    chú, tệp). Không bao giờ tự lên giá: yêu cầu miễn phí chỉ chuyển giữa dược sĩ miễn phí; yêu cầu đã trả tiền chỉ
--    sang dược sĩ giá ≤ số đã trả; yêu cầu dùng lượt nhóm sang bất kỳ ai. Hết người → EXPIRED / NO_PHARMACIST
--    (đã trả tiền thì trigger plan_request_refund hoàn tiền như mọi yêu cầu hết hạn). Bấm lại thì báo giá mới.
-- 3. Yêu cầu gửi thẳng dược sĩ bệnh nhân chọn trên thẻ giữ như cũ (không chuyển). Tìm nhanh trả phí gửi chung (130)
--    không đổi.
--
-- Chuyển người chạy khi bệnh nhân hỏi trạng thái (plan_call_detail, app hỏi mỗi 3–5 giây) và khi dược sĩ từ chối —
-- không cần cron. BE mới gọi claim_quick_offer_push sau hai lệnh đó để push người mới; BE cũ không push, dược sĩ
-- vẫn thấy yêu cầu ở p15 (hỏi lại mỗi 5 giây). Không hàm nào trả token máy cho app.
--
-- Chạy sau 135 (plan_call_accept / plan_call_pending) và 136. Chạy lại được.

-- ---------------------------------------------------------------- cột
alter table public.plan_call_requests add column if not exists quick boolean not null default false;
alter table public.plan_call_requests add column if not exists offered_at timestamptz;
alter table public.plan_call_requests add column if not exists pushed_handoffs integer not null default 0;
alter table public.plan_call_requests add column if not exists max_fee_vnd integer;
alter table public.plan_call_requests add column if not exists handoffs integer not null default 0;

create index if not exists plan_call_request_rejections_pharmacist
  on public.plan_call_request_rejections (pharmacist_id, created_at);
create index if not exists consultation_sessions_pharmacist_latest
  on public.consultation_sessions (pharmacist_id, created_at desc);

-- ---------------------------------------------------------------- xếp hạng
-- p_mode: 'FREE' = chỉ dược sĩ miễn phí; p_max_fee: yêu cầu đã trả tiền, chỉ giá ≤ số đó (gần số đã trả nhất trước).
create or replace function private.quick_candidates(p_patient uuid, p_mode text, p_max_fee integer, p_request uuid)
returns table (pharmacist_id uuid, free boolean, fee_vnd integer)
language sql
volatile
security definer
set search_path = ''
as $$
  select p.user_id, f.free, p.consultation_fee_vnd
    from public.pharmacist_profiles p
    join public.users u on u.id = p.user_id
   cross join lateral (select private.free_pharmacist_ok(p.user_id) as free) f
   where p.user_id <> p_patient
     and private.plan_pharmacist_ok(p.user_id, true)
     and (p_request is null or not exists (
           select 1 from public.plan_call_request_rejections j
            where j.request_id = p_request and j.pharmacist_id = p.user_id))
     and (p_mode is distinct from 'FREE' or f.free)
     and (p_max_fee is null or p.consultation_fee_vnd <= p_max_fee)
   order by
     exists (select 1 from public.plan_call_request_rejections j
               join public.plan_call_requests q on q.id = j.request_id
              where q.patient_id = p_patient and q.quick and j.pharmacist_id = p.user_id
                and j.created_at > now() - interval '10 minutes'),
     case when p_max_fee is null then f.free end desc nulls last,
     case when p_max_fee is null then (case when f.free then 0 else p.consultation_fee_vnd end)
          else -p.consultation_fee_vnd end,
     coalesce(u.rating_avg, 0) desc,
     coalesce(u.rating_count, 0) desc,
     (select max(s.created_at) from public.consultation_sessions s where s.pharmacist_id = p.user_id) asc nulls first,
     random()
$$;
revoke all on function private.quick_candidates(uuid, text, integer, uuid) from public;

-- ---------------------------------------------------------------- báo giá
create or replace function public.consultation_price_quote(p_actor uuid, p_pharmacist uuid default null)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_quote jsonb;
begin
  if not exists (select 1 from public.users where id = p_actor and deleted_at is null
    and role in ('PATIENT', 'USER', 'HOST', 'MEMBER')) then
    return jsonb_build_object('code', 4007, 'httpStatus', 403, 'message', 'patient account required');
  end if;
  if p_pharmacist is null then
    -- 168: ghép nhanh — cùng thứ tự với việc chuyển người.
    select jsonb_build_object('pharmacistId', p.user_id, 'pharmacistName', u.full_name,
                              'feeVnd', case when c.free then 0 else p.consultation_fee_vnd end,
                              'priceVersion', p.consultation_fee_version, 'free', c.free)
      into v_quote
      from (select * from private.quick_candidates(p_actor, null, null, null) limit 1) c
      join public.pharmacist_profiles p on p.user_id = c.pharmacist_id
      join public.users u on u.id = p.user_id;
  else
    select jsonb_build_object('pharmacistId', p.user_id, 'pharmacistName', u.full_name,
                              'feeVnd', case when private.free_consultation_candidate(p) then 0 else p.consultation_fee_vnd end,
                              'priceVersion', p.consultation_fee_version, 'free', private.free_consultation_candidate(p))
      into v_quote
      from public.pharmacist_profiles p join public.users u on u.id = p.user_id
     where p.user_id <> p_actor and p.user_id = p_pharmacist
       and private.plan_pharmacist_ok(p.user_id, false);
  end if;
  if v_quote is null then
    return jsonb_build_object('code', 4004, 'httpStatus', 409, 'message', 'pharmacist unavailable');
  end if;
  return jsonb_build_object('code', 0, 'httpStatus', 200, 'data', v_quote);
end;
$$;
revoke all on function public.consultation_price_quote(uuid, uuid) from public, anon, authenticated;
grant execute on function public.consultation_price_quote(uuid, uuid) to service_role;

-- ---------------------------------------------------------------- DTO (thêm quick, handoffs)
create or replace function private.plan_request_dto(r public.plan_call_requests, p_now timestamptz)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('id', r.id, 'status', private.plan_request_status(r, p_now),
    'createdAt', r.created_at, 'expiresAt', r.expires_at, 'sessionId', r.session_id,
    'remainingSeconds', greatest(0, floor(extract(epoch from (r.expires_at - p_now))))::integer,
    'waitedSeconds', greatest(0, floor(extract(epoch from (coalesce(r.closed_at, p_now) - r.created_at))))::integer,
    'closeReason', r.close_reason, 'pharmacistId', r.pharmacist_id,
    'topic', r.topic, 'requestNote', r.request_note,
    'autoVoice', r.auto_voice, 'free', r.consultation_mode = 'FREE',
    'paid', exists (select 1 from public.payments p where p.plan_request_id = r.id),
    'quick', r.quick, 'handoffs', r.handoffs,
    'serverNow', p_now);
$$;

-- ---------------------------------------------------------------- chuyển người
create or replace function private.quick_handoff(p_request uuid, p_now timestamptz)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  r      public.plan_call_requests%rowtype;
  v_next uuid;
begin
  select * into r from public.plan_call_requests where id = p_request for update;
  if not found or not r.quick or private.plan_request_status(r, p_now) <> 'OPEN' then
    return false;
  end if;
  if r.pharmacist_id is not null then
    insert into public.plan_call_request_rejections (request_id, pharmacist_id)
    values (r.id, r.pharmacist_id) on conflict do nothing;
  end if;
  select c.pharmacist_id into v_next
    from private.quick_candidates(r.patient_id, r.consultation_mode, r.max_fee_vnd, r.id) c limit 1;
  if v_next is null then
    update public.plan_call_requests
       set status = 'EXPIRED', closed_at = p_now, close_reason = 'NO_PHARMACIST'
     where id = r.id;
    return false;
  end if;
  update public.plan_call_requests
     set pharmacist_id = v_next, offered_at = p_now, handoffs = handoffs + 1,
         expires_at = greatest(expires_at, p_now + interval '60 seconds')
   where id = r.id;
  return true;
end;
$$;
revoke all on function private.quick_handoff(uuid, timestamptz) from public;

-- BE gọi sau detail / reject: token của dược sĩ đang được mời nếu chưa push lần mời này. Một lần mỗi lần mời.
create or replace function public.claim_quick_offer_push(p_request uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.plan_call_requests%rowtype;
begin
  -- Lần mời đầu đã được push lúc tạo; mỗi lần chuyển (handoffs tăng) push đúng một lần.
  update public.plan_call_requests
     set pushed_handoffs = handoffs
   where id = p_request and quick and status = 'OPEN' and pharmacist_id is not null
     and pushed_handoffs < handoffs
  returning * into r;
  if not found then
    return jsonb_build_object('pharmacistTokens', '[]'::jsonb);
  end if;
  return jsonb_build_object('requestId', r.id, 'pharmacistTokens', private.user_push_tokens(r.pharmacist_id));
end;
$$;
revoke all on function public.claim_quick_offer_push(uuid) from public, anon, authenticated;
grant execute on function public.claim_quick_offer_push(uuid) to service_role;

-- ---------------------------------------------------------------- detail: hết 60 giây thì chuyển
create or replace function public.plan_call_detail(p_actor uuid, p_request uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_now timestamptz := now();
  r     public.plan_call_requests%rowtype;
begin
  select * into r from public.plan_call_requests where id = p_request and patient_id = p_actor;
  if not found then
    raise exception 'not found: request';
  end if;
  -- 168: ghép nhanh, dược sĩ đang được mời đã có 60 giây mà chưa nhận → người kế tiếp.
  if r.quick and private.plan_request_status(r, v_now) = 'OPEN'
     and r.offered_at is not null and r.offered_at <= v_now - interval '60 seconds' then
    perform private.quick_handoff(r.id, v_now);
    select * into r from public.plan_call_requests where id = p_request;
  end if;
  -- Bệnh nhân còn đang chờ (app còn hỏi): giữ yêu cầu sống thêm 60 giây.
  if private.plan_request_status(r, v_now) = 'OPEN' then
    update public.plan_call_requests set expires_at = v_now + interval '60 seconds'
     where id = r.id and status = 'OPEN' returning * into r;
  end if;
  return private.plan_request_dto(r, v_now);
end;
$$;

-- ---------------------------------------------------------------- reject: ghép nhanh thì chuyển, không đóng
create or replace function public.plan_call_reject(p_actor uuid, p_request uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.plan_pharmacist_ok(p_actor, false) then
    raise exception 'forbidden: approved non-suspended pharmacist required';
  end if;
  if not exists (select 1 from public.plan_call_requests where id = p_request and patient_id <> p_actor) then
    raise exception 'not found: request';
  end if;
  insert into public.plan_call_request_rejections (request_id, pharmacist_id) values (p_request, p_actor)
  on conflict do nothing;
  if exists (select 1 from public.plan_call_requests
              where id = p_request and quick and pharmacist_id = p_actor and status = 'OPEN') then
    perform private.quick_handoff(p_request, now());
  else
    update public.plan_call_requests set status = 'CANCELLED', closed_at = now(), close_reason = 'REJECTED'
     where id = p_request and pharmacist_id = p_actor and status = 'OPEN';
  end if;
  return jsonb_build_object('id', p_request, 'rejected', true);
end;
$$;

-- ---------------------------------------------------------------- tạo yêu cầu (dùng lượt / miễn phí) có p_quick
drop function if exists public.quoted_plan_call_create(uuid, uuid, bigint, boolean, text, text, uuid[]);
create or replace function public.quoted_plan_call_create(p_actor uuid, p_pharmacist uuid, p_version bigint,
  p_auto_voice boolean, p_topic text, p_note text, p_attachments uuid[], p_quick boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_now   timestamptz := now();
  r       public.plan_call_requests%rowtype;
  v_src   jsonb;
  v_quote jsonb;
  v_free boolean;
  v_topic text := nullif(btrim(coalesce(p_topic, '')), '');
  v_note  text := nullif(btrim(coalesce(p_note, '')), '');
  v_ids   uuid[] := array(select distinct x from unnest(coalesce(p_attachments, '{}')) x where x is not null);
  v_ok    integer;
  v_quick boolean := coalesce(p_quick, false);
begin
  if p_actor is null then
    raise exception 'forbidden: not signed in';
  end if;
  perform 1 from public.users where id = p_actor and deleted_at is null
    and role in ('PATIENT','USER','HOST','MEMBER') for no key update;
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
    -- 168: yêu cầu nhanh có thể đã chuyển sang dược sĩ khác — "gửi lại" nhanh trả đúng yêu cầu đó.
    if (r.quick and v_quick and r.auto_voice = coalesce(p_auto_voice, false)) is not true
       and (r.pharmacist_id is distinct from p_pharmacist or r.auto_voice <> coalesce(p_auto_voice, false)) then
      raise exception 'conflict: you already have a consultation request';
    end if;
    update public.plan_call_requests set expires_at = v_now + interval '60 seconds' where id = r.id returning * into r;
    return private.plan_request_dto(r, v_now) || jsonb_build_object('existing', true, 'pharmacistTokens', '[]'::jsonb);
  end if;
  if exists (select 1 from public.consultation_sessions where patient_id = p_actor and status = 'ACTIVE'
               and order_id is null and prescription_purchase_id is null) then -- 136
    raise exception 'conflict: you already have an active session';
  end if;
  v_quote := private.check_consultation_quote(p_actor, p_pharmacist, p_version, true);
  if v_quote ->> 'code' = '4204' then raise exception 'conflict: consultation price changed'; end if;
  if v_quote ->> 'code' <> '0' then raise exception 'conflict: pharmacist not on duty'; end if;
  v_free := (v_quote #>> '{data,free}')::boolean;
  -- 168: báo giá nhanh coi dược sĩ bật "Nhận khách hàng mới" là miễn phí; giữ đúng như vậy khi tạo.
  if v_quick and not v_free and private.free_pharmacist_ok(p_pharmacist) then
    v_free := true;
  end if;
  if not v_free then
    v_src := public.consultation_call_source(p_actor);
    if v_src ->> 'source' is distinct from 'GROUP_QUOTA' then raise exception 'conflict: no plan calls left'; end if;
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
  insert into public.plan_call_requests (patient_id, pharmacist_id, created_at, expires_at, topic, request_note,
                                         consultation_mode, auto_voice, quick, offered_at)
  values (p_actor, p_pharmacist, v_now, v_now + interval '60 seconds', v_topic, v_note,
          case when v_free then 'FREE' else 'PLAN' end, coalesce(p_auto_voice, false),
          v_quick, case when v_quick then v_now end)
  returning * into r;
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
revoke all on function public.quoted_plan_call_create(uuid, uuid, bigint, boolean, text, text, uuid[], boolean)
  from public, anon, authenticated;
grant execute on function public.quoted_plan_call_create(uuid, uuid, bigint, boolean, text, text, uuid[], boolean)
  to service_role;

-- ---------------------------------------------------------------- tìm nhanh trả phí theo báo giá (p_quick)
-- Trả xong thì confirm_payment_core đi nhánh 130 (request.quick) với pharmacist_id của báo giá: yêu cầu nằm ở
-- plan_call_requests như mọi ghép nhanh, hết người thì hoàn tiền qua trigger plan_request_refund.
drop function if exists public.create_quoted_consultation_payment(uuid, uuid, bigint, text, text, timestamptz, text, integer, boolean, uuid);
create or replace function public.create_quoted_consultation_payment(p_actor uuid, p_pharmacist uuid, p_version bigint,
  p_topic text, p_note text, p_starts_at timestamptz, p_gateway text, p_test_divisor integer default null,
  p_auto_voice boolean default false, p_attempt uuid default null, p_quick boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_quote jsonb;
  v_price integer;
  v_payment jsonb;
  v_existing public.payments%rowtype;
begin
  if p_attempt is not null then
    perform pg_advisory_xact_lock(hashtextextended(p_actor::text || ':' || p_attempt::text, 454));
    select * into v_existing from public.payments
     where purpose = 'CONSULTATION' and patient_id = p_actor and request->>'attempt' = p_attempt::text;
    if found then
      if v_existing.pharmacist_id is distinct from p_pharmacist or v_existing.gateway is distinct from p_gateway
        or (v_existing.request->>'startsAt')::timestamptz is distinct from p_starts_at then
        return jsonb_build_object('code', 4001, 'httpStatus', 400, 'message', 'checkout attempt already used');
      end if;
      if v_existing.status not in ('PENDING', 'PAID', 'SETTLED') then
        return jsonb_build_object('code', 4202, 'httpStatus', 409, 'message', 'checkout attempt closed');
      end if;
      return jsonb_build_object('code', 0, 'data', jsonb_build_object(
        'paymentId', v_existing.id, 'reference', v_existing.reference, 'orderCode', v_existing.order_code,
        'amount', v_existing.amount, 'createdAt', v_existing.created_at,
        'fee', jsonb_build_object('feeVnd', v_existing.list_price_vnd),
        'holdExpiresAt', (select expires_at from public.consultation_slot_holds where payment_id = v_existing.id),
        'checkout', coalesce(v_existing.request->'checkout',
          case when v_existing.status in ('PAID', 'SETTLED') then '{}'::jsonb end)));
    end if;
  end if;
  v_quote := private.check_consultation_quote(p_actor, p_pharmacist, p_version, p_starts_at is null);
  if (v_quote ->> 'code')::integer <> 0 then return v_quote; end if;
  v_price := (v_quote #>> '{data,feeVnd}')::integer;
  if v_price = 0 then
    return jsonb_build_object('code', 4205, 'httpStatus', 409, 'message', 'free consultation does not require payment');
  end if;
  if public.consultation_call_source(p_actor)->>'source' = 'GROUP_QUOTA' then
    return jsonb_build_object('code', 4206, 'httpStatus', 409, 'message', 'plan quota is available');
  end if;
  v_payment := public.create_consultation_payment(p_actor, p_pharmacist, p_topic, p_note, p_starts_at, p_gateway,
    case when p_gateway = 'PAYOS' and p_test_divisor > 0 then greatest(1, v_price / p_test_divisor) end);
  if v_payment ->> 'code' = '0' then
    update public.payments set request = request || jsonb_strip_nulls(jsonb_build_object(
      'autoVoice', p_starts_at is null and p_auto_voice, 'attempt', p_attempt,
      'quick', case when p_starts_at is null and coalesce(p_quick, false) then true end))
     where id = (v_payment #>> '{data,paymentId}')::uuid;
  end if;
  return v_payment;
end;
$$;
revoke all on function public.create_quoted_consultation_payment(uuid, uuid, bigint, text, text, timestamptz, text, integer, boolean, uuid, boolean)
  from public, anon, authenticated;
grant execute on function public.create_quoted_consultation_payment(uuid, uuid, bigint, text, text, timestamptz, text, integer, boolean, uuid, boolean)
  to service_role;

-- Yêu cầu do confirm_payment_core tạo cho tìm nhanh trả phí theo báo giá: đánh dấu nhanh, trần giá = giá đã trả.
create or replace function private.paid_quick_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.plan_request_id is not null and old.plan_request_id is null
     and new.pharmacist_id is not null and new.request->>'quick' = 'true' then
    update public.plan_call_requests
       set quick = true, offered_at = created_at, max_fee_vnd = new.list_price_vnd
     where id = new.plan_request_id;
  end if;
  return null;
end;
$$;
revoke all on function private.paid_quick_request() from public;
drop trigger if exists zz_paid_quick_request on public.payments;
create trigger zz_paid_quick_request
  after update of plan_request_id on public.payments
  for each row execute function private.paid_quick_request();

-- Gỡ: chạy lại các hàm từ 133/135 (consultation_price_quote, plan_request_dto, plan_call_detail, plan_call_reject,
-- quoted_plan_call_create 7 tham số, create_quoted_consultation_payment 10 tham số), rồi
--   drop trigger if exists zz_paid_quick_request on public.payments;
--   drop function if exists public.claim_quick_offer_push(uuid), private.quick_handoff(uuid, timestamptz),
--     private.quick_candidates(uuid, text, integer, uuid), private.paid_quick_request();
-- Cột mới để lại cũng được.

-- Kiểm: scripts/payments/test168.sql (chạy trong giao dịch, rollback).
