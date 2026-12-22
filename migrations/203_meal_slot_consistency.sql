-- 203 • Sau 108, 184, 201 và 202. Chạy lại được. Không đổi lịch đã lưu khi cài đặt.
-- S19 và S57 dùng chung giới hạn của từng buổi và quan hệ với giờ ăn (meal_schedule.dart).
begin;

create or replace function private.meal_slot_time(
  p_meal text, p_minutes int, p_anchor time, p_instructions text
) returns time language plpgsql immutable set search_path = '' as $$
declare
  lo int;
  hi int;
  anchor_min int := floor(extract(epoch from p_anchor) / 60)::int;
  slot_min int;
begin
  case p_meal
    when 'BREAKFAST' then lo := 240; hi := 600;
    when 'LUNCH' then lo := 601; hi := 900;
    when 'DINNER' then lo := 901; hi := 1439;
    else raise exception 'MEAL_SLOT_CONFLICT' using errcode = '23514';
  end case;
  slot_min := greatest(lo, least(hi, p_minutes));
  if p_instructions = 'Bữa ăn: Trước ăn' then
    if anchor_min <= lo then raise exception 'MEAL_SLOT_CONFLICT' using errcode = '23514'; end if;
    if slot_min >= anchor_min then slot_min := greatest(lo, anchor_min - 30); end if;
  elsif p_instructions = 'Bữa ăn: Sau ăn' then
    if anchor_min >= hi then raise exception 'MEAL_SLOT_CONFLICT' using errcode = '23514'; end if;
    if slot_min <= anchor_min then slot_min := least(hi, anchor_min + 30); end if;
  elsif p_instructions = 'Bữa ăn: Trong khi ăn' then
    if anchor_min not between lo and hi then raise exception 'MEAL_SLOT_CONFLICT' using errcode = '23514'; end if;
    slot_min := anchor_min;
  end if;
  return time '00:00' + make_interval(mins => slot_min);
end;
$$;
revoke all on function private.meal_slot_time(text, int, time, text) from public, anon;
grant execute on function private.meal_slot_time(text, int, time, text) to authenticated;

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

  -- Khoá cả trường hợp chưa có hồ sơ. Hai lần lưu cùng giờ không được dời hai lần.
  insert into public.health_profiles (user_id, breakfast_time, lunch_time, dinner_time)
    values (v_uid, '07:00', '11:30', '18:30') on conflict (user_id) do nothing;
  select h.breakfast_time as b, h.lunch_time as l, h.dinner_time as d
    into strict v_old from public.health_profiles h where h.user_id = v_uid for update;
  update public.health_profiles
     set breakfast_time = p_breakfast, lunch_time = p_lunch, dinner_time = p_dinner
   where user_id = v_uid;

  with meals(meal, prev, anchor) as (values
    ('BREAKFAST', v_old.b, p_breakfast), ('LUNCH', v_old.l, p_lunch), ('DINNER', v_old.d, p_dinner)
  ), t as (
    select s.id, s.reminder_time as old_time,
           private.meal_slot_time(s.meal,
             floor(extract(epoch from s.reminder_time) / 60)::int
             + floor(extract(epoch from m.anchor) / 60)::int
             - floor(extract(epoch from m.prev) / 60)::int,
             m.anchor, p.instructions) as new_time
      from public.medication_schedules s
      join public.medication_plans p on p.id = s.plan_id
      join meals m on m.meal = s.meal
     where p.patient_id = v_uid and p.status = 'ACTIVE' and p.schedule_mode = 'MEAL'
       and m.prev <> m.anchor
     for update of s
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
    if (old.instructions in ('Bữa ăn: Trước ăn', 'Bữa ăn: Trong khi ăn', 'Bữa ăn: Sau ăn')
            and new.instructions in ('Bữa ăn: Trước ăn', 'Bữa ăn: Sau ăn')
            and old.schedule_mode = 'MEAL') is not true then
      new.instructions := old.instructions;
      new.meal_offset_minutes := old.meal_offset_minutes;
    else
      new.meal_offset_minutes := case new.instructions when 'Bữa ăn: Trước ăn' then -30 else 30 end;
    end if;
    new.schedule_mode := old.schedule_mode;
    new.frequency_type := old.frequency_type;
    new.start_date := old.start_date;
    new.end_date := old.end_date;
  end if;
  new.dose_locked := old.dose_locked;
  return new;
end;
$$;

revoke all on function private.medication_plan_dose_lock() from public, anon, authenticated;

create or replace function private.medication_plan_prescription_lock()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user <> 'authenticated' then return new; end if;
  if old.prescription_locked then
    new.custom_medicine_name := old.custom_medicine_name;
    new.commercial_drug_id := old.commercial_drug_id;
    new.dosage := old.dosage;
    if (old.instructions in ('Bữa ăn: Trước ăn', 'Bữa ăn: Trong khi ăn', 'Bữa ăn: Sau ăn')
            and new.instructions in ('Bữa ăn: Trước ăn', 'Bữa ăn: Sau ăn')
            and old.schedule_mode = 'MEAL') is not true then
      new.instructions := old.instructions;
      new.meal_offset_minutes := old.meal_offset_minutes;
    else
      new.meal_offset_minutes := case new.instructions when 'Bữa ăn: Trước ăn' then -30 else 30 end;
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

-- Giữ nguyên buổi trên từng dòng toa. Trigger 184 và 201 đã chặn thêm/bớt dòng.
-- Kiểm cả giờ gửi qua save_medication_schedule và giờ cập nhật trực tiếp.
create or replace function private.check_meal_schedule_slot()
returns trigger language plpgsql set search_path = '' as $$
declare
  plan record;
  profile jsonb;
  anchor time;
begin
  if current_user <> 'authenticated' then return new; end if;
  select patient_id, instructions, schedule_mode, dose_locked, prescription_locked
    into plan from public.medication_plans where id = new.plan_id;
  if not found or plan.schedule_mode <> 'MEAL' then return new; end if;
  if tg_op = 'UPDATE' and (plan.dose_locked or plan.prescription_locked)
     and new.meal is distinct from old.meal then
    raise exception 'invalid: prescription meal cannot be changed'
      using errcode = '23514', hint = 'PRESCRIPTION_LOCKED';
  end if;
  -- 108 kiểm quyền khi người chăm sóc sửa lịch của thành viên.
  profile := public.member_meal_times(plan.patient_id);
  anchor := case new.meal
    when 'BREAKFAST' then coalesce((profile->>'breakfast_time')::time, time '07:00')
    when 'LUNCH' then coalesce((profile->>'lunch_time')::time, time '11:30')
    when 'DINNER' then coalesce((profile->>'dinner_time')::time, time '18:30')
  end;
  if anchor is null or new.reminder_time is distinct from private.meal_slot_time(
    new.meal, floor(extract(epoch from new.reminder_time) / 60)::int, anchor, plan.instructions
  ) then
    raise exception 'MEAL_SLOT_CONFLICT' using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke all on function private.check_meal_schedule_slot() from public, anon, authenticated;
drop trigger if exists check_meal_schedule_slot on public.medication_schedules;
create trigger check_meal_schedule_slot before insert or update of reminder_time, meal
  on public.medication_schedules for each row execute function private.check_meal_schedule_slot();

notify pgrst, 'reload schema';
commit;

-- Kiểm thêm bằng scripts/payments/test203.mjs trên PostgreSQL cô lập.
-- select private.meal_slot_time('BREAKFAST', 720, '09:00', 'Bữa ăn: Sau ăn'); -- 10:00
-- select private.meal_slot_time('LUNCH', 720, '11:30', 'Bữa ăn: Sau ăn'); -- 12:00
