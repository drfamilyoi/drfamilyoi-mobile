begin;

alter table public.medication_logs
  add column if not exists stock_debited numeric,
  add column if not exists dose_action_at timestamptz;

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
  v_delta numeric := 0;
  v_stock numeric;
  v_at timestamptz := coalesce(p_action_at, clock_timestamp());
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
    if not exists (select 1 from public.medication_schedules s where s.id = v_schedule and s.plan_id = v_plan.id) then
      return v_unavailable;
    end if;
    insert into public.medication_logs (schedule_id, scheduled_date, scheduled_time, status)
    values (v_schedule, v_date, v_time, 'PENDING')
    on conflict (schedule_id, scheduled_date, scheduled_time) do nothing;
    select * into v_log from public.medication_logs
     where schedule_id = v_schedule and scheduled_date = v_date and scheduled_time = v_time for update;
  end if;
  if v_at <= coalesce(v_log.dose_action_at, v_log.taken_at)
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

create or replace function public.save_medication_schedule(
  p_id uuid, p_plan jsonb, p_slots jsonb, p_previous_slots jsonb default null,
  p_previous_stock numeric default null
) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
  v_plan public.medication_plans%rowtype;
  v_input public.medication_plans%rowtype;
  v_slots jsonb;
  v_slot record;
  v_current record;
  v_keeper uuid;
  v_today date := (statement_timestamp() at time zone 'Asia/Ho_Chi_Minh')::date;
  v_now time := (statement_timestamp() at time zone 'Asia/Ho_Chi_Minh')::time;
begin
  if p_id is null or jsonb_typeof(p_slots) is distinct from 'array'
     or jsonb_array_length(p_slots) not between 1 and 6 then
    raise exception 'invalid medication schedule' using errcode = '22023';
  end if;
  select * into v_input from jsonb_populate_record(null::public.medication_plans, p_plan);
  if p_previous_slots is null then
    perform pg_advisory_xact_lock(hashtextextended('save_medication_schedule:' || p_id::text, 0));
  end if;
  select * into v_plan from public.medication_plans where id = p_id for update;
  if p_previous_slots is null and not found then
    insert into public.medication_plans (
      id, patient_id, custom_medicine_name, commercial_drug_id, dosage, instructions, frequency_type,
      stock_quantity, start_date, end_date, status, remind_before, alarm_enabled, schedule_mode, meal_offset_minutes
    ) values (
      p_id, v_input.patient_id, v_input.custom_medicine_name, v_input.commercial_drug_id,
      v_input.dosage, v_input.instructions, 'daily', v_input.stock_quantity,
      v_input.start_date, v_input.end_date, 'ACTIVE', v_input.remind_before, v_input.alarm_enabled,
      v_input.schedule_mode, v_input.meal_offset_minutes
    );
  elsif p_previous_slots is null then
    if v_plan.patient_id is distinct from v_input.patient_id
       or v_plan.custom_medicine_name is distinct from v_input.custom_medicine_name
       or v_plan.dosage is distinct from v_input.dosage
       or v_plan.tracking_ended_at is not null then
      raise exception 'medication creation already used' using errcode = '23514';
    end if;
    select coalesce(jsonb_agg(jsonb_build_object('id', id, 'time', reminder_time)), '[]')
      into v_slots from public.medication_schedules where plan_id = p_id;
    return jsonb_build_object('slots', v_slots, 'stock', v_plan.stock_quantity);
  else
    if v_plan.id is null then raise exception 'medication plan unavailable' using errcode = '42501'; end if;
    select coalesce(jsonb_object_agg(id::text, reminder_time), '{}')
      into v_slots from public.medication_schedules where plan_id = p_id;
    if v_slots is distinct from p_previous_slots then
      raise exception 'MEDICATION_SCHEDULE_CHANGED' using errcode = '23514';
    end if;
    update public.medication_plans
       set custom_medicine_name = v_input.custom_medicine_name, commercial_drug_id = v_input.commercial_drug_id,
           dosage = v_input.dosage, instructions = v_input.instructions,
           stock_quantity = case when v_input.stock_quantity is distinct from p_previous_stock
                                 then v_input.stock_quantity else stock_quantity end,
           start_date = v_input.start_date, end_date = v_input.end_date, status = 'ACTIVE',
           remind_before = v_input.remind_before, alarm_enabled = v_input.alarm_enabled,
           schedule_mode = v_input.schedule_mode, meal_offset_minutes = v_input.meal_offset_minutes
     where id = p_id;
  end if;

  for v_slot in select * from jsonb_to_recordset(p_slots) as s(id uuid, "time" time, meal text)
  loop
    if v_slot.id is null then
      insert into public.medication_schedules (plan_id, reminder_time, meal)
      values (p_id, v_slot."time", v_slot.meal) returning id into v_slot.id;
    else
      select s.reminder_time into v_current from public.medication_schedules s
       where s.plan_id = p_id and s.id = v_slot.id for update;
      if not found then raise exception 'MEDICATION_SCHEDULE_CHANGED' using errcode = '23514'; end if;
      update public.medication_schedules set reminder_time = v_slot."time", meal = v_slot.meal
       where id = v_slot.id;
      if v_slot."time" is distinct from v_current.reminder_time then
        update public.medication_logs
           set scheduled_time = v_slot."time",
               alerted_at = case when status = 'PENDING' and v_slot."time" <= v_now
                                 then statement_timestamp() else alerted_at end
         where schedule_id = v_slot.id and scheduled_date = v_today and scheduled_time = v_current.reminder_time;
      end if;
    end if;
    v_keeper := coalesce(v_keeper, v_slot.id);
    v_slots := case when jsonb_typeof(v_slots) = 'array' then v_slots else '[]'::jsonb end
               || jsonb_build_array(jsonb_build_object('id', v_slot.id, 'time', v_slot."time"));
  end loop;

  -- Transfer intact records before deleting a schedule. A conflicting history
  -- row aborts the entire edit, including the plan and any other time changes.
  for v_current in select id from public.medication_schedules
    where plan_id = p_id and not exists (
      select 1 from jsonb_array_elements(v_slots) s where (s->>'id')::uuid = medication_schedules.id
    ) for update
  loop
    delete from public.medication_logs where schedule_id = v_current.id
      and scheduled_date = v_today and status = 'PENDING' and taken_at is null and dose_action_at is null;
    update public.medication_logs set schedule_id = v_keeper where schedule_id = v_current.id;
    delete from public.medication_schedules where id = v_current.id;
  end loop;

  select stock_quantity into v_plan.stock_quantity from public.medication_plans where id = p_id;
  return jsonb_build_object('slots', v_slots, 'stock', v_plan.stock_quantity);
end;
$$;

-- Older clients also need to preserve history when their transfer fails.
create or replace function private.keep_medication_schedule_history() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.medication_plans where id = old.plan_id)
     and exists (select 1 from public.medication_logs where schedule_id = old.id) then
    raise exception 'medication schedule has history' using errcode = '23514';
  end if;
  return old;
end;
$$;
drop trigger if exists keep_medication_schedule_history on public.medication_schedules;
create trigger keep_medication_schedule_history before delete on public.medication_schedules
  for each row execute function private.keep_medication_schedule_history();

revoke all on function public.record_medication_dose(uuid,uuid,date,time,text,numeric,timestamptz),
  public.save_medication_schedule(uuid,jsonb,jsonb,jsonb,numeric) from public, anon;
grant execute on function public.record_medication_dose(uuid,uuid,date,time,text,numeric,timestamptz),
  public.save_medication_schedule(uuid,jsonb,jsonb,jsonb,numeric) to authenticated;
revoke all on function private.keep_medication_schedule_history() from public, anon, authenticated;

notify pgrst, 'reload schema';
commit;

-- Kiểm bằng JWT người uống (rollback): ghi TAKEN rồi PENDING trả lại đúng số đã trừ.
--   select public.record_medication_dose(null, '<schedule>', current_date, '08:00', 'TAKEN', 1, null);   -- applied, stock - 1
--   select public.record_medication_dose(null, '<schedule>', current_date, '08:00', 'PENDING', 1, null); -- applied, stock + 1
--   select public.record_medication_dose(null, '<schedule>', current_date, '08:00', 'TAKEN', 1, '2000-01-01'); -- STALE
