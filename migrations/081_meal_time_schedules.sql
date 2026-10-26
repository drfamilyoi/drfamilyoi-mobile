-- 081 · Lịch nhắc theo bữa ăn (họp review 06/10/2026, mục 3; liên quan DFOI-40). Chạy SAU 080.
--
-- health_profiles.breakfast_time / lunch_time / dinner_time: giờ ăn của người dùng, mặc định
-- 07:00 / 11:30 / 18:30. Chưa có dòng health_profiles thì app dùng mặc định; set_meal_times tự tạo dòng.
--
-- medication_plans.schedule_mode: MEAL (giờ nhắc suy từ giờ ăn) hoặc CUSTOM (giờ tự chọn). Thuốc cũ
-- giữ CUSTOM: không thuốc nào tự đổi giờ khi chạy file này. meal_offset_minutes: cách bữa ăn bao
-- nhiêu phút (Trước ăn −30, Trong khi ăn 0, Sau ăn +30 — app quyết, SQL chỉ cộng).
-- medication_schedules.meal: cữ này theo bữa nào.
--
-- set_meal_times(sáng, trưa, tối): lưu giờ ăn rồi dời mọi cữ theo bữa của chính người gọi (thuốc
-- ACTIVE, MEAL) trong cùng một giao dịch. Thuốc CUSTOM không bao giờ bị đụng. Log hôm nay của cữ bị
-- dời cũng dời theo: không thì job nhắc (008) tạo thêm một liều ở giờ mới và job bỏ liều báo nhầm.
-- Log PENDING dời về giờ đã qua được đánh dấu đã báo (alerted_at): liều đó không còn báo người nhà.
-- Security invoker: RLS của health_profiles / medication_* vẫn áp dụng. Chạy lại được.

begin;

alter table public.health_profiles
  add column if not exists breakfast_time time not null default '07:00',
  add column if not exists lunch_time     time not null default '11:30',
  add column if not exists dinner_time    time not null default '18:30';

alter table public.medication_plans
  add column if not exists schedule_mode text not null default 'CUSTOM',
  add column if not exists meal_offset_minutes integer;

alter table public.medication_schedules
  add column if not exists meal text;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'medication_plans_schedule_mode_check') then
    alter table public.medication_plans
      add constraint medication_plans_schedule_mode_check check (schedule_mode in ('MEAL', 'CUSTOM'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'medication_plans_meal_offset_minutes_check') then
    alter table public.medication_plans
      add constraint medication_plans_meal_offset_minutes_check check (meal_offset_minutes between -60 and 60);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'medication_schedules_meal_check') then
    alter table public.medication_schedules
      add constraint medication_schedules_meal_check check (meal in ('BREAKFAST', 'LUNCH', 'DINNER'));
  end if;
end $$;

create or replace function public.set_meal_times(p_breakfast time, p_lunch time, p_dinner time)
returns integer
language plpgsql
security invoker
set search_path = ''
as $fn$
declare
  v_uid   uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
  v_moved integer;
begin
  if v_uid is null then
    raise exception 'forbidden: not signed in';
  end if;
  -- 01:00–23:00 và cách nhau ≥ 90 phút: giờ ăn ± 30 không vắt qua nửa đêm, các cữ không đổi thứ tự.
  if p_breakfast is null or p_lunch is null or p_dinner is null
     or p_breakfast < '01:00' or p_dinner > '23:00'
     or p_lunch - p_breakfast < interval '90 minutes'
     or p_dinner - p_lunch < interval '90 minutes' then
    raise exception 'invalid: meal times must be ordered with 90 minutes between them';
  end if;

  insert into public.health_profiles (user_id, breakfast_time, lunch_time, dinner_time)
  values (v_uid, p_breakfast, p_lunch, p_dinner)
  on conflict (user_id) do update
    set breakfast_time = excluded.breakfast_time,
        lunch_time     = excluded.lunch_time,
        dinner_time    = excluded.dinner_time;

  with t as (
    select s.id,
           s.reminder_time as old_time,
           (case s.meal when 'BREAKFAST' then p_breakfast when 'LUNCH' then p_lunch else p_dinner end)
             + make_interval(mins => p.meal_offset_minutes) as new_time
      from public.medication_schedules s
      join public.medication_plans p on p.id = s.plan_id
     where p.patient_id = v_uid
       and p.status = 'ACTIVE'
       and p.schedule_mode = 'MEAL'
       and p.meal_offset_minutes is not null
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
    -- Log PENDING dời về một giờ đã qua (dời sớm sau khi chuông đã reo) thì coi như đã báo: không
    -- thì job bỏ liều (039/080) thấy nó trễ ngay và báo người nhà "trễ 70 phút" cho liều vừa reo.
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

notify pgrst, 'reload schema';
commit;

-- Kiểm sau khi chạy: mặc định đúng, thuốc cũ vẫn CUSTOM, chỉ authenticated gọi được hàm.
select column_name, column_default
  from information_schema.columns
 where table_schema = 'public' and table_name = 'health_profiles'
   and column_name in ('breakfast_time', 'lunch_time', 'dinner_time'); -- '07:00' / '11:30' / '18:30'
select count(*) filter (where schedule_mode <> 'CUSTOM') as plans_not_custom -- 0 ngay sau khi chạy
  from public.medication_plans;
select has_function_privilege('authenticated', 'public.set_meal_times(time,time,time)', 'EXECUTE') as authenticated_can, -- true
       has_function_privilege('anon', 'public.set_meal_times(time,time,time)', 'EXECUTE') as anon_can;                   -- false
