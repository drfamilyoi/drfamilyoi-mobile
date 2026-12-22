-- 202_meal_based_slot_times (Khoa 21/12/2026). Chạy sau 081 + 184 + 201; không cần deploy BE.
-- (1) Giờ ăn là mốc của lịch theo bữa: set_meal_times dời mỗi cữ MEAL đúng bằng khoảng giờ ăn của bữa đó
-- vừa dời (giờ cũ + (giờ ăn mới − giờ ăn cũ)), không đặt lại về giờ ăn ± độ lệch như 081 — cữ người
-- dùng đã chỉnh xa giờ ăn (S19, thuốc theo toa) giữ nguyên khoảng cách đó. Cữ chưa chỉnh ra cùng giờ
-- như 081. Kẹp trong 00:00–23:59, không vắt qua nửa đêm. Bỏ điều kiện meal_offset_minutes is not null.
-- (2) Thuốc theo toa (dose_locked) vẫn giữ tên, liều, số buổi, ngày bắt đầu/kết thúc theo đơn, nhưng
-- người dùng được chọn uống trước hay sau bữa ăn: `instructions` đổi được giữa 'Bữa ăn: Trước ăn',
-- 'Bữa ăn: Trong khi ăn' và 'Bữa ăn: Sau ăn' (mới chỉ nhận Trước ăn / Sau ăn). Giá trị khác vẫn bị
-- giữ nguyên như 184, không báo lỗi. Giờ từng cữ đổi tại chỗ đã được từ 184 (S19 kiểm khung buổi).
-- Thân hàm = 184, chỉ đổi dòng instructions.
-- (3) Thuốc quét từ toa (prescription_locked, 201) cũng vậy: save_medication_schedule (thân 201) thôi từ
-- chối sửa — đổi được giờ từng buổi và trước/sau ăn (instructions + meal_offset_minutes, chỉ thuốc MEAL);
-- trigger 201 vẫn giữ tên, liều, tồn kho, ngày, chế độ lịch, và vẫn chặn thêm/bớt buổi.
-- App cũ với 202: chạy như cũ. App mới thiếu 202: trước/sau ăn của thuốc theo toa bị trả về giá trị cũ,
-- và đổi giờ ăn đặt lại cữ đã chỉnh về giờ ăn ± độ lệch (081).
begin;

create or replace function public.set_meal_times(p_breakfast time, p_lunch time, p_dinner time)
returns integer
language plpgsql
security invoker
set search_path = ''
as $fn$
declare
  v_uid   uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
  v_old   record;
  v_moved integer;
begin
  if v_uid is null then
    raise exception 'forbidden: not signed in';
  end if;
  if p_breakfast is null or p_lunch is null or p_dinner is null
     or p_breakfast < '01:00' or p_dinner > '23:00'
     or p_lunch - p_breakfast < interval '90 minutes'
     or p_dinner - p_lunch < interval '90 minutes' then
    raise exception 'invalid: meal times must be ordered with 90 minutes between them';
  end if;

  -- Giờ ăn trước khi đổi; chưa có dòng = mặc định của cột (081).
  select coalesce(h.breakfast_time, '07:00') as b, coalesce(h.lunch_time, '11:30') as l,
         coalesce(h.dinner_time, '18:30') as d
    into v_old
    from (select 1) one
    left join public.health_profiles h on h.user_id = v_uid;

  insert into public.health_profiles (user_id, breakfast_time, lunch_time, dinner_time)
  values (v_uid, p_breakfast, p_lunch, p_dinner)
  on conflict (user_id) do update
    set breakfast_time = excluded.breakfast_time,
        lunch_time     = excluded.lunch_time,
        dinner_time    = excluded.dinner_time;

  with t as (
    select s.id,
           s.reminder_time as old_time,
           time '00:00' + make_interval(mins => greatest(0, least(1439,
             (extract(epoch from s.reminder_time) / 60)::int
             + (extract(epoch from case s.meal when 'BREAKFAST' then p_breakfast - v_old.b
                                               when 'LUNCH' then p_lunch - v_old.l
                                               else p_dinner - v_old.d end) / 60)::int))) as new_time
      from public.medication_schedules s
      join public.medication_plans p on p.id = s.plan_id
     where p.patient_id = v_uid
       and p.status = 'ACTIVE'
       and p.schedule_mode = 'MEAL'
       and s.meal is not null
  ),
  moved as (
    update public.medication_schedules s
       set reminder_time = t.new_time
      from t
     where s.id = t.id and t.old_time <> t.new_time
    returning s.id
  ),
  logs as (
    -- Như 081: log PENDING dời về giờ đã qua thì coi như đã báo.
    update public.medication_logs l
       set scheduled_time = t.new_time,
           alerted_at = case
             when l.status = 'PENDING' and (v_today + t.new_time) <= (now() at time zone 'Asia/Ho_Chi_Minh')
               then coalesce(l.alerted_at, now())
             else l.alerted_at
           end
      from t
     where l.schedule_id = t.id
       and t.old_time <> t.new_time
       and l.scheduled_date = v_today
       and l.scheduled_time = t.old_time
       and not exists (select 1 from public.medication_logs x
                        where x.schedule_id = t.id
                          and x.scheduled_date = v_today
                          and x.scheduled_time = t.new_time)
    returning l.id
  )
  select count(*) into v_moved from moved;

  return v_moved;
end;
$fn$;
revoke execute on function public.set_meal_times(time, time, time) from public, anon;
grant  execute on function public.set_meal_times(time, time, time) to authenticated;

create or replace function private.medication_plan_dose_lock()
returns trigger language plpgsql set search_path = '' as $$
begin
  if auth.uid() is null then return new; end if;  -- máy chủ: order_received qua BE
  if tg_op = 'INSERT' then
    new.dose_locked := false;
    return new;
  end if;
  if old.dose_locked then
    new.custom_medicine_name := old.custom_medicine_name;
    new.commercial_drug_id := old.commercial_drug_id;
    new.dosage := old.dosage;
    if not (old.instructions in ('Bữa ăn: Trước ăn', 'Bữa ăn: Trong khi ăn', 'Bữa ăn: Sau ăn')
            and new.instructions in ('Bữa ăn: Trước ăn', 'Bữa ăn: Sau ăn')) then
      new.instructions := old.instructions;
    end if;
    new.frequency_type := old.frequency_type;
    new.start_date := old.start_date;
    new.end_date := old.end_date;
  end if;
  new.dose_locked := old.dose_locked;
  return new;
end;
$$;

revoke all on function private.medication_plan_dose_lock() from public, anon, authenticated;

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
    -- 202: thuốc quét từ toa (201) sửa được giờ từng buổi và trước/sau ăn. Trigger 201 giữ nguyên tên,
    -- liều, tồn kho, ngày, chế độ lịch; trigger lịch vẫn chặn thêm/bớt buổi (PRESCRIPTION_LOCKED).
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
    if not (old.instructions in ('Bữa ăn: Trước ăn', 'Bữa ăn: Trong khi ăn', 'Bữa ăn: Sau ăn')
            and new.instructions in ('Bữa ăn: Trước ăn', 'Bữa ăn: Sau ăn')
            and old.schedule_mode = 'MEAL') then
      new.instructions := old.instructions;
      new.meal_offset_minutes := old.meal_offset_minutes;
    end if;
    new.frequency_type := old.frequency_type;
    new.stock_quantity := old.stock_quantity;
    new.start_date := old.start_date;
    new.end_date := old.end_date;
    new.schedule_mode := old.schedule_mode;
  end if;
  new.prescription_locked := old.prescription_locked;
  return new;
end;
$$;

revoke all on function private.medication_plan_prescription_lock() from public, anon, authenticated;


notify pgrst, 'reload schema';
commit;

-- Kiểm (rollback), thay <uid> bằng người có thuốc MEAL: cữ sáng 08:15 (giờ ăn 07:00, đã chỉnh +75)
-- đổi giờ ăn sáng sang 06:00 thì thành 07:15, không phải 06:30.
-- begin;
--   select set_config('request.jwt.claims', json_build_object('sub', '<uid>', 'role', 'authenticated')::text, true);
--   set local role authenticated;
--   select s.reminder_time from public.medication_schedules s join public.medication_plans p on p.id = s.plan_id
--    where p.patient_id = auth.uid() and p.schedule_mode = 'MEAL' and s.meal = 'BREAKFAST';
--   select public.set_meal_times('06:00', '11:30', '18:30');
--   select s.reminder_time from public.medication_schedules s join public.medication_plans p on p.id = s.plan_id
--    where p.patient_id = auth.uid() and p.schedule_mode = 'MEAL' and s.meal = 'BREAKFAST';  -- lùi đúng 1 giờ
-- rollback;

-- Kiểm (rollback): một thuốc khoá 'Bữa ăn: Sau ăn' đổi sang 'Bữa ăn: Trước ăn' thì giữ; đổi sang
-- 'Bữa ăn: Trước khi ngủ' hay đổi liều thì về giá trị cũ.
-- begin;
--   select set_config('request.jwt.claims', json_build_object('sub', p.patient_id, 'role', 'authenticated')::text, true)
--     from public.medication_plans p where p.dose_locked limit 1;
--   set local role authenticated;
--   update public.medication_plans set instructions = 'Bữa ăn: Trước ăn', dosage = 'x'
--    where id = (select id from public.medication_plans where dose_locked limit 1)
--   returning instructions, dosage;  -- 'Bữa ăn: Trước ăn', liều cũ
-- rollback;
