-- 032 · DFOI-39 patient/caregiver home dashboard
--
-- Apply manually in the Supabase SQL Editor after migrations 001–031.
-- This focused migration restores family_relationships RLS, installs the
-- medication policies required by the dashboard, returns every scheduled dose
-- for a Vietnam-local calendar day, and marks a dose taken idempotently.

begin;

create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated;

create or replace function private.can_access_patient(p_patient uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select p_patient is not null and auth.uid() is not null and (
    p_patient = auth.uid()
    or exists (
      select 1
      from public.family_relationships fr
      where fr.patient_id = p_patient
        and fr.caregiver_id = auth.uid()
    )
  );
$fn$;

create or replace function private.can_edit_patient(p_patient uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select p_patient is not null and auth.uid() is not null and (
    p_patient = auth.uid()
    or exists (
      select 1
      from public.family_relationships fr
      where fr.patient_id = p_patient
        and fr.caregiver_id = auth.uid()
        and fr.can_edit is true
    )
  );
$fn$;

create or replace function private.plan_patient(p_plan uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $fn$
  select mp.patient_id
  from public.medication_plans mp
  where mp.id = p_plan;
$fn$;

create or replace function private.schedule_patient(p_schedule uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $fn$
  select mp.patient_id
  from public.medication_schedules ms
  join public.medication_plans mp on mp.id = ms.plan_id
  where ms.id = p_schedule;
$fn$;

revoke all on function private.can_access_patient(uuid) from public;
revoke all on function private.can_edit_patient(uuid) from public;
revoke all on function private.plan_patient(uuid) from public;
revoke all on function private.schedule_patient(uuid) from public;
revoke all on function private.can_access_patient(uuid) from anon;
revoke all on function private.can_edit_patient(uuid) from anon;
revoke all on function private.plan_patient(uuid) from anon;
revoke all on function private.schedule_patient(uuid) from anon;
grant execute on function private.can_access_patient(uuid) to authenticated;
grant execute on function private.can_edit_patient(uuid) to authenticated;
grant execute on function private.plan_patient(uuid) to authenticated;
grant execute on function private.schedule_patient(uuid) to authenticated;

-- A patient may currently belong to at most one caregiver group.
create unique index if not exists family_relationships_one_group_per_patient
  on public.family_relationships (patient_id)
  where patient_id is not null;
create index if not exists family_relationships_caregiver_id_idx
  on public.family_relationships (caregiver_id);
create index if not exists family_relationships_patient_id_idx
  on public.family_relationships (patient_id);
create index if not exists medication_plans_patient_active_dates_idx
  on public.medication_plans (patient_id, status, start_date, end_date);
create index if not exists medication_schedules_plan_id_idx
  on public.medication_schedules (plan_id);
create index if not exists medication_logs_schedule_date_time_idx
  on public.medication_logs (schedule_id, scheduled_date, scheduled_time);
create unique index if not exists medication_logs_one_per_dose
  on public.medication_logs (schedule_id, scheduled_date, scheduled_time);

-- Keep relationship identity immutable and prevent a patient from granting
-- themselves edit permission through a broad UPDATE policy. SQL Editor and the
-- service role remain available for deliberate administrative repair.
create or replace function private.guard_family_relationship_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if auth.uid() is null or auth.role() = 'service_role' then
    return new;
  end if;

  if new.id is distinct from old.id
     or new.created_at is distinct from old.created_at
     or new.caregiver_id is distinct from old.caregiver_id
     or new.patient_id is distinct from old.patient_id then
    raise exception using errcode = '42501',
      message = 'Family relationship identity cannot be changed.';
  end if;

  if auth.uid() = old.patient_id
     and (new.relationship is distinct from old.relationship
          or new.can_edit is distinct from old.can_edit) then
    raise exception using errcode = '42501',
      message = 'Patients may only update their leave request.';
  end if;

  if auth.uid() <> old.caregiver_id and auth.uid() <> old.patient_id then
    raise exception using errcode = '42501', message = 'Not authorized.';
  end if;
  return new;
end;
$fn$;

drop trigger if exists guard_family_relationship_update
  on public.family_relationships;
create trigger guard_family_relationship_update
before update on public.family_relationships
for each row execute function private.guard_family_relationship_update();

revoke all on function private.guard_family_relationship_update() from public;
revoke all on function private.guard_family_relationship_update() from anon;

alter table public.family_relationships enable row level security;

drop policy if exists "family read own side" on public.family_relationships;
create policy "family read own side" on public.family_relationships
  for select to authenticated
  using (auth.uid() = caregiver_id or auth.uid() = patient_id);

drop policy if exists "family insert by patient" on public.family_relationships;
create policy "family insert by patient" on public.family_relationships
  for insert to authenticated
  with check (auth.uid() = patient_id and caregiver_id <> patient_id);

drop policy if exists "family update own side" on public.family_relationships;
create policy "family update own side" on public.family_relationships
  for update to authenticated
  using (auth.uid() = caregiver_id or auth.uid() = patient_id)
  with check (auth.uid() = caregiver_id or auth.uid() = patient_id);

drop policy if exists "family update by patient" on public.family_relationships;
drop policy if exists "family delete own side" on public.family_relationships;
create policy "family delete own side" on public.family_relationships
  for delete to authenticated
  using (auth.uid() = caregiver_id or auth.uid() = patient_id);

-- Harden the existing family RPC while preserving its public signature.
create or replace function public.force_add_family_member(
  caregiver_uuid uuid,
  patient_uuid uuid,
  rel text
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if auth.uid() is null or caregiver_uuid <> auth.uid() then
    raise exception using errcode = '42501', message = 'Not authorized.';
  end if;
  if patient_uuid is null or patient_uuid = caregiver_uuid then
    raise exception using errcode = '22023', message = 'Invalid patient.';
  end if;
  if not exists (select 1 from public.users u where u.id = patient_uuid and u.deleted_at is null) then
    raise exception using errcode = '22023', message = 'Patient not found.';
  end if;
  if (select count(*) from public.family_relationships fr where fr.caregiver_id = caregiver_uuid) >= 6 then
    raise exception using errcode = '23514', message = 'Family group is full.';
  end if;
  insert into public.family_relationships
    (caregiver_id, patient_id, relationship, can_edit)
  values
    (caregiver_uuid, patient_uuid, nullif(btrim(rel), ''), false);
exception
  when unique_violation then
    raise exception using errcode = '23505', message = 'Patient already belongs to a family group.';
end;
$fn$;

-- Members may see the people in their own group; unrelated callers may not
-- enumerate a group merely by guessing its caregiver UUID.
create or replace function public.get_family_group_members(cg_id uuid)
returns table (
  rel_id uuid,
  caregiver_id uuid,
  patient_id uuid,
  relationship character varying,
  can_edit boolean,
  created_at timestamp with time zone,
  patient_email character varying,
  patient_full_name character varying,
  patient_avatar_url character varying,
  leave_requested boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if auth.uid() is null or not (
    auth.uid() = cg_id
    or exists (
      select 1 from public.family_relationships own_membership
      where own_membership.caregiver_id = cg_id
        and own_membership.patient_id = auth.uid()
    )
  ) then
    raise exception using errcode = '42501', message = 'Not authorized.';
  end if;

  return query
  select fr.id, fr.caregiver_id, fr.patient_id, fr.relationship, fr.can_edit,
         fr.created_at, u.email, u.full_name, u.avatar_url,
         coalesce(fr.leave_requested, false)
  from public.family_relationships fr
  join public.users u on u.id = fr.patient_id
  where fr.caregiver_id = cg_id
  order by u.full_name, fr.created_at;
end;
$fn$;

revoke all on function public.force_add_family_member(uuid, uuid, text) from public;
revoke all on function public.get_family_group_members(uuid) from public;
revoke all on function public.force_add_family_member(uuid, uuid, text) from anon;
revoke all on function public.get_family_group_members(uuid) from anon;
grant execute on function public.force_add_family_member(uuid, uuid, text) to authenticated;
grant execute on function public.get_family_group_members(uuid) to authenticated;

alter table public.medication_plans enable row level security;
alter table public.medication_schedules enable row level security;
alter table public.medication_logs enable row level security;

drop policy if exists "plans read accessible" on public.medication_plans;
create policy "plans read accessible" on public.medication_plans
  for select to authenticated using (private.can_access_patient(patient_id));
drop policy if exists "plans write editable" on public.medication_plans;
create policy "plans write editable" on public.medication_plans
  for all to authenticated
  using (private.can_edit_patient(patient_id))
  with check (private.can_edit_patient(patient_id));

drop policy if exists "schedules read accessible" on public.medication_schedules;
create policy "schedules read accessible" on public.medication_schedules
  for select to authenticated
  using (private.can_access_patient(private.plan_patient(plan_id)));
drop policy if exists "schedules write editable" on public.medication_schedules;
create policy "schedules write editable" on public.medication_schedules
  for all to authenticated
  using (private.can_edit_patient(private.plan_patient(plan_id)))
  with check (private.can_edit_patient(private.plan_patient(plan_id)));

drop policy if exists "logs read accessible" on public.medication_logs;
create policy "logs read accessible" on public.medication_logs
  for select to authenticated
  using (private.can_access_patient(private.schedule_patient(schedule_id)));
drop policy if exists "logs write editable" on public.medication_logs;
create policy "logs write editable" on public.medication_logs
  for all to authenticated
  using (private.can_edit_patient(private.schedule_patient(schedule_id)))
  with check (private.can_edit_patient(private.schedule_patient(schedule_id)));

grant select, insert, update, delete on public.family_relationships to authenticated;
grant select, insert, update, delete on public.medication_plans to authenticated;
grant select, insert, update, delete on public.medication_schedules to authenticated;
grant select, insert, update, delete on public.medication_logs to authenticated;

drop function if exists public.get_accessible_patients();
create function public.get_accessible_patients()
returns table (
  patient_id uuid,
  display_name text,
  avatar_url text,
  relationship text,
  can_edit boolean,
  is_self boolean
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select u.id as patient_id,
         coalesce(nullif(u.full_name, ''), u.email)::text as display_name,
         u.avatar_url::text as avatar_url,
         'Bản thân'::text as relationship,
         true as can_edit,
         true as is_self
  from public.users u
  where u.id = auth.uid() and u.deleted_at is null
  union all
  select u.id as patient_id,
         coalesce(nullif(u.full_name, ''), u.email)::text as display_name,
         u.avatar_url::text as avatar_url,
         fr.relationship::text as relationship,
         fr.can_edit as can_edit,
         false as is_self
  from public.family_relationships fr
  join public.users u on u.id = fr.patient_id
  where fr.caregiver_id = auth.uid()
    and fr.patient_id <> auth.uid()
    and u.deleted_at is null
  order by is_self desc, display_name;
$fn$;

drop function if exists public.get_daily_medication_timeline(uuid, date);
create function public.get_daily_medication_timeline(
  p_patient_id uuid,
  p_date date default null
)
returns table (
  schedule_id uuid,
  patient_id uuid,
  scheduled_date date,
  scheduled_time time without time zone,
  medicine_name text,
  dosage text,
  instructions text,
  log_id uuid,
  log_status text,
  taken_at timestamp with time zone,
  can_edit boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  v_date date := coalesce(p_date, (now() at time zone 'Asia/Ho_Chi_Minh')::date);
begin
  if not private.can_access_patient(p_patient_id) then
    raise exception using errcode = '42501', message = 'Not authorized for this patient.';
  end if;

  return query
  select ms.id, mp.patient_id, v_date, ms.reminder_time,
         coalesce(nullif(mp.custom_medicine_name, ''), cd.ten_thuoc, 'Thuốc chưa đặt tên')::text,
         mp.dosage::text, mp.instructions::text,
         ml.id, ml.status::text, ml.taken_at,
         private.can_edit_patient(p_patient_id)
  from public.medication_plans mp
  join public.medication_schedules ms on ms.plan_id = mp.id
  left join public.commercial_drugs cd on cd.id = mp.commercial_drug_id
  left join public.medication_logs ml
    on ml.schedule_id = ms.id
   and ml.scheduled_date = v_date
   and ml.scheduled_time = ms.reminder_time
  where mp.patient_id = p_patient_id
    and upper(coalesce(mp.status, 'ACTIVE')) = 'ACTIVE'
    and v_date between mp.start_date and mp.end_date
  order by ms.reminder_time, ms.id;
end;
$fn$;

drop function if exists public.mark_medication_taken(uuid, date);
create function public.mark_medication_taken(
  p_schedule_id uuid,
  p_scheduled_date date default null
)
returns table (
  log_id uuid,
  log_status text,
  taken_at timestamp with time zone
)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_date date := coalesce(p_scheduled_date, (now() at time zone 'Asia/Ho_Chi_Minh')::date);
  v_patient uuid;
  v_time time without time zone;
begin
  select mp.patient_id, ms.reminder_time
    into v_patient, v_time
  from public.medication_schedules ms
  join public.medication_plans mp on mp.id = ms.plan_id
  where ms.id = p_schedule_id
    and upper(coalesce(mp.status, 'ACTIVE')) = 'ACTIVE'
    and v_date between mp.start_date and mp.end_date;

  if v_patient is null or not private.can_edit_patient(v_patient) then
    raise exception using errcode = '42501', message = 'Not authorized to update this dose.';
  end if;

  return query
  insert into public.medication_logs
    (schedule_id, scheduled_date, scheduled_time, status, taken_at)
  values
    (p_schedule_id, v_date, v_time, 'TAKEN', now())
  on conflict (schedule_id, scheduled_date, scheduled_time)
  do update set status = 'TAKEN', taken_at = coalesce(public.medication_logs.taken_at, excluded.taken_at)
  returning public.medication_logs.id,
            public.medication_logs.status::text,
            public.medication_logs.taken_at;
end;
$fn$;

revoke all on function public.get_accessible_patients() from public;
revoke all on function public.get_daily_medication_timeline(uuid, date) from public;
revoke all on function public.mark_medication_taken(uuid, date) from public;
revoke all on function public.get_accessible_patients() from anon;
revoke all on function public.get_daily_medication_timeline(uuid, date) from anon;
revoke all on function public.mark_medication_taken(uuid, date) from anon;
grant execute on function public.get_accessible_patients() to authenticated;
grant execute on function public.get_daily_medication_timeline(uuid, date) to authenticated;
grant execute on function public.mark_medication_taken(uuid, date) to authenticated;

comment on function public.get_accessible_patients() is
  'DFOI-39: signed-in user plus patients directly linked to them as caregiver.';
comment on function public.get_daily_medication_timeline(uuid, date) is
  'DFOI-39: complete active schedule for one accessible patient and Vietnam-local day, including doses without logs.';
comment on function public.mark_medication_taken(uuid, date) is
  'DFOI-39: authorized idempotent upsert of TAKEN and taken_at for one scheduled dose.';
comment on index public.family_relationships_one_group_per_patient is
  'Current family model: one caregiver group per patient; caregivers may still be patients elsewhere.';
comment on index public.medication_logs_one_per_dose is
  'Prevents duplicate medication logs for the same schedule/date/time.';

commit;
