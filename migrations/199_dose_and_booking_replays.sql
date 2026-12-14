-- Apply after 189 and 195. Both functions keep their signatures and grants.
-- Booking answers and withdrawals now require the displayed proposalId.
begin;

-- Serialize decisions for every dose of the same plan. Remember the actual stock
-- debited, since a dose can exceed remaining stock or the dosage can change later.
-- p_action_at null = an online tap: the server clock orders it, so devices with skewed clocks
-- cannot hide each other's actions. Only replays from the offline queue send their device time.
-- An action that changes nothing returns applied = false with a reason, never a silent null.
create or replace function public.record_medication_dose(
  p_log uuid, p_schedule uuid, p_date date, p_time time,
  p_action text, p_quantity numeric, p_action_at timestamptz
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_plan public.medication_plans%rowtype;
  v_log public.medication_logs%rowtype;
  v_schedule uuid := p_schedule;
  v_date date := p_date;
  v_time time := p_time;
  v_current_time time;
  v_delta numeric := 0;
  v_stock numeric;
  v_at timestamptz;
  v_previous_at timestamptz;
  v_unavailable constant jsonb := '{"applied": false, "reason": "UNAVAILABLE"}';
begin
  if p_action is null or p_action not in ('TAKEN', 'SKIPPED', 'PENDING')
     or p_quantity is null or p_quantity <= 0
     or p_quantity > 100000 then
    raise exception 'invalid medication dose action' using errcode = '22023';
  end if;
  if p_log is not null then
    select l.schedule_id, l.scheduled_date, l.scheduled_time
      into v_schedule, v_date, v_time from public.medication_logs l where l.id = p_log;
    if not found then return v_unavailable; end if;
  end if;
  if v_schedule is null or v_date is null or v_time is null then return v_unavailable; end if;

  select p.* into v_plan
    from public.medication_plans p join public.medication_schedules s on s.plan_id = p.id
   where s.id = v_schedule and auth.uid() is not null and private.can_edit_patient(p.patient_id)
   for update of p;
  if not found then return v_unavailable; end if;

  if p_log is not null then
    select * into v_log from public.medication_logs where id = p_log for update;
    if not found then return v_unavailable; end if;
    v_schedule := v_log.schedule_id;
    v_date := v_log.scheduled_date;
    v_time := v_log.scheduled_time;
  else
    -- Alarms and queued actions may have only (schedule, date, time). An edit
    -- moves today's log in place. Never recreate it under the old time, or
    -- guess which of several transferred historical logs the caller meant.
    select s.reminder_time into v_current_time from public.medication_schedules s
     where s.id = v_schedule and s.plan_id = v_plan.id for share;
    if not found then return v_unavailable; end if;
    if v_time is distinct from v_current_time then
      return jsonb_build_object('applied', false, 'reason', 'STALE');
    end if;
    insert into public.medication_logs (schedule_id, scheduled_date, scheduled_time, status)
    values (v_schedule, v_date, v_time, 'PENDING')
    on conflict (schedule_id, scheduled_date, scheduled_time) do nothing;
    select * into v_log from public.medication_logs
     where schedule_id = v_schedule and scheduled_date = v_date and scheduled_time = v_time for update;
  end if;
  -- Two live taps may fall on the same clock tick. The lock orders them.
  -- A replay with the same timestamp as the stored action is still stale.
  v_at := coalesce(p_action_at, clock_timestamp());
  v_previous_at := coalesce(v_log.dose_action_at, v_log.taken_at);
  if v_at < v_previous_at or p_action_at = v_previous_at
     or (p_action = 'PENDING' and v_log.status <> 'TAKEN' and v_log.status <> 'PENDING') then
    return jsonb_build_object('applied', false, 'reason', 'STALE', 'status', v_log.status);
  end if;

  if p_action = 'TAKEN' and v_log.status is distinct from 'TAKEN' then
    v_delta := least(greatest(coalesce(v_plan.stock_quantity, 0), 0), p_quantity);
  elsif p_action <> 'TAKEN' and v_log.status = 'TAKEN' then
    -- Records made by older app versions only have the dose quantity to go on.
    v_delta := -coalesce(v_log.stock_debited, p_quantity);
  end if;
  v_stock := coalesce(v_plan.stock_quantity, 0) - v_delta;
  if v_delta <> 0 then
    update public.medication_plans set stock_quantity = v_stock where id = v_plan.id;
  end if;
  update public.medication_logs
     set status = p_action, dose_action_at = v_at,
         taken_at = case when p_action = 'TAKEN' then
           case when v_log.status = 'TAKEN' then v_log.taken_at else v_at end end,
         stock_debited = case when p_action = 'TAKEN' then
           case when v_log.status = 'TAKEN' then v_log.stock_debited else v_delta end end
   where id = v_log.id;
  return jsonb_build_object('applied', true, 'planId', v_plan.id, 'stock', v_stock, 'stockChanged', v_delta <> 0);
end;
$$;

create or replace function public.consultation_booking_change(p_operation text, p_actor uuid,
  p_arguments jsonb default '{}'::jsonb)
returns jsonb
language plpgsql security definer set search_path = '' as $fn$
declare
  v_now    timestamptz := clock_timestamp();
  v_b      public.consultation_bookings;
  v_p      public.consultation_booking_proposals;
  v_to     uuid;
  v_type   text;
  v_when   timestamptz;
  v_reason text := nullif(btrim(p_arguments->>'reason'), '');
  v_start  timestamptz;
  v_end    timestamptz;
  v_accept boolean;
begin
  if p_operation is null or p_operation not in ('cancel', 'reschedule', 'answer', 'withdraw') then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','unsupported operation');
  end if;
  if not exists (select 1 from public.users u where u.id = p_actor and u.deleted_at is null) then
    return jsonb_build_object('code',4007,'httpStatus',403,'message','account unavailable');
  end if;
  -- 133 xác nhận/từ chối khoá hồ sơ trước lịch. Đổi giờ dùng cùng thứ tự để tránh deadlock.
  if p_operation = 'reschedule' or (p_operation = 'answer' and p_arguments->'accept' = 'true'::jsonb) then
    perform 1 from public.pharmacist_profiles p
      join public.consultation_bookings b on b.pharmacist_id = p.user_id
     where b.id = (p_arguments->>'id')::uuid and p_actor in (b.patient_id, b.pharmacist_id)
       for no key update of p;
  end if;
  -- Khoá lịch: huỷ, đổi giờ và "Vào phiên" (068 join cũng FOR UPDATE) không bao giờ chen nhau.
  select * into v_b from public.consultation_bookings
   where id = (p_arguments->>'id')::uuid and p_actor in (patient_id, pharmacist_id)
     for update;
  if not found then
    return jsonb_build_object('code',4005,'httpStatus',404,'message','booking not found');
  end if;
  v_now := clock_timestamp();
  v_to := case when p_actor = v_b.pharmacist_id then v_b.patient_id else v_b.pharmacist_id end;
  if v_b.status = 'REQUESTED' and v_b.expires_at <= v_now then
    update public.consultation_bookings set status = 'EXPIRED' where id = v_b.id returning * into v_b;
  end if;
  update public.consultation_booking_proposals set status = 'EXPIRED', decided_at = v_now
   where booking_id = v_b.id and status = 'OPEN' and expires_at <= v_now;

  -- Compare with the displayed proposal while holding the booking lock.
  -- Keep the most recent decision for idempotent retries until a new proposal exists.
  if p_operation in ('answer', 'withdraw') then
    select * into v_p from public.consultation_booking_proposals
     where booking_id = v_b.id order by (status = 'OPEN') desc, created_at desc, id desc limit 1 for update;
    if not found or v_p.id::text is distinct from (p_arguments->>'proposalId') then
      return private.booking_change_reply(v_b, p_actor, v_now, null, 4107, 409, 'proposal changed');
    end if;
  end if;

  if p_operation = 'cancel' then
    if v_b.status = 'CANCELLED' and v_b.cancelled_by = p_actor then
      return private.booking_change_reply(v_b, p_actor, v_now);
    end if;
    if v_b.status not in ('REQUESTED', 'CONFIRMED') or v_b.session_id is not null or v_now >= v_b.starts_at
       or (p_actor = v_b.pharmacist_id and v_b.status <> 'CONFIRMED') then
      return private.booking_change_reply(v_b, p_actor, v_now, null, 4105, 409, 'booking cannot be cancelled now');
    end if;
    if char_length(v_reason) > 500 then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','reason too long');
    end if;
    if p_actor = v_b.pharmacist_id and v_reason is null then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','reason required');
    end if;
    update public.consultation_bookings
       set status = 'CANCELLED', cancelled_by = p_actor, cancelled_at = v_now,
           decided_at = coalesce(decided_at, v_now), reject_reason = v_reason
     where id = v_b.id returning * into v_b;
    v_type := 'BOOKING_CANCELLED';
    v_when := v_b.starts_at;

  elsif p_operation = 'reschedule' then
    v_start := (p_arguments->>'startsAt')::timestamptz;
    if v_start is null then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid startsAt');
    end if;
    if v_start = v_b.starts_at and v_b.status in ('REQUESTED', 'CONFIRMED') then
      return private.booking_change_reply(v_b, p_actor, v_now); -- bấm lặp của một lần dời, hoặc không có gì đổi
    end if;
    if v_b.status not in ('REQUESTED', 'CONFIRMED') or v_b.session_id is not null
       or v_now >= v_b.starts_at - interval '5 minutes' then
      return private.booking_change_reply(v_b, p_actor, v_now, null, 4105, 409, 'booking cannot be changed now');
    end if;
    select * into v_p from public.consultation_booking_proposals where booking_id = v_b.id and status = 'OPEN';
    if found then
      if v_p.proposed_by = p_actor and v_p.starts_at = v_start then
        return private.booking_change_reply(v_b, p_actor, v_now);
      end if;
      return private.booking_change_reply(v_b, p_actor, v_now, null, 4106, 409, 'a change is already pending');
    end if;
    update public.consultation_booking_proposals set status = 'EXPIRED', decided_at = v_now
     where pharmacist_id = v_b.pharmacist_id and status = 'OPEN' and expires_at <= v_now;
    select f.ends_at into v_end from dfoi_consultation.booking_free_slots(v_b.pharmacist_id, v_now) f
     where f.starts_at = v_start;
    if v_end is null then
      if exists (select 1 from public.consultation_bookings x
                  where x.pharmacist_id = v_b.pharmacist_id and x.id <> v_b.id
                    and x.status in ('REQUESTED','CONFIRMED') and tstzrange(x.starts_at, x.ends_at) @> v_start)
         or exists (select 1 from public.consultation_slot_holds h
                     where h.pharmacist_id = v_b.pharmacist_id and h.released_at is null and h.expires_at > v_now
                       and tstzrange(h.starts_at, h.ends_at) @> v_start)
         or exists (select 1 from public.consultation_booking_proposals x
                     where x.pharmacist_id = v_b.pharmacist_id and x.status = 'OPEN'
                       and tstzrange(x.starts_at, x.ends_at) @> v_start) then
        return private.booking_change_reply(v_b, p_actor, v_now, null, 4101, 409, 'slot taken');
      end if;
      return jsonb_build_object('code',4001,'httpStatus',400,'message','not a bookable slot');
    end if;
    if p_actor = v_b.patient_id and v_b.status = 'REQUESTED' then
      -- D5: dược sĩ chưa nhận gì — dời thẳng, hạn trả lời mới.
      begin
        update public.consultation_bookings
           set starts_at = v_start, ends_at = v_end,
               expires_at = least(v_now + interval '24 hours', v_start - interval '1 hour')
         where id = v_b.id returning * into v_b;
      exception when exclusion_violation then
        return private.booking_change_reply(v_b, p_actor, v_now, null, 4101, 409, 'slot taken');
      end;
      v_type := 'BOOKING_REQUESTED';
    else
      begin
        insert into public.consultation_booking_proposals
          (booking_id, pharmacist_id, proposed_by, starts_at, ends_at, expires_at, created_at)
        values (v_b.id, v_b.pharmacist_id, p_actor, v_start, v_end,
                least(v_now + interval '24 hours', v_b.starts_at - interval '5 minutes', v_start - interval '1 hour',
                      case when v_b.status = 'REQUESTED' then v_b.expires_at end), v_now)
        returning * into v_p;
      exception
        when exclusion_violation then
          return private.booking_change_reply(v_b, p_actor, v_now, null, 4101, 409, 'slot taken');
        when unique_violation then
          return private.booking_change_reply(v_b, p_actor, v_now, null, 4106, 409, 'a change is already pending');
      end;
      v_type := 'BOOKING_CHANGE_PROPOSED';
    end if;
    v_when := v_start;

  elsif p_operation = 'answer' then
    if jsonb_typeof(p_arguments->'accept') is distinct from 'boolean' then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','accept required');
    end if;
    v_accept := (p_arguments->>'accept')::boolean;
    if v_p.decided_by = p_actor
       and v_p.status = (case when v_accept then 'ACCEPTED' else 'DECLINED' end) then
      return private.booking_change_reply(v_b, p_actor, v_now);
    end if;
    if v_p.status <> 'OPEN' then
      return private.booking_change_reply(v_b, p_actor, v_now, null, 4107, 409, 'no pending change');
    end if;
    if v_p.proposed_by = p_actor then
      return jsonb_build_object('code',4001,'httpStatus',400,'message','cannot answer your own proposal');
    end if;
    if not v_accept then
      update public.consultation_booking_proposals
         set status = 'DECLINED', decided_at = v_now, decided_by = p_actor where id = v_p.id;
      v_type := 'BOOKING_CHANGE_DECLINED';
      v_when := v_b.starts_at;
    else
      if v_now >= v_b.starts_at - interval '5 minutes' then
        return private.booking_change_reply(v_b, p_actor, v_now, null, 4105, 409, 'booking cannot be changed now');
      end if;
      if not exists (select 1 from public.pharmacist_profiles p
                       join public.users u on u.id = p.user_id
                       join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
                      where p.user_id = v_b.pharmacist_id and u.role = 'PHARMACIST' and u.deleted_at is null
                        and a.status = 'APPROVED' and not p.suspended) then
        return jsonb_build_object('code',4009,'httpStatus',403,'message','pharmacist unavailable');
      end if;
      -- Recheck that the proposed time is still inside a working period.
      if not exists (
        select 1 from public.availability_periods w
        join public.pharmacist_profiles p on p.user_id = w.user_id
        where w.user_id = v_b.pharmacist_id
          and w.weekday = extract(isodow from v_p.starts_at at time zone 'Asia/Ho_Chi_Minh')
          and (v_p.starts_at at time zone 'Asia/Ho_Chi_Minh')::date =
              (v_p.ends_at at time zone 'Asia/Ho_Chi_Minh')::date
          and w.starts_at <= (v_p.starts_at at time zone 'Asia/Ho_Chi_Minh')::time
          and w.ends_at >= (v_p.ends_at at time zone 'Asia/Ho_Chi_Minh')::time
          and v_p.ends_at - v_p.starts_at = make_interval(mins => p.booking_slot_minutes)
          and mod(extract(epoch from ((v_p.starts_at at time zone 'Asia/Ho_Chi_Minh')::time - w.starts_at))::bigint,
                  nullif(p.booking_slot_minutes * 60, 0)) = 0
      ) then
        update public.consultation_booking_proposals set status = 'EXPIRED', decided_at = v_now where id = v_p.id;
        perform public.record_notification(v_p.proposed_by, 'BOOKING_CHANGE_DECLINED', 'Đề nghị đổi lịch đã hết hiệu lực',
          'Giờ làm việc đã thay đổi. Lịch hẹn vẫn giữ giờ cũ.',
          jsonb_build_object('type','BOOKING_CHANGE_DECLINED','bookingId',v_b.id,
            'role',case when v_p.proposed_by = v_b.pharmacist_id then 'PHARMACIST' else 'PATIENT' end), null);
        return private.booking_change_reply(v_b, p_actor, v_now, null, 4101, 409, 'slot taken');
      end if;
      -- Một checkout chen vào cùng khung (đua với lúc đề nghị): giữ giờ cũ, nhả đề nghị.
      if exists (select 1 from public.consultation_slot_holds h
                  where h.pharmacist_id = v_b.pharmacist_id and h.released_at is null and h.expires_at > v_now
                    and tstzrange(h.starts_at, h.ends_at) && tstzrange(v_p.starts_at, v_p.ends_at)) then
        update public.consultation_booking_proposals set status = 'EXPIRED', decided_at = v_now where id = v_p.id;
        return private.booking_change_reply(v_b, p_actor, v_now, null, 4101, 409, 'slot taken');
      end if;
      begin
        update public.consultation_booking_proposals
           set status = 'ACCEPTED', decided_at = v_now, decided_by = p_actor where id = v_p.id;
        update public.consultation_bookings
           set starts_at = v_p.starts_at, ends_at = v_p.ends_at, status = 'CONFIRMED',
               decided_at = case when status = 'REQUESTED' then v_now else decided_at end
         where id = v_b.id returning * into v_b;
      exception when exclusion_violation then
        -- Lịch khác đã lấy khung: khối con huỷ cả hai câu, lịch cũ dùng được như trước.
        update public.consultation_booking_proposals set status = 'EXPIRED', decided_at = v_now where id = v_p.id;
        return private.booking_change_reply(v_b, p_actor, v_now, null, 4101, 409, 'slot taken');
      end;
      v_type := 'BOOKING_CHANGE_ACCEPTED';
      v_when := v_b.starts_at;
    end if;

  else -- withdraw: người đề nghị rút; bên kia không còn việc gì phải làm nên không push.
    if v_p.proposed_by is distinct from p_actor then
      return private.booking_change_reply(v_b, p_actor, v_now, null, 4107, 409, 'no pending change');
    end if;
    if v_p.status = 'WITHDRAWN' then
      return private.booking_change_reply(v_b, p_actor, v_now);
    end if;
    if v_p.status <> 'OPEN' then
      return private.booking_change_reply(v_b, p_actor, v_now, null, 4107, 409, 'no pending change');
    end if;
    update public.consultation_booking_proposals
       set status = 'WITHDRAWN', decided_at = v_now, decided_by = p_actor where id = v_p.id;
    return private.booking_change_reply(v_b, p_actor, v_now);
  end if;

  return private.booking_change_reply(v_b, p_actor, v_now, jsonb_build_object(
    'type', v_type,
    'token', (select u.fcm_token from public.users u where u.id = v_to and u.deleted_at is null),
    'role', case when v_to = v_b.pharmacist_id then 'PHARMACIST' else 'PATIENT' end,
    'actorName', (select coalesce(nullif(u.full_name, ''),
                    case when p_actor = v_b.pharmacist_id then 'Dược sĩ' else 'Bệnh nhân' end)
                    from public.users u where u.id = p_actor),
    'startsAt', v_when,
    'reason', v_reason));
end;
$fn$;

revoke all on function public.record_medication_dose(uuid,uuid,date,time,text,numeric,timestamptz) from public, anon;
grant execute on function public.record_medication_dose(uuid,uuid,date,time,text,numeric,timestamptz) to authenticated;
revoke all on function public.consultation_booking_change(text,uuid,jsonb) from public, anon, authenticated;
grant execute on function public.consultation_booking_change(text,uuid,jsonb) to service_role;

notify pgrst, 'reload schema';
commit;

-- Verify with scripts/payments/test188.sql and the isolated flow tests.
-- A stale alarm returns STALE without inserting a log. A replaced proposal returns 4107.
-- select has_function_privilege('authenticated','public.consultation_booking_change(text,uuid,jsonb)','execute'); -- false
