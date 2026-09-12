-- 008 · The medication reminder job.
--
-- WHAT THIS IS FOR
-- medication_schedules holds a time of day. Something has to turn that into a
-- notification while the phone is asleep, and that something is the backend
-- (POST /jobs/reminders, called on a schedule).
--
-- WHY IT IS ONE FUNCTION AND NOT A QUERY IN NODE
-- The job both records that a dose is due (a medication_logs row, which is what
-- S49's adherence history reads) and decides who to push to. Doing that as
-- select-then-insert from Node means two overlapping runs — a retry, a slow
-- run, two instances — can both see "no log yet" and both push. Here the insert
-- IS the claim: `on conflict do nothing returning` hands back only the rows this
-- call actually created, so a dose is announced exactly once no matter how often
-- the job runs.
--
-- TIME ZONE
-- reminder_time is a bare time and the users are in Vietnam, so it is read in
-- Asia/Ho_Chi_Minh — fixed UTC+7, no daylight saving to get wrong. Change the
-- constant here if the app ever ships outside VN; do not do time zone maths in
-- TypeScript.
--
-- Run in the Supabase SQL editor. Safe to re-run — everything here is
-- `create or replace` / `if not exists`. Revised 2026-09-12 to fix a 42702
-- ambiguity; see the NAMING note on the function below.

begin;

-- The dedupe key, and the reason `on conflict` below has something to hit.
-- Also worth having on its own: it stops the same dose being logged twice by
-- any other code path.
create unique index if not exists medication_logs_one_per_dose
  on public.medication_logs (schedule_id, scheduled_date, scheduled_time);

-- ---------------------------------------------------------------------------
-- claim_due_reminders · called by POST /jobs/reminders
--
-- Returns the doses that just came due and have not been announced, having
-- logged them in the same statement. p_window_minutes is how far back to look,
-- and should comfortably exceed the gap between runs — overlap is harmless
-- (the index absorbs it), a gap silently drops reminders.
--
-- Candidate days are today and yesterday in local time, so a run just after
-- midnight still catches a 23:55 dose instead of losing it to the date change.
--
-- Dropped first, not just replaced: the OUT parameters define the function's row
-- type, and `create or replace` refuses to change that (42P13). Renaming
-- scheduled_date/scheduled_time to due_date/due_time is exactly such a change.
-- Safe to drop — nothing in the database depends on this function; only the
-- backend calls it, by name, over rpc.
drop function if exists public.claim_due_reminders(integer);

create function public.claim_due_reminders(p_window_minutes integer default 15)
returns table (
  log_id         uuid,
  patient_id     uuid,
  fcm_token      text,
  medicine       text,
  dosage         text,
  due_date       date,
  due_time       time
)
language plpgsql
set search_path = ''
-- NAMING, and why it is not cosmetic:
-- `returns table (...)` declares OUT parameters, and those are PL/pgSQL
-- variables. PL/pgSQL substitutes variables into a query BEFORE Postgres parses
-- it, so an OUT parameter sharing a name with a column makes any bare reference
-- to that column ambiguous — error 42702 at runtime, not at creation.
--
-- The `on conflict (...)` target is exactly such a place, and it cannot take a
-- qualified name, so there is nothing to qualify your way out of. Hence
-- due_date / due_time instead of scheduled_date / scheduled_time: no OUT
-- parameter here shares a name with any column this function touches. Keep it
-- that way, and keep locals v_-prefixed and arguments p_-prefixed.
as $fn$
declare
  v_now   timestamp := (now() at time zone 'Asia/Ho_Chi_Minh');
  v_today date      := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
begin
  return query
  with claimed as (
    insert into public.medication_logs
      (schedule_id, scheduled_date, scheduled_time, status)
    select s.id, d.day, s.reminder_time, 'PENDING'
      from public.medication_schedules s
      join public.medication_plans p on p.id = s.plan_id
      cross join lateral (values (v_today), (v_today - 1)) as d(day)
     where p.status = 'ACTIVE'
       and d.day between p.start_date and p.end_date
       and (d.day + s.reminder_time) <= v_now
       and (d.day + s.reminder_time) > v_now - make_interval(mins => p_window_minutes)
    on conflict (schedule_id, scheduled_date, scheduled_time) do nothing
    returning id, schedule_id, scheduled_date, scheduled_time
  )
  select
    c.id,
    p.patient_id,
    u.fcm_token::text,
    coalesce(p.custom_medicine_name, cd.ten_thuoc)::text,
    p.dosage::text,
    c.scheduled_date,
    c.scheduled_time
  from claimed c
  join public.medication_schedules s on s.id = c.schedule_id
  join public.medication_plans p on p.id = s.plan_id
  join public.users u on u.id = p.patient_id
  left join public.commercial_drugs cd on cd.id = p.commercial_drug_id
  -- A patient with no token still gets the log row above — the dose happened
  -- whether or not we could tell them — but there is nothing to push.
  where u.fcm_token is not null
    and u.deleted_at is null;
end;
$fn$;

revoke execute on function public.claim_due_reminders(integer) from public;
revoke execute on function public.claim_due_reminders(integer) from anon, authenticated;
grant  execute on function public.claim_due_reminders(integer) to service_role;

commit;

-- ---------------------------------------------------------------------------
-- Verify.
--
-- Dry run — should return 0 rows on a database with no active plans, and never
-- error:
--   select * from public.claim_due_reminders(15);
--
-- Run it twice. The second call must return nothing for the same doses; that is
-- the exactly-once guarantee working:
--   select count(*) from public.claim_due_reminders(15);
--
-- Execute granted to service_role only:
--   select r.rolname
--     from pg_proc p
--     join pg_namespace n on n.oid = p.pronamespace
--     cross join lateral aclexplode(p.proacl) a
--     join pg_roles r on r.oid = a.grantee
--    where n.nspname = 'public' and p.proname = 'claim_due_reminders'
--      and a.privilege_type = 'EXECUTE';
