-- 027 · Timestamped blood-pressure and blood-glucose readings.
-- Apply manually in the hosted Supabase SQL editor before device testing.

begin;

create table if not exists public.vital_readings (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  metric_type text not null check (metric_type in ('blood_pressure', 'blood_glucose')),
  systolic smallint,
  diastolic smallint,
  heart_rate smallint,
  is_medication_taken boolean,
  glucose_value numeric(4,1),
  glucose_context text,
  measured_at timestamptz not null,
  note text check (note is null or char_length(note) <= 500),
  created_at timestamptz not null default now(),
  constraint vital_readings_shape check (
    (metric_type = 'blood_pressure'
      and systolic between 20 and 300
      and diastolic between 15 and 250
      and systolic > diastolic
      and (heart_rate is null or heart_rate between 15 and 300)
      and glucose_value is null
      and glucose_context is null)
    or
    (metric_type = 'blood_glucose'
      and systolic is null
      and diastolic is null
      and heart_rate is null
      and is_medication_taken is null
      and glucose_value between 1.0 and 60.0
      and glucose_context in ('fasting', 'two_hours_after_meal', 'random'))
  )
);

create index if not exists vital_readings_user_metric_measured_idx
  on public.vital_readings (user_id, metric_type, measured_at desc);

alter table public.vital_readings enable row level security;

drop policy if exists "vital readings select own" on public.vital_readings;
create policy "vital readings select own" on public.vital_readings
  for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "vital readings insert own" on public.vital_readings;
create policy "vital readings insert own" on public.vital_readings
  for insert to authenticated
  with check (user_id = (select auth.uid()));

drop policy if exists "vital readings update own" on public.vital_readings;
create policy "vital readings update own" on public.vital_readings
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "vital readings delete own" on public.vital_readings;
create policy "vital readings delete own" on public.vital_readings
  for delete to authenticated
  using (user_id = (select auth.uid()));

commit;

-- Verification:
-- select tablename, rowsecurity from pg_tables
--  where schemaname = 'public' and tablename = 'vital_readings';
-- select policyname, cmd, roles from pg_policies
--  where schemaname = 'public' and tablename = 'vital_readings';
