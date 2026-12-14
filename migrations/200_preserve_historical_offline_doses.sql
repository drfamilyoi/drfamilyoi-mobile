-- Apply after 199. Restore the record_medication_dose definition from 199 to roll back.
begin;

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
    -- Schedule edits move today's log but leave past logs at their original
    -- times. An offline replay may update an exact past log without creating
    -- a row under an old schedule time.
    select s.reminder_time into v_current_time from public.medication_schedules s
     where s.id = v_schedule and s.plan_id = v_plan.id for share;
    if not found then return v_unavailable; end if;
    if v_time is not distinct from v_current_time then
      insert into public.medication_logs (schedule_id, scheduled_date, scheduled_time, status)
      values (v_schedule, v_date, v_time, 'PENDING')
      on conflict (schedule_id, scheduled_date, scheduled_time) do nothing;
    elsif p_action_at is null or v_date >= (statement_timestamp() at time zone 'Asia/Ho_Chi_Minh')::date then
      return jsonb_build_object('applied', false, 'reason', 'STALE');
    end if;
    select * into v_log from public.medication_logs
     where schedule_id = v_schedule and scheduled_date = v_date and scheduled_time = v_time for update;
    if not found then return jsonb_build_object('applied', false, 'reason', 'STALE'); end if;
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

commit;
