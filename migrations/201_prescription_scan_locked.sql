-- 201 · Thuốc xác nhận từ đơn quét (S22) thêm vào tủ thì không thể sửa được.
-- Chạy sau 189. Không ảnh hưởng `dose_locked` (184/185, thuốc từ đơn hàng dược sĩ).
begin;

alter table public.medication_plans
  add column if not exists prescription_locked boolean not null default false;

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
    perform set_config('app.saving_prescription_plan', p_id::text, true);
    insert into public.medication_plans (
      id, patient_id, custom_medicine_name, commercial_drug_id, dosage, instructions, frequency_type,
      stock_quantity, start_date, end_date, status, remind_before, alarm_enabled, schedule_mode,
      meal_offset_minutes, prescription_locked
    ) values (
      p_id, v_input.patient_id, v_input.custom_medicine_name, v_input.commercial_drug_id,
      v_input.dosage, v_input.instructions, 'daily', v_input.stock_quantity,
      v_input.start_date, v_input.end_date, 'ACTIVE', v_input.remind_before, v_input.alarm_enabled,
      v_input.schedule_mode, v_input.meal_offset_minutes, coalesce(v_input.prescription_locked, false)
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
    if v_plan.prescription_locked then
      raise exception 'invalid: prescription medication cannot be edited'
        using errcode = '23514', hint = 'PRESCRIPTION_LOCKED';
    end if;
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

  perform set_config('app.saving_prescription_plan', '', true);
  select stock_quantity into v_plan.stock_quantity from public.medication_plans where id = p_id;
  return jsonb_build_object('slots', v_slots, 'stock', v_plan.stock_quantity);
end;
$$;

create or replace function private.medication_plan_prescription_lock()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user <> 'authenticated' then return new; end if;
  if old.prescription_locked then
    new.custom_medicine_name := old.custom_medicine_name;
    new.commercial_drug_id := old.commercial_drug_id;
    new.dosage := old.dosage;
    new.instructions := old.instructions;
    new.frequency_type := old.frequency_type;
    new.stock_quantity := old.stock_quantity;
    new.start_date := old.start_date;
    new.end_date := old.end_date;
    new.schedule_mode := old.schedule_mode;
    new.meal_offset_minutes := old.meal_offset_minutes;
  end if;
  new.prescription_locked := old.prescription_locked;
  return new;
end;
$$;
drop trigger if exists medication_plan_prescription_lock on public.medication_plans;
create trigger medication_plan_prescription_lock before update on public.medication_plans
  for each row execute function private.medication_plan_prescription_lock();

create or replace function private.medication_schedule_prescription_lock()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user = 'authenticated'
     and nullif(current_setting('app.saving_prescription_plan', true), '') is distinct from coalesce(new.plan_id, old.plan_id)::text
     and exists (
       select 1 from public.medication_plans p
        where p.id in (new.plan_id, old.plan_id) and p.prescription_locked and p.status = 'ACTIVE'
     ) then
    raise exception 'invalid: prescription medication cannot be edited'
      using errcode = '23514', hint = 'PRESCRIPTION_LOCKED';
  end if;
  return coalesce(new, old);
end;
$$;
drop trigger if exists medication_schedule_prescription_lock on public.medication_schedules;
create trigger medication_schedule_prescription_lock before insert or delete or update of plan_id on public.medication_schedules
  for each row execute function private.medication_schedule_prescription_lock();

revoke all on function private.medication_plan_prescription_lock(), private.medication_schedule_prescription_lock()
  from public, anon, authenticated;

notify pgrst, 'reload schema';
commit;

-- Kiểm tra cột và trigger sau khi chạy:
-- select column_name, data_type, column_default from information_schema.columns
--  where table_schema = 'public' and table_name = 'medication_plans' and column_name = 'prescription_locked';
-- select tgname from pg_trigger where tgrelid = 'public.medication_plans'::regclass and tgname = 'medication_plan_prescription_lock';
-- select tgname from pg_trigger where tgrelid = 'public.medication_schedules'::regclass and tgname = 'medication_schedule_prescription_lock';
