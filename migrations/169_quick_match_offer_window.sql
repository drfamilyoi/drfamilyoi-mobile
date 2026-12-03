-- Apply after 168. Keep the request expiry separate from the pharmacist's offer deadline.
begin;

create index if not exists plan_call_quick_due
  on public.plan_call_requests (offered_at, id)
  where quick and status = 'OPEN';
create index if not exists consultation_sessions_pharmacist_last_completed
  on public.consultation_sessions (pharmacist_id, (coalesce(ended_at, accepted_at)) desc nulls last)
  where status = 'COMPLETED' and order_id is null and prescription_purchase_id is null;

create or replace function private.quick_offer_deadline(r public.plan_call_requests)
returns timestamptz
language sql immutable
set search_path = ''
as $$
  select case when r.quick then r.offered_at + interval '30 seconds' end;
$$;
revoke all on function private.quick_offer_deadline(public.plan_call_requests) from public, anon, authenticated;

create or replace function private.start_quick_offer()
returns trigger
language plpgsql set search_path = ''
as $$
begin
  new.offered_at := clock_timestamp();
  new.expires_at := greatest(new.expires_at, new.offered_at + interval '60 seconds');
  new.pushed_handoffs := -1;
  return new;
end;
$$;
revoke all on function private.start_quick_offer() from public, anon, authenticated;
drop trigger if exists start_quick_offer on public.plan_call_requests;
create trigger start_quick_offer before insert on public.plan_call_requests
  for each row when (new.quick) execute function private.start_quick_offer();

-- Treat a change to free opt-in as a price change for a quick quote already on screen.
create or replace function private.version_quick_consultation_price()
returns trigger
language plpgsql set search_path = ''
as $$
begin
  new.consultation_fee_version := greatest(new.consultation_fee_version, old.consultation_fee_version + 1);
  return new;
end;
$$;
revoke all on function private.version_quick_consultation_price() from public, anon, authenticated;
drop trigger if exists version_quick_consultation_price on public.pharmacist_profiles;
create trigger version_quick_consultation_price before update of accepts_free_sessions on public.pharmacist_profiles
  for each row when (old.accepts_free_sessions is distinct from new.accepts_free_sessions)
  execute function private.version_quick_consultation_price();

-- A recently missed or declined offer is ineligible for the same patient during the existing retry interval.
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
   cross join lateral (select p.consultation_fee_vnd = 0 or p.accepts_free_sessions as free) f
   where p.user_id <> p_patient
     and private.plan_pharmacist_ok(p.user_id, true)
     and (p_request is null or not exists (
           select 1 from public.plan_call_request_rejections j
            where j.request_id = p_request and j.pharmacist_id = p.user_id))
     and (p_mode is distinct from 'FREE' or f.free)
     and (p_max_fee is null or (not f.free and p.consultation_fee_vnd <= p_max_fee))
     and not exists (
           select 1 from public.plan_call_request_rejections j
           join public.plan_call_requests q on q.id = j.request_id
          where q.patient_id = p_patient and q.quick and j.pharmacist_id = p.user_id
            and j.created_at > now() - interval '10 minutes')
     and not exists (
           select 1 from public.consultation_sessions s
            where s.pharmacist_id = p.user_id and s.status = 'ACTIVE'
              and s.order_id is null and s.prescription_purchase_id is null)
   order by
     f.free desc,
     case when f.free then 0 else p.consultation_fee_vnd end,
     coalesce(u.rating_avg, 0) desc,
     (select coalesce(s.ended_at, s.accepted_at)
        from public.consultation_sessions s
       where s.pharmacist_id = p.user_id and s.status = 'COMPLETED'
         and s.order_id is null and s.prescription_purchase_id is null
       order by coalesce(s.ended_at, s.accepted_at) desc nulls last limit 1) asc nulls first,
     random()
$$;

create or replace function private.plan_request_dto(r public.plan_call_requests, p_now timestamptz)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('id', r.id, 'status', private.plan_request_status(r, p_now),
    'createdAt', r.created_at, 'expiresAt', r.expires_at, 'sessionId', r.session_id,
    'remainingSeconds', greatest(0, floor(extract(epoch from (least(r.expires_at, private.quick_offer_deadline(r)) - p_now))))::integer,
    'waitedSeconds', greatest(0, floor(extract(epoch from (coalesce(r.closed_at, p_now) - r.created_at))))::integer,
    'closeReason', r.close_reason, 'pharmacistId', r.pharmacist_id,
    'topic', r.topic, 'requestNote', r.request_note,
    'autoVoice', r.auto_voice, 'free', r.consultation_mode = 'FREE' or
      (r.quick and r.consultation_mode = 'PLAN' and private.free_pharmacist_ok(r.pharmacist_id)),
    'paid', exists (select 1 from public.payments p where p.plan_request_id = r.id),
    'quick', r.quick, 'handoffs', r.handoffs,
    'offerExpiresAt', private.quick_offer_deadline(r), 'serverNow', p_now);
$$;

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
  p_now := clock_timestamp();
  if r.id is null or not r.quick or private.plan_request_status(r, p_now) <> 'OPEN' then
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

create or replace function public.plan_call_detail(p_actor uuid, p_request uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_now timestamptz;
  r     public.plan_call_requests%rowtype;
begin
  select * into r from public.plan_call_requests where id = p_request and patient_id = p_actor for update;
  if not found then
    raise exception 'not found: request';
  end if;
  v_now := clock_timestamp();
  if r.quick and private.plan_request_status(r, v_now) = 'OPEN'
     and private.quick_offer_deadline(r) <= v_now then
    perform private.quick_handoff(r.id, v_now);
    select * into r from public.plan_call_requests where id = p_request;
  end if;
  -- Bệnh nhân còn đang chờ (app còn hỏi): giữ yêu cầu sống thêm 60 giây.
  if private.plan_request_status(r, v_now) = 'OPEN' then
    update public.plan_call_requests set expires_at = v_now + interval '60 seconds'
     where id = r.id and status = 'OPEN' returning * into r;
  end if;
  return private.plan_request_dto(r, v_now)
    || jsonb_build_object('offerPushPending', r.pushed_handoffs < r.handoffs);
end;
$$;

create or replace function public.plan_call_reject(p_actor uuid, p_request uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.plan_call_requests%rowtype;
begin
  if not private.plan_pharmacist_ok(p_actor, false) then
    raise exception 'forbidden: approved non-suspended pharmacist required';
  end if;
  select * into r from public.plan_call_requests where id = p_request and patient_id <> p_actor for update;
  if not found or (r.pharmacist_id is not null and r.pharmacist_id <> p_actor) then
    raise exception 'not found: request';
  end if;
  if private.plan_request_status(r, clock_timestamp()) <> 'OPEN' then
    return jsonb_build_object('id', p_request, 'rejected', false);
  end if;
  if r.quick then
    perform private.quick_handoff(r.id, clock_timestamp());
    return jsonb_build_object('id', p_request, 'rejected', true);
  end if;
  insert into public.plan_call_request_rejections (request_id, pharmacist_id) values (p_request, p_actor)
  on conflict do nothing;
  update public.plan_call_requests set status = 'CANCELLED', closed_at = now(), close_reason = 'REJECTED'
   where id = r.id and pharmacist_id = p_actor and status = 'OPEN';
  return jsonb_build_object('id', p_request, 'rejected', true);
end;
$$;

create or replace function public.plan_call_accept(p_actor uuid, p_request uuid)
returns jsonb language plpgsql security definer set search_path = '' as $function$
declare
  v_now     timestamptz;
  r         public.plan_call_requests%rowtype;
  v_session uuid;
  v_quota   jsonb;
  v_pay     public.payments%rowtype;
  v_mode    text;
begin
  if not private.plan_pharmacist_ok(p_actor, false) then
    raise exception 'forbidden: approved non-suspended pharmacist required';
  end if;
  -- Khoá hàng yêu cầu: dược sĩ thứ hai chờ ở đây, rồi đọc bản mới nhất (đã ACCEPTED) → 409 "already taken".
  select * into r from public.plan_call_requests where id = p_request for update;
  if not found then
    raise exception 'not found: request';
  end if;
  v_now := clock_timestamp();
  if r.status = 'ACCEPTED' then
    raise exception 'conflict: already taken';
  end if;
  if private.plan_request_status(r, v_now) <> 'OPEN'
     or private.quick_offer_deadline(r) <= v_now then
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
  if (r.quick and r.consultation_mode = 'FREE' or r.free and r.pharmacist_id is null)
     and not private.free_pharmacist_ok(p_actor) then
    raise exception 'conflict: request no longer available';
  end if;
  v_mode := r.consultation_mode;
  if r.quick and v_mode = 'PLAN' and private.free_pharmacist_ok(p_actor) then
    v_mode := 'FREE';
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
  elsif v_mode = 'FREE' then
    insert into public.consultation_sessions
      (patient_id, pharmacist_id, status, created_at, accepted_at, topic, request_note, consultation_mode, auto_voice, free)
    values (r.patient_id, p_actor, 'ACTIVE', v_now, v_now, r.topic, r.request_note, 'FREE', r.auto_voice, true) -- 135
    returning id into v_session;
  else
    begin
      insert into public.consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at, topic, request_note)
      values (r.patient_id, p_actor, 'ACTIVE', v_now, v_now, r.topic, r.request_note) returning id into v_session;
      v_quota := public.quota_reserve(r.patient_id, v_session, 1::smallint);
      if v_mode = 'PLAN' then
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
         closed_at = v_now, close_reason = 'ACCEPTED', consultation_mode = v_mode
   where id = r.id and status = 'OPEN' returning * into r;
  if not found then
    raise exception 'conflict: already taken';
  end if;
  return jsonb_build_object('accepted', true, 'sessionId', v_session, 'request', private.plan_request_dto(r, v_now),
    'source', coalesce(v_quota ->> 'source', r.consultation_mode, 'PAID'), 'callMinutes', v_quota -> 'callMinutes',
    'patientTokens', private.user_push_tokens(r.patient_id));
end;
$function$;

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
               and (not r.quick or private.quick_offer_deadline(r) > v_now)
               and (r.pharmacist_id is null or r.pharmacist_id = p_actor)
               and (not r.free or r.pharmacist_id is not null or v_free) -- 135
               and not exists (select 1 from public.plan_call_request_rejections j
                                where j.request_id = r.id and j.pharmacist_id = p_actor)
             order by r.created_at, r.id
             limit least(greatest(coalesce(p_limit, 50), 1), 100)) r
      join public.users u on u.id = r.patient_id), '[]'::jsonb));
end;
$function$;

create or replace function private.paid_quick_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.plan_request_id is not null and old.plan_request_id is null
     and new.request->>'quick' = 'true' then
    update public.plan_call_requests
       set quick = true, offered_at = clock_timestamp(), max_fee_vnd = new.list_price_vnd, pushed_handoffs = -1,
           expires_at = greatest(expires_at, clock_timestamp() + interval '60 seconds')
     where id = new.plan_request_id;
  end if;
  return null;
end;
$$;

-- Keep the installed payment confirmation logic for every other checkout type.
do $migration$
declare
  definition text := pg_get_functiondef('private.confirm_payment_core(text,numeric,text)'::regprocedure);
  original text := $original$
    elsif not exists (select 1 from public.pharmacist_profiles p
                       where p.on_duty is true and p.user_id <> v_pay.patient_id
                         and (v_pay.pharmacist_id is null or p.user_id = v_pay.pharmacist_id)
                         and private.plan_pharmacist_ok(p.user_id, true)) then
      v_reason := 'PHARMACIST_UNAVAILABLE';
    else
      insert into public.plan_call_requests (patient_id, pharmacist_id, created_at, expires_at, topic, request_note)
      values (v_pay.patient_id, v_pay.pharmacist_id, v_now, v_now + interval '5 minutes', v_pay.request->>'topic', v_pay.request->>'requestNote')
      returning id into v_req;
      update public.payments set plan_request_id = v_req, updated_at = now() where id = v_pay.id;
      v_out := v_out || jsonb_build_object('planRequestId', v_req,
        'pharmacistTokens', coalesce((select jsonb_agg(distinct t)
            from public.pharmacist_profiles p
            cross join lateral jsonb_array_elements_text(private.user_push_tokens(p.user_id)) t
           where p.on_duty is true and p.user_id <> v_pay.patient_id and (v_pay.pharmacist_id is null or p.user_id = v_pay.pharmacist_id)
             and private.plan_pharmacist_ok(p.user_id, true)),
          '[]'::jsonb));
$original$;
  replacement text := $replacement$
    else
      select c.pharmacist_id into v_quick_pharmacist
        from private.quick_candidates(v_pay.patient_id, null, v_pay.list_price_vnd, null) c limit 1;
      if v_quick_pharmacist is null then
        v_reason := 'PHARMACIST_UNAVAILABLE';
      else
        insert into public.plan_call_requests (patient_id, pharmacist_id, created_at, expires_at, topic, request_note)
        values (v_pay.patient_id, v_quick_pharmacist, v_now, v_now + interval '60 seconds',
                v_pay.request->>'topic', v_pay.request->>'requestNote')
        returning id into v_req;
        update public.payments set plan_request_id = v_req, updated_at = now() where id = v_pay.id;
        v_out := v_out || jsonb_build_object('planRequestId', v_req, 'quickOffer', true,
          'pharmacistId', v_quick_pharmacist, 'pharmacistTokens', private.user_push_tokens(v_quick_pharmacist));
      end if;
$replacement$;
begin
  if strpos(definition, replacement) > 0 then
    return;
  end if;
  if strpos(definition, original) = 0 or strpos(definition, '  v_req    uuid;') = 0 then
    raise exception 'Unexpected paid quick-match block in confirm_payment_core';
  end if;
  execute replace(replace(definition, original, replacement),
    '  v_req    uuid;', E'  v_req    uuid;\n  v_quick_pharmacist uuid;');
end;
$migration$;

-- A single row update claims each offer even when polling, declining and the worker overlap.
create or replace function public.claim_quick_offer_push(p_request uuid)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.plan_call_requests%rowtype;
begin
  update public.plan_call_requests q set pushed_handoffs = q.handoffs
   where q.id = p_request and q.quick and q.status = 'OPEN' and q.pharmacist_id is not null
     and q.pushed_handoffs < q.handoffs
     and least(q.expires_at, private.quick_offer_deadline(q)) > clock_timestamp()
   returning q.* into r;
  if not found then
    return jsonb_build_object('pharmacistTokens', '[]'::jsonb);
  end if;
  return jsonb_build_object('requestId', r.id,
    'offerExpiresAt', private.quick_offer_deadline(r),
    'pharmacistTokens', private.user_push_tokens(r.pharmacist_id));
end;
$$;

-- Run independently of patient polling. Also recover handoffs committed before their push was claimed.
create or replace function public.process_quick_offers()
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_now timestamptz := clock_timestamp();
  v_id uuid;
  v_push jsonb;
  v_pushes jsonb := '[]'::jsonb;
begin
  for v_id in
    select q.id from public.plan_call_requests q
     where q.quick and q.status = 'OPEN' and q.expires_at > v_now
       and (q.offered_at <= v_now - interval '30 seconds' or q.pushed_handoffs < q.handoffs)
     order by q.offered_at, q.id
     limit 50 for update skip locked
  loop
    if exists (select 1 from public.plan_call_requests q where q.id = v_id
               and private.quick_offer_deadline(q) <= clock_timestamp()) then
      perform private.quick_handoff(v_id, v_now);
    end if;
    v_push := public.claim_quick_offer_push(v_id);
    if v_push ? 'requestId' then
      v_pushes := v_pushes || jsonb_build_array(v_push);
    end if;
  end loop;
  return v_pushes;
end;
$$;
revoke all on function public.process_quick_offers() from public, anon, authenticated;
grant execute on function public.process_quick_offers() to service_role;

notify pgrst, 'reload schema';
commit;
