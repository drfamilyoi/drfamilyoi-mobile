-- 030 · Add heart rate and medication status to blood-pressure readings.
-- Apply after the vital_readings table exists. This supersedes the range
-- constraint from 029, so hosted projects may apply 030 directly.

begin;

alter table public.vital_readings
  add column if not exists heart_rate smallint,
  add column if not exists is_medication_taken boolean;

alter table public.vital_readings
  drop constraint if exists vital_readings_shape;

alter table public.vital_readings
  add constraint vital_readings_shape check (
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
  );

commit;

-- Existing BP rows keep heart_rate/is_medication_taken as null because no
-- medical value should be invented during migration. New app entries require
-- heart_rate; medication status remains explicitly optional.

-- Verification:
-- select column_name, data_type, is_nullable
--   from information_schema.columns
--  where table_schema = 'public'
--    and table_name = 'vital_readings'
--    and column_name in ('heart_rate', 'is_medication_taken');
