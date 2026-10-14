-- 069 · Chặn cận dưới cho claim_missed_dose_alerts (DFOI-44 / DFOI-294). Chạy SAU 039.
--
-- Khác 039 đúng một điều kiện: chỉ nhận liều trễ từ p_overdue_minutes tới 2 giờ. Không có cận
-- dưới thì lần chạy đầu của job `POST /jobs/missed-doses` lật ~224 dòng PENDING cũ (từ 06/10)
-- sang MISSED và push "trễ 11520 phút". Chữ ký, cột trả về, quyền: y hệt 039.
--
-- Chạy trước khi đặt pg_cron `missed-doses`. Chạy lại được (create or replace giữ nguyên grant, không có khoảng hở drop).

begin;

alter table public.medication_logs
  add column if not exists alerted_at timestamp with time zone;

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
  -- Cận trên 2 giờ mà p_overdue_minutes >= 120 thì cửa sổ rỗng, không báo lỗi: chặn từ đầu.
  if p_overdue_minutes >= 120 then
    raise exception 'invalid: p_overdue_minutes must be < 120';
  end if;

  return query
  with missed_claimed as (
    update public.medication_logs l
       set status = 'MISSED',
           alerted_at = now()
      from public.medication_schedules s
      join public.medication_plans p on p.id = s.plan_id
     where l.schedule_id = s.id
       and l.status = 'PENDING'
       and p.status = 'ACTIVE' -- kế hoạch đã ngưng thì không báo trễ
       and (l.scheduled_date + l.scheduled_time) <= v_now - make_interval(mins => p_overdue_minutes)
       and l.alerted_at is null
       -- Liều trễ quá 2 giờ thì để nguyên PENDING: push báo trễ hàng giờ sau chỉ là nhiễu, và job
       -- ngừng chạy một thời gian cũng không được lật cả lịch sử cũ sang MISSED (live đang có ~224
       -- dòng PENDING từ 06/10).
       and (l.scheduled_date + l.scheduled_time) > v_now - interval '2 hours'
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

notify pgrst, 'reload schema';
commit;

-- Kiểm sau khi chạy: chỉ service_role gọi được; liều cũ hơn 2 giờ không bị đụng tới.
select has_function_privilege('authenticated', 'public.claim_missed_dose_alerts(integer)', 'EXECUTE') as authenticated_can, -- false
       has_function_privilege('service_role', 'public.claim_missed_dose_alerts(integer)', 'EXECUTE') as service_role_can;   -- true
select count(*) as pending_older_than_2h_untouched -- giữ nguyên số này sau khi job chạy lần đầu
  from public.medication_logs
 where status = 'PENDING' and alerted_at is null
   and (scheduled_date + scheduled_time) <= (now() at time zone 'Asia/Ho_Chi_Minh') - interval '2 hours';
