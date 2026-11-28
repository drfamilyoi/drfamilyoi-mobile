-- S49 (DFOI-467): one summary row per day for the signed-in patient, newest first,
-- paged by date. Same dose rules as 140 (get_my_dose_log_summary) and classifyDose:
-- late = TAKEN more than 30 minutes after the VN-time slot, TAKEN without a timestamp
-- is on time, PENDING past the grace window counts as not taken.
-- p_before is the `next` of the previous page (exclusive). p_problems_only keeps the
-- days with a late or not-taken dose ("Chỉ liều bỏ/trễ").
-- Run after 140 (same shape; S49 calls both).
begin;

create or replace function public.get_my_dose_log_days(
  p_from_date date,
  p_before date default null,
  p_limit int default 30,
  p_problems_only boolean default false
)
returns jsonb
language sql stable security invoker set search_path = ''
as $$
  with doses as (
    select l.scheduled_date as day, l.status, l.taken_at,
           (date_trunc('minute', l.scheduled_date + l.scheduled_time)
             at time zone 'Asia/Ho_Chi_Minh') + interval '30 minutes' as grace_ends_at
    from public.medication_logs l
    join public.medication_schedules s on s.id = l.schedule_id
    join public.medication_plans p on p.id = s.plan_id
    where p.patient_id = (select auth.uid())
      and (p_from_date is null or l.scheduled_date >= p_from_date)
      and (p_before is null or l.scheduled_date < p_before)
  ),
  days as (
    select day,
           count(*) as total,
           count(*) filter (
             where status = 'TAKEN' and (taken_at > grace_ends_at) is not true
           ) as on_time,
           count(*) filter (
             where status = 'TAKEN' and taken_at > grace_ends_at
           ) as late,
           count(*) filter (
             where status in ('MISSED', 'SKIPPED')
                or (status = 'PENDING' and statement_timestamp() > grace_ends_at)
           ) as not_taken
    from doses
    group by day
  ),
  lim as (select least(greatest(coalesce(p_limit, 30), 1), 100) as n),
  page as (
    select d.*, row_number() over (order by d.day desc) as rn
    from days d
    where not coalesce(p_problems_only, false) or d.late > 0 or d.not_taken > 0
    order by d.day desc
    limit (select n + 1 from lim)
  )
  select jsonb_build_object(
    'days', coalesce(
      (select jsonb_agg(jsonb_build_object(
                'date', day, 'total', total, 'on_time', on_time,
                'late', late, 'not_taken', not_taken) order by day desc)
       from page where rn <= (select n from lim)),
      '[]'::jsonb),
    'next', (select day from page where rn = (select n from lim)
             and exists (select 1 from page where rn > (select n from lim)))
  );
$$;

revoke all on function public.get_my_dose_log_days(date, date, int, boolean) from public, anon;
grant execute on function public.get_my_dose_log_days(date, date, int, boolean) to authenticated;

notify pgrst, 'reload schema';
commit;

-- Kiểm (SQL editor không có auth.uid() nên luôn rỗng — kiểm bằng JWT thật trong giao dịch rollback):
-- begin;
-- set local role authenticated;
-- select set_config('request.jwt.claims', json_build_object('sub', '<patient uuid>', 'role', 'authenticated')::text, true);
-- select public.get_my_dose_log_days(null, null, 2, false);   -- 2 ngày + next
-- select public.get_my_dose_log_days(null, null, 30, true);   -- chỉ ngày có late/not_taken > 0
-- rollback;
-- Gỡ: drop function public.get_my_dose_log_days(date, date, int, boolean);
