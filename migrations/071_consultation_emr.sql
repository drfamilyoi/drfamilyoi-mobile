-- 071_consultation_emr (DFOI-28: 242 BE, 243 app): the patient's EMR for the pharmacist of an ACTIVE session.
-- Called only by the backend (service_role) with p_actor = the verified JWT subject, like 065.
-- Refusals: 'not found: ...' (404), 'forbidden: ...' (403). Every success writes one emr_access_logs row.
-- Runs after 030, 031 (reads vital_readings.heart_rate / insulin_units). Re-runnable.

begin;

create table if not exists public.emr_access_logs (
  id uuid primary key default gen_random_uuid(),
  pharmacist_id uuid not null references public.users(id),
  patient_id uuid not null references public.users(id),
  session_id uuid not null references public.consultation_sessions(id),
  accessed_at timestamptz not null default now()
);
create index if not exists emr_access_logs_patient_idx on public.emr_access_logs (patient_id);
alter table public.emr_access_logs enable row level security;  -- no policies on purpose: service_role only
revoke all on public.emr_access_logs from public, anon, authenticated;

create or replace function public.consult_emr(p_actor uuid, p_session uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.consultation_sessions%rowtype;
  result jsonb;
begin
  select * into s from public.consultation_sessions where id = p_session;
  if not found then raise exception 'not found: session'; end if;
  if s.pharmacist_id is distinct from p_actor then raise exception 'forbidden: not the session pharmacist'; end if;
  if s.status is distinct from 'ACTIVE' then raise exception 'forbidden: session is not active'; end if;

  insert into public.emr_access_logs (pharmacist_id, patient_id, session_id)
  values (p_actor, s.patient_id, s.id);

  select jsonb_build_object(
    'patient', jsonb_build_object(
      'id', u.id, 'full_name', u.full_name, 'date_of_birth', hp.date_of_birth, 'gender', hp.gender,
      'blood_type', hp.blood_type, 'height_cm', hp.height_cm, 'weight_kg', hp.weight_kg),
    'allergies', case when jsonb_typeof(hp.medical_data -> 'allergies') = 'array' then hp.medical_data -> 'allergies' else '[]'::jsonb end,
    -- S10 writes medical_data.chronic, the health-record screen writes chronic_conditions: return both.
    'chronic_conditions',
      (case when jsonb_typeof(hp.medical_data -> 'chronic_conditions') = 'array' then hp.medical_data -> 'chronic_conditions' else '[]'::jsonb end)
      || (case when jsonb_typeof(hp.medical_data -> 'chronic') = 'array' then hp.medical_data -> 'chronic' else '[]'::jsonb end),
    'vitals', coalesce((
      select jsonb_agg(jsonb_build_object(
        'metric_type', v.metric_type, 'systolic', v.systolic, 'diastolic', v.diastolic,
        'heart_rate', v.heart_rate, 'glucose_value', v.glucose_value, 'glucose_context', v.glucose_context,
        'insulin_units', v.insulin_units, 'measured_at', v.measured_at) order by v.metric_type)
      from (select distinct on (metric_type) * from public.vital_readings
            where user_id = s.patient_id order by metric_type, measured_at desc) v), '[]'::jsonb),
    'medications', coalesce((
      select jsonb_agg(jsonb_build_object(
        'name', m.name, 'dosage', m.dosage, 'instructions', m.instructions, 'times', m.times) order by m.name)
      from (select coalesce(p.custom_medicine_name, d.ten_thuoc) as name, p.dosage, p.instructions,
                   coalesce((select jsonb_agg(to_char(ms.reminder_time, 'HH24:MI') order by ms.reminder_time)
                             from public.medication_schedules ms where ms.plan_id = p.id), '[]'::jsonb) as times
            from public.medication_plans p
            left join public.commercial_drugs d on d.id = p.commercial_drug_id
            where p.patient_id = s.patient_id and p.status = 'ACTIVE'
              and (now() at time zone 'Asia/Ho_Chi_Minh')::date between p.start_date and p.end_date) m), '[]'::jsonb)
  ) into result
  from public.users u
  left join public.health_profiles hp on hp.user_id = u.id
  where u.id = s.patient_id;

  if result is null then raise exception 'not found: patient'; end if;
  return result;
end $$;

revoke execute on function public.consult_emr(uuid, uuid) from public, anon, authenticated;
grant execute on function public.consult_emr(uuid, uuid) to service_role;

notify pgrst, 'reload schema';
commit;

-- Check (SQL editor, as postgres):
select has_function_privilege('authenticated', 'public.consult_emr(uuid,uuid)', 'EXECUTE') as authenticated_can, -- false
       has_function_privilege('service_role', 'public.consult_emr(uuid,uuid)', 'EXECUTE') as service_role_can;  -- true
select relrowsecurity, (select count(*) from pg_policies where tablename = 'emr_access_logs') as policies
  from pg_class where oid = 'public.emr_access_logs'::regclass;                                                -- true, 0
