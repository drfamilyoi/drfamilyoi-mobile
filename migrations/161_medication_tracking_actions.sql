begin;

alter table public.medication_plans add column tracking_ended_at timestamptz;

create function private.medication_has_recorded_doses(p_plan uuid)
returns boolean language sql stable set search_path = '' as $$
  select exists (
    select 1
    from public.medication_schedules s
    join public.medication_logs l on l.schedule_id = s.id
    where s.plan_id = p_plan
      and (l.taken_at is not null or l.status is distinct from 'PENDING')
  );
$$;
revoke all on function private.medication_has_recorded_doses(uuid) from public, anon, authenticated;

create function public.medication_plan_can_remove(p_plan_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.medication_plans p
    where p.id = p_plan_id and private.can_edit_patient(p.patient_id)
      and p.tracking_ended_at is null and p.status <> 'INACTIVE'
      and not private.medication_has_recorded_doses(p.id)
  );
$$;

-- Removing a mistaken plan hides it. Keep its schedules and recorded outcomes so
-- a dose synced later from another device can still be written and read in the log.
create function public.close_medication_plan(p_plan_id uuid, p_remove boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  plan public.medication_plans%rowtype;
  ended_at timestamptz := statement_timestamp();
  final_status text := case when p_remove then 'INACTIVE' else 'COMPLETED' end;
begin
  if p_remove is null then raise exception 'invalid medication action' using errcode = '22023'; end if;

  select p.* into plan from public.medication_plans p
  where p.id = p_plan_id and private.can_edit_patient(p.patient_id)
  for update;

  if not found then raise exception 'medication plan unavailable' using errcode = '42501'; end if;
  if plan.tracking_ended_at is not null or plan.status = 'INACTIVE' then
    if plan.status = final_status then return; end if;
    raise exception 'medication plan already closed' using errcode = '23514';
  end if;
  if p_remove and private.medication_has_recorded_doses(plan.id) then
    raise exception 'MEDICATION_HAS_HISTORY' using errcode = '23514';
  end if;

  update public.medication_plans
  set status = final_status, tracking_ended_at = ended_at,
      alarm_enabled = false, remind_before = false
  where id = plan.id;

  -- Remove unused reminder placeholders. PostgreSQL rechecks the PENDING
  -- predicate if another transaction records the dose during this statement.
  delete from public.medication_logs l using public.medication_schedules s
  where l.schedule_id = s.id and s.plan_id = plan.id
    and l.status = 'PENDING' and l.taken_at is null
    and (p_remove or l.scheduled_date + l.scheduled_time >=
         (ended_at at time zone 'Asia/Ho_Chi_Minh'));
end;
$$;

-- An editor opened on another device before closing cannot reactivate reminders.
create function private.prevent_closed_medication_restart()
returns trigger language plpgsql set search_path = '' as $$
begin
  if old.tracking_ended_at is not null and
     (new.status is distinct from old.status or
      new.tracking_ended_at is distinct from old.tracking_ended_at or
      new.alarm_enabled or new.remind_before) then
    raise exception 'medication plan already closed' using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke all on function private.prevent_closed_medication_restart() from public, anon, authenticated;
create trigger prevent_closed_medication_restart before update on public.medication_plans
  for each row execute function private.prevent_closed_medication_restart();

revoke all on function public.medication_plan_can_remove(uuid),
  public.close_medication_plan(uuid,boolean) from public, anon;
grant execute on function public.medication_plan_can_remove(uuid),
  public.close_medication_plan(uuid,boolean) to authenticated;

notify pgrst, 'reload schema';
commit;
