-- 039 (từng là 024) · Cross-Alert Push for Missed Doses (DFOI-44)
--
-- WHAT THIS IS FOR:
-- Finds pending medication doses that are overdue by at least p_overdue_minutes (default 30 mins).
-- Atomically transitions their status from 'PENDING' to 'MISSED' and marks alerted_at = now(),
-- preventing duplicate pushes across overlapping cron runs.
-- Joins family_relationships to find active caregivers with valid FCM tokens.

begin;

-- Ensure alerted_at column exists on medication_logs for atomic claim deduplication
alter table public.medication_logs
  add column if not exists alerted_at timestamp with time zone;

drop function if exists public.claim_missed_dose_alerts(integer);

create or replace function public.claim_missed_dose_alerts(p_overdue_minutes integer default 30)
returns table (
  log_id         uuid,
  patient_id     uuid,
  patient_name   text,
  caregiver_id   uuid,
  caregiver_fcm  text,
  medicine       text,
  dosage         text,
  due_date       date,
  due_time       time,
  minutes_late   integer
)
language plpgsql
set search_path = ''
as $fn$
declare
  v_now   timestamp := (now() at time zone 'Asia/Ho_Chi_Minh');
begin
  return query
  with missed_claimed as (
    update public.medication_logs l
       set status = 'MISSED',
           alerted_at = now()
      from public.medication_schedules s
      join public.medication_plans p on p.id = s.plan_id
     where l.schedule_id = s.id
       and l.status = 'PENDING'
       and (l.scheduled_date + l.scheduled_time) <= v_now - make_interval(mins => p_overdue_minutes)
       and l.alerted_at is null
    returning 
      l.id as c_log_id, 
      l.schedule_id as c_schedule_id, 
      l.scheduled_date as c_due_date, 
      l.scheduled_time as c_due_time, 
      p.patient_id as c_patient_id, 
      p.custom_medicine_name as c_medicine, 
      p.commercial_drug_id as c_drug_id, 
      p.dosage as c_dosage
  )
  select
    mc.c_log_id,
    mc.c_patient_id,
    coalesce(u_pat.full_name, 'Người thân')::text as patient_name,
    fr.caregiver_id,
    u_cg.fcm_token::text as caregiver_fcm,
    coalesce(mc.c_medicine, cd.ten_thuoc, 'Thuốc uống')::text as medicine,
    coalesce(mc.c_dosage, '')::text as dosage,
    mc.c_due_date,
    mc.c_due_time,
    round(extract(epoch from (v_now - (mc.c_due_date + mc.c_due_time))) / 60)::integer as minutes_late
  from missed_claimed mc
  join public.users u_pat on u_pat.id = mc.c_patient_id
  join public.family_relationships fr on fr.patient_id = mc.c_patient_id
  join public.users u_cg on u_cg.id = fr.caregiver_id
  left join public.commercial_drugs cd on cd.id = mc.c_drug_id
  where u_cg.fcm_token is not null
    and u_cg.deleted_at is null;
end;
$fn$;

revoke execute on function public.claim_missed_dose_alerts(integer) from public;
revoke execute on function public.claim_missed_dose_alerts(integer) from anon, authenticated;
grant  execute on function public.claim_missed_dose_alerts(integer) to service_role;

commit;
