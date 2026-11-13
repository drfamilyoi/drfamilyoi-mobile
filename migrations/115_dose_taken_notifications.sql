-- 115_dose_taken_notifications (DFOI-361, phần "Đã uống ___" Thịnh thêm 11/11)
--
-- Thành viên bấm "Đã uống" thì chủ nhóm / người chăm sóc của thành viên đó nhận "Đã uống {thuốc}" — mặt tích cực
-- của cảnh báo quên thuốc (039/069/080). App ghi thẳng medication_logs từ nhiều chỗ (S14, S25, màn chuông, hàng đợi
-- offline phát lại), nên điểm chung duy nhất là bảng này:
--
--   * trigger zz_dose_taken_by ghi taken_by = auth.uid() lúc dòng chuyển sang TAKEN (người bấm, có thể là người chăm
--     sóc bấm hộ — người đó không nhận thông báo của chính mình);
--   * claim_dose_taken_alerts() (service_role, cron `dose-taken` mỗi phút → BE /jobs/dose-taken) đánh dấu
--     taken_notified_at và trả một dòng mỗi (liều × người chăm sóc còn hiệu lực). Mỗi liều chỉ một lần: bỏ đánh dấu
--     rồi đánh dấu lại không gửi nữa. Liều offline đồng bộ muộn vẫn được gửi (taken_at trong 2 ngày).
--   * `push` = push_allowed(…, 'medication_reminders') (089): tắt "Nhắc uống thuốc" thì BE chỉ ghi hộp thư, không push.
--   * Rời nhóm thì dòng DOSE_TAKEN cũ biến mất khỏi hộp thư như MISSED_DOSE (095 family_notification_visible).
--
-- Mọi dòng TAKEN có sẵn được đánh dấu đã báo, nên lần chạy đầu không gửi lịch sử.
-- Chạy trước khi deploy BE có /jobs/dose-taken (thiếu 115 thì job lỗi 404 mỗi phút, không hại gì khác). App cũ vẫn
-- nhận được: push đi kênh `general` (có từ BE #86), bấm vào thì app cũ chỉ mở app.

alter table public.medication_logs add column if not exists taken_by uuid references public.users (id) on delete set null;
alter table public.medication_logs add column if not exists taken_notified_at timestamptz;

update public.medication_logs set taken_notified_at = coalesce(taken_at, now())
 where status = 'TAKEN' and taken_notified_at is null;

create index if not exists medication_logs_dose_taken_unsent
  on public.medication_logs (taken_at) where status = 'TAKEN' and taken_notified_at is null;

-- taken_by và taken_notified_at là của máy chủ. App ghi thẳng bảng này, nên nếu không khoá thì client có thể đặt lại
-- taken_notified_at = null trên liều của mình (job gửi lại mỗi phút: spam người chăm sóc) hoặc ghi taken_by là id
-- một người chăm sóc (người đó không nhận). Với client (current_user authenticated/anon — hàm là security invoker
-- nên current_user là vai của người gọi): taken_by chỉ đổi lúc chuyển sang TAKEN và luôn là auth.uid(),
-- taken_notified_at không đổi được (dòng mới luôn null). claim_dose_taken_alerts chạy với quyền chủ hàm nên ghi được.
create or replace function private.medication_logs_taken_by()
returns trigger
language plpgsql
set search_path = ''
as $fn$
declare
  v_client boolean := current_user in ('authenticated', 'anon');
  v_taken  boolean := new.status = 'TAKEN' and (tg_op = 'INSERT' or old.status is distinct from 'TAKEN');
begin
  if tg_op = 'INSERT' then
    if v_client then new.taken_notified_at := null; end if;
    new.taken_by := case when v_taken then auth.uid() else null end;
  else
    if v_client then new.taken_notified_at := old.taken_notified_at; end if;
    new.taken_by := case when v_taken then auth.uid() else old.taken_by end;
  end if;
  return new;
end;
$fn$;
revoke execute on function private.medication_logs_taken_by() from public, anon;
grant execute on function private.medication_logs_taken_by() to authenticated;

-- "zz": sau medication_logs_upper_status (058), nên đã thấy 'TAKEN' chữ hoa. Mọi cột, không chỉ status: chặn cả
-- update chỉ đụng taken_notified_at / taken_by.
drop trigger if exists zz_dose_taken_by on public.medication_logs;
create trigger zz_dose_taken_by before insert or update on public.medication_logs
  for each row execute function private.medication_logs_taken_by();

create or replace function public.claim_dose_taken_alerts()
returns table (
  log_id        uuid,
  patient_id    uuid,
  patient_name  text,
  caregiver_id  uuid,
  caregiver_fcm text,
  push          boolean,
  medicine      text,
  dosage        text,
  schedule_id   uuid,
  taken_hhmm    text
)
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  return query
  with claimed as (
    update public.medication_logs l
       set taken_notified_at = now()
      from public.medication_schedules s
      join public.medication_plans p on p.id = s.plan_id
     where l.schedule_id = s.id
       and l.status = 'TAKEN'
       and l.taken_notified_at is null
       and l.taken_at > now() - interval '2 days'
    returning l.id as c_log, l.schedule_id as c_schedule, l.taken_at as c_taken, l.taken_by as c_by,
              p.patient_id as c_patient, p.custom_medicine_name as c_medicine, p.commercial_drug_id as c_drug,
              p.dosage as c_dosage
  )
  select c.c_log,
         c.c_patient,
         coalesce(u_pat.full_name, 'Người thân')::text,
         fr.caregiver_id,
         u_cg.fcm_token::text,
         public.push_allowed(fr.caregiver_id, 'medication_reminders'),
         coalesce(c.c_medicine, cd.ten_thuoc, 'thuốc')::text,
         coalesce(c.c_dosage, '')::text,
         c.c_schedule,
         to_char(c.c_taken at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI')
    from claimed c
    join public.users u_pat on u_pat.id = c.c_patient
    join public.family_relationships fr on fr.patient_id = c.c_patient
    join public.users u_cg on u_cg.id = fr.caregiver_id
    left join public.commercial_drugs cd on cd.id = c.c_drug
   where fr.caregiver_id is distinct from c.c_by
     and fr.caregiver_id <> c.c_patient
     and u_cg.deleted_at is null
     and private.member_active(fr.caregiver_id, fr.patient_id);
end;
$fn$;
revoke execute on function public.claim_dose_taken_alerts() from public, anon, authenticated;
grant  execute on function public.claim_dose_taken_alerts() to service_role;

-- 095: rời nhóm thì cảnh báo về người thân biến mất khỏi hộp thư. DOSE_TAKEN cũng là thông tin sức khoẻ của người thân.
create or replace function private.family_notification_visible(p_type text, p_data jsonb) returns boolean
language plpgsql stable security definer set search_path = '' as $fn$
begin
  if p_type not in ('MISSED_DOSE', 'DOSE_TAKEN') then return true; end if;
  if coalesce(p_data->>'patientId', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
  return private.can_access_patient((p_data->>'patientId')::uuid);
end
$fn$;
revoke all on function private.family_notification_visible(text, jsonb) from public, anon;
grant execute on function private.family_notification_visible(text, jsonb) to authenticated;

-- Cron mỗi phút, chép lệnh của bookings-due (cùng BE, cùng X-Cron-Secret) như 109.
do $$
declare
  v_cmd text;
begin
  if not exists (select 1 from pg_namespace where nspname = 'cron') then
    raise notice 'không có pg_cron (môi trường test) — bỏ qua cron dose-taken';
    return;
  end if;
  execute $q$select replace(command, '/jobs/bookings/due', '/jobs/dose-taken') from cron.job where jobname = 'bookings-due'$q$
    into v_cmd;
  if v_cmd is null or v_cmd not like '%/jobs/dose-taken%' then
    raise exception 'không tìm thấy job bookings-due để chép lệnh — đặt cron dose-taken bằng tay';
  end if;
  perform cron.schedule('dose-taken', '* * * * *', v_cmd);
end $$;

-- Kiểm (SQL editor, sau khi chạy):
--   select count(*) from medication_logs where status = 'TAKEN' and taken_notified_at is null;   → 0 (ngay sau khi chạy)
--   select tgname from pg_trigger where tgname = 'zz_dose_taken_by';                              → 1 dòng
--   select jobname, schedule from cron.job where jobname = 'dose-taken';                          → '* * * * *'
--   has_function_privilege('authenticated', 'public.claim_dose_taken_alerts()', 'EXECUTE')        → false
--   Hành vi: scripts/payments/test115.mjs
