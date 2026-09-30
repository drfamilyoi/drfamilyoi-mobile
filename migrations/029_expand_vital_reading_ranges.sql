-- 029 · Allow extreme but measurable vital readings without losing them.
-- Apply after the vital_readings table migration.

begin;

alter table public.vital_readings
  drop constraint if exists vital_readings_shape;

alter table public.vital_readings
  add constraint vital_readings_shape check (
    (metric_type = 'blood_pressure'
      and systolic between 20 and 300
      and diastolic between 10 and 250
      and systolic > diastolic
      and glucose_value is null
      and glucose_context is null)
    or
    (metric_type = 'blood_glucose'
      and systolic is null
      and diastolic is null
      and glucose_value between 0.1 and 60.0
      and glucose_context in ('fasting', 'two_hours_after_meal', 'random'))
  );

commit;

-- Verification:
-- select conname, pg_get_constraintdef(oid)
--   from pg_constraint
--  where conrelid = 'public.vital_readings'::regclass
--    and conname = 'vital_readings_shape';
