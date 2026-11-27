-- S49: count all visible doses for the signed-in patient before any list limit.
begin;

create or replace function public.get_my_dose_log_summary(p_from_date date)
returns jsonb
language sql stable security invoker set search_path = ''
as $$
  with doses as (
    select l.status, l.taken_at,
           (date_trunc('minute', l.scheduled_date + l.scheduled_time)
             at time zone 'Asia/Ho_Chi_Minh') + interval '30 minutes' as grace_ends_at
    from public.medication_logs l
    join public.medication_schedules s on s.id = l.schedule_id
    join public.medication_plans p on p.id = s.plan_id
    where p.patient_id = (select auth.uid())
      and (p_from_date is null or l.scheduled_date >= p_from_date)
  )
  select jsonb_build_object(
    -- Same rules as classifyDose: TAKEN without a timestamp is on time.
    'on_time', count(*) filter (
      where status = 'TAKEN' and (taken_at > grace_ends_at) is not true
    ),
    'late', count(*) filter (
      where status = 'TAKEN' and taken_at > grace_ends_at
    ),
    'not_taken', count(*) filter (
      where status in ('MISSED', 'SKIPPED')
         or (status = 'PENDING' and statement_timestamp() > grace_ends_at)
    ),
    'total_rows', count(*)
  )
  from doses;
$$;

revoke all on function public.get_my_dose_log_summary(date) from public, anon;
grant execute on function public.get_my_dose_log_summary(date) to authenticated;

notify pgrst, 'reload schema';
commit;
