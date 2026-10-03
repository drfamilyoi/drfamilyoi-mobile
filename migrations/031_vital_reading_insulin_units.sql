-- 031 · Optionally record insulin units with blood-glucose readings.
-- Apply after 030_vital_reading_bp_details.sql.

begin;

alter table public.vital_readings
  add column if not exists insulin_units numeric(6,2);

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
      and glucose_context is null
      and insulin_units is null)
    or
    (metric_type = 'blood_glucose'
      and systolic is null
      and diastolic is null
      and heart_rate is null
      and is_medication_taken is null
      and glucose_value between 1.0 and 60.0
      and glucose_context in ('fasting', 'two_hours_after_meal', 'random')
      and (insulin_units is null or insulin_units between 0.01 and 1000.00))
  );

commit;

-- Blank insulin input remains null. The numeric range is an input/storage
-- guard only and must not be presented as dosing advice.

-- Verification:
-- select column_name, data_type, numeric_precision, numeric_scale, is_nullable
--   from information_schema.columns
--  where table_schema = 'public'
--    and table_name = 'vital_readings'
--    and column_name = 'insulin_units';
