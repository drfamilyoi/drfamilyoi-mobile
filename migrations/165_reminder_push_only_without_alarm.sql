-- 165 · DFOI-486 / DFOI-416: một liều chỉ một lời nhắc.
--
-- Thuốc bật "Chuông báo thức" (S19, medication_plans.alarm_enabled) đã có chuông native trên máy người uống
-- (thông báo nổi, hoặc màn chuông toàn màn hình khi máy khoá — DFOI-486), nên push MEDICATION_REMINDER của
-- /jobs/reminders là lời nhắc thứ hai cho cùng một liều. Từ 165, push chỉ còn cho thuốc TẮT chuông — đúng
-- câu S19 hứa: "Đã tắt: không có chuông, chỉ còn thông báo nhắc khi có mạng."
--
-- Chỉ đổi điều kiện cuối (ai được push). Dòng medication_logs PENDING vẫn được tạo cho mọi liều như trước —
-- job missed-doses / dose-taken cần chúng. Không đổi chữ ký hàm: không cần deploy BE, BE cũ chạy như cũ.
-- Thân hàm lấy từ live 03/12/2026.
--
-- Giới hạn đã biết: chuông native chỉ hẹn trên máy người uống (MedicationTasks.armsHere). Thuốc chủ nhóm vừa
-- thêm cho thành viên mà máy thành viên chưa mở app để đồng bộ thì liều đó không có lời nhắc nào.
--
-- Gỡ: chạy lại hàm này không có dòng `and not p.alarm_enabled`.

create or replace function public.claim_due_reminders(p_window_minutes integer default 15)
returns table(log_id uuid, patient_id uuid, fcm_token text, medicine text, dosage text, due_date date,
              due_time time without time zone)
language plpgsql
set search_path to ''
as $function$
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
    and u.deleted_at is null
    -- DFOI-486: the native alarm is this dose's reminder; a push would be a second one.
    and not p.alarm_enabled;
end;
$function$;

-- Quyền giữ nguyên (create or replace không đổi grant): chỉ service_role.
revoke all on function public.claim_due_reminders(integer) from public, anon, authenticated;
grant execute on function public.claim_due_reminders(integer) to service_role;

-- Kiểm: liều tới hạn trong 15 phút qua sẽ được push — chỉ thuốc tắt chuông (đọc, không tạo log):
--   select p.alarm_enabled, count(*)
--   from public.medication_schedules s join public.medication_plans p on p.id = s.plan_id
--   where p.status = 'ACTIVE' group by 1;
--   select position('not p.alarm_enabled' in pg_get_functiondef('public.claim_due_reminders(integer)'::regprocedure)) > 0;
