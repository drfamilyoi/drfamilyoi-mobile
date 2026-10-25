-- 080 · Chủ nhóm tự chọn sau bao nhiêu phút trễ thì được báo bỏ liều (DFOI-311). Chạy SAU 073.
--
-- family_groups.missed_dose_alert_minutes: 10–119 phút, mặc định 30 (như cũ). Chủ nhóm sửa thẳng
-- qua PostgREST: policy "groups host" đã có, chỉ cần grant UPDATE đúng cột này.
--
-- claim_missed_dose_alerts khác 073 hai điểm:
--   1. Ngưỡng của từng liều = mốc của nhóm người uống đang tham gia; không ở nhóm nào thì
--      p_overdue_minutes (BE gửi 30).
--   2. Cận dưới (069) thành ngưỡng + 90 phút thay cho 2 giờ cứng: mốc 119 phút mà cận vẫn 2 giờ
--      thì chỉ còn 1 phút để cron 5 phút bắt kịp. Mốc 30 vẫn ra đúng 2 giờ như trước.
-- Chữ ký, cột trả về, quyền: y hệt 073. Chạy lại được.

begin;

alter table public.family_groups
  add column if not exists missed_dose_alert_minutes integer not null default 30;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'family_groups_missed_dose_alert_minutes_check') then
    alter table public.family_groups
      add constraint family_groups_missed_dose_alert_minutes_check
      check (missed_dose_alert_minutes between 10 and 119);
  end if;
end $$;

grant update (missed_dose_alert_minutes) on public.family_groups to authenticated;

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
security definer
set search_path = ''
as $fn$
declare
  v_now   timestamp := (now() at time zone 'Asia/Ho_Chi_Minh');
begin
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
      cross join lateral (
        select coalesce(
          (select min(g.missed_dose_alert_minutes)
             from public.family_relationships fr
             join public.family_groups g on g.id = fr.group_id
            where fr.patient_id = p.patient_id),
          p_overdue_minutes) as minutes
      ) t
     where l.schedule_id = s.id
       and l.status = 'PENDING'
       and p.status = 'ACTIVE'
       and (l.scheduled_date + l.scheduled_time) <= v_now - make_interval(mins => t.minutes)
       and l.alerted_at is null
       and (l.scheduled_date + l.scheduled_time) > v_now - make_interval(mins => t.minutes + 90)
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
    and u_cg.deleted_at is null
    and private.member_active(fr.caregiver_id, fr.patient_id);
end;
$fn$;
revoke execute on function public.claim_missed_dose_alerts(integer) from public, anon, authenticated;
grant  execute on function public.claim_missed_dose_alerts(integer) to service_role;

notify pgrst, 'reload schema';
commit;

-- Kiểm sau khi chạy: mọi nhóm cũ = 30; chủ nhóm sửa được cột; hàm vẫn chỉ service_role gọi.
select count(*) filter (where missed_dose_alert_minutes <> 30) as groups_not_30 -- 0 ngay sau khi chạy
  from public.family_groups;
select has_column_privilege('authenticated', 'public.family_groups', 'missed_dose_alert_minutes', 'UPDATE') as host_can_update, -- true
       has_function_privilege('authenticated', 'public.claim_missed_dose_alerts(integer)', 'EXECUTE') as authenticated_can; -- false
