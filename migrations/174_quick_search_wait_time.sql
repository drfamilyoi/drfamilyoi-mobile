-- Keep the customer-facing wait across a free-to-paid Quick Search continuation.
-- created_at still controls queue ordering and offered_at still controls the response window.
begin;

alter table public.plan_call_requests add column if not exists search_started_at timestamptz;

create or replace function private.quick_search_continuation_start(p_actor uuid, p_previous uuid)
returns timestamptz
language plpgsql stable set search_path = ''
as $$
declare
  started timestamptz;
begin
  select coalesce(r.search_started_at, r.created_at) into started
    from public.plan_call_requests r
   where r.id = p_previous and r.patient_id = p_actor and r.quick
     and r.consultation_mode = 'FREE' and r.status = 'EXPIRED'
     and r.close_reason = 'NO_PHARMACIST' and r.session_id is null;
  if not found then
    raise exception 'invalid: unknown or ineligible free quick search';
  end if;
  return started;
end;
$$;
revoke all on function private.quick_search_continuation_start(uuid, uuid) from public, anon, authenticated;

create or replace function public.consultation_paid_fallback_quote(p_actor uuid, p_previous uuid)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  candidate uuid;
begin
  perform private.quick_search_continuation_start(p_actor, p_previous);
  select pharmacist_id into candidate
    from private.quick_candidates(p_actor, 'PAID', null, p_previous) limit 1;
  if candidate is null then
    return jsonb_build_object('code', 4004, 'httpStatus', 409, 'message', 'pharmacist unavailable');
  end if;
  return public.consultation_price_quote(p_actor, candidate);
end;
$$;
revoke all on function public.consultation_paid_fallback_quote(uuid, uuid) from public, anon, authenticated;
grant execute on function public.consultation_paid_fallback_quote(uuid, uuid) to service_role;

create or replace function private.copy_quick_search_rejections(p_previous uuid, p_request uuid)
returns void
language sql set search_path = ''
as $$
  insert into public.plan_call_request_rejections (request_id, pharmacist_id)
  select p_request, pharmacist_id from public.plan_call_request_rejections where request_id = p_previous
  on conflict do nothing;
$$;
revoke all on function private.copy_quick_search_rejections(uuid, uuid) from public, anon, authenticated;

create or replace function public.continue_quoted_plan_call(p_actor uuid, p_pharmacist uuid,
  p_version bigint, p_auto_voice boolean, p_topic text, p_note text, p_attachments uuid[], p_previous uuid)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  started timestamptz := private.quick_search_continuation_start(p_actor, p_previous);
  result jsonb;
  request public.plan_call_requests%rowtype;
begin
  if exists (select 1 from public.plan_call_request_rejections
              where request_id = p_previous and pharmacist_id = p_pharmacist) then
    raise exception 'conflict: pharmacist already passed on this quick search';
  end if;
  result := public.quoted_plan_call_create(
    p_actor, p_pharmacist, p_version, p_auto_voice, p_topic, p_note, p_attachments, true);
  if result->>'existing' = 'false' then
    update public.plan_call_requests r set search_started_at = started
     where r.id = (result->>'id')::uuid and r.patient_id = p_actor
    returning r.* into request;
    perform private.copy_quick_search_rejections(p_previous, request.id);
    result := result || jsonb_build_object(
      'waitedSeconds', private.plan_request_dto(request, now())->'waitedSeconds');
  end if;
  return result;
end;
$$;
revoke all on function public.continue_quoted_plan_call(uuid, uuid, bigint, boolean, text, text, uuid[], uuid)
  from public, anon, authenticated;
grant execute on function public.continue_quoted_plan_call(uuid, uuid, bigint, boolean, text, text, uuid[], uuid)
  to service_role;

create or replace function public.continue_quoted_consultation_payment(p_actor uuid, p_pharmacist uuid,
  p_version bigint, p_topic text, p_note text, p_gateway text, p_test_divisor integer,
  p_auto_voice boolean, p_attempt uuid, p_previous uuid)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  started timestamptz := private.quick_search_continuation_start(p_actor, p_previous);
  result jsonb;
begin
  result := public.create_quoted_consultation_payment(
    p_actor, p_pharmacist, p_version, p_topic, p_note, null, p_gateway, p_test_divisor, p_auto_voice, p_attempt, true);
  if result->>'code' = '0' then
    update public.payments p set request = p.request || jsonb_build_object(
        'previousQuickSearchId', p_previous, 'quickSearchStartedAt', started)
     where p.id = (result #>> '{data,paymentId}')::uuid and p.patient_id = p_actor
       and p.request->>'quick' = 'true'
       and ((p.status = 'PENDING' and p.plan_request_id is null and p.request->>'previousQuickSearchId' is null)
            or p.request->>'previousQuickSearchId' = p_previous::text);
    if not found then
      return jsonb_build_object('code', 4001, 'httpStatus', 400, 'message', 'checkout attempt already used');
    end if;
  end if;
  return result;
end;
$$;
revoke all on function public.continue_quoted_consultation_payment(uuid, uuid, bigint, text, text, text, integer, boolean, uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.continue_quoted_consultation_payment(uuid, uuid, bigint, text, text, text, integer, boolean, uuid, uuid)
  to service_role;

create or replace function private.paid_quick_request()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.plan_request_id is not null and old.plan_request_id is null
     and new.request->>'quick' = 'true' then
    update public.plan_call_requests
       set quick = true, offered_at = clock_timestamp(), max_fee_vnd = new.list_price_vnd, pushed_handoffs = -1,
           expires_at = greatest(expires_at, clock_timestamp() + interval '60 seconds'),
           search_started_at = (new.request->>'quickSearchStartedAt')::timestamptz
     where id = new.plan_request_id;
    perform private.copy_quick_search_rejections(
      (new.request->>'previousQuickSearchId')::uuid, new.plan_request_id);
  end if;
  return null;
end;
$$;

-- Extend the existing paid capture candidate check without changing the other payment paths.
do $migration$
declare
  definition text := pg_get_functiondef('private.confirm_payment_core(text,numeric,text)'::regprocedure);
  old_selection constant text :=
    'private.quick_candidates(v_pay.patient_id, null, v_pay.list_price_vnd, null)';
  new_selection constant text :=
    'private.quick_candidates(v_pay.patient_id, null, v_pay.list_price_vnd, (v_pay.request->>''previousQuickSearchId'')::uuid)';
begin
  if strpos(definition, new_selection) > 0 then
    return;
  end if;
  if strpos(definition, old_selection) = 0 then
    raise exception 'Unexpected paid Quick Search candidate selection in confirm_payment_core';
  end if;
  execute replace(definition, old_selection, new_selection);
end;
$migration$;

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
    from private.quick_candidates(r.patient_id, case when r.search_started_at is not null then 'PAID' else r.consultation_mode end,
                                  r.max_fee_vnd, r.id) c limit 1;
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
    'waitedSeconds', greatest(0, floor(extract(epoch from (coalesce(r.closed_at, p_now) - coalesce(r.search_started_at, r.created_at)))))::integer,
    'closeReason', r.close_reason, 'pharmacistId', r.pharmacist_id,
    'topic', r.topic, 'requestNote', r.request_note,
    'autoVoice', r.auto_voice, 'free', r.consultation_mode = 'FREE' or
      (r.quick and r.consultation_mode = 'PLAN' and private.free_pharmacist_ok(r.pharmacist_id)),
    'paid', exists (select 1 from public.payments p where p.plan_request_id = r.id),
    'canTryPaidFallback', r.quick and (r.consultation_mode is not distinct from 'FREE') and r.search_started_at is null,
    'quick', r.quick, 'handoffs', r.handoffs,
    'offerExpiresAt', private.quick_offer_deadline(r), 'serverNow', p_now);
$$;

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
             'waitingSeconds', greatest(0, floor(extract(epoch from (v_now - coalesce(r.search_started_at, r.created_at)))))::integer)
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

notify pgrst, 'reload schema';
commit;
