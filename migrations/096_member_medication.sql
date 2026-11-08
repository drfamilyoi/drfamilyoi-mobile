-- 096 · Chủ nhóm thêm thuốc cho thành viên.
--
-- medication_plans/schedules/logs đã cho chủ nhóm ghi qua private.can_edit_patient (005, 043, 073).
-- Còn thiếu hai thứ đọc: health_profiles chỉ own-row (001), nên chủ nhóm không có giờ ăn để xếp lịch
-- theo bữa, và BE không đối chiếu được dị ứng của đúng người đang nhận thuốc. Hai hàm dưới đây trả
-- đúng phần đó, không mở policy cả hàng (ngày sinh, cân nặng... vẫn riêng tư).
--
-- Sai quyền là 42501: PostgREST trả 403, BE trả 403 thay vì coi như lỗi kiểm tra.
-- Chạy sau 095, trước khi deploy BE có patientId và trước khi cài bản app có nó. Chạy lại được.
-- Kiểm: scripts/family/test096.sql.

begin;

create or replace function public.member_meal_times(p_member uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if not private.can_edit_patient(p_member) then
    raise exception 'forbidden: cannot edit this member' using errcode = '42501';
  end if;
  return (select jsonb_build_object('breakfast_time', h.breakfast_time,
                                    'lunch_time', h.lunch_time,
                                    'dinner_time', h.dinner_time)
            from public.health_profiles h where h.user_id = p_member);
end;
$fn$;

create or replace function public.member_medical_data(p_member uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if not private.can_edit_patient(p_member) then
    raise exception 'forbidden: cannot edit this member' using errcode = '42501';
  end if;
  return (select h.medical_data from public.health_profiles h where h.user_id = p_member);
end;
$fn$;

revoke all on function public.member_meal_times(uuid) from public, anon;
revoke all on function public.member_medical_data(uuid) from public, anon;
grant execute on function public.member_meal_times(uuid) to authenticated;
grant execute on function public.member_medical_data(uuid) to authenticated;

commit;

-- Kiểm: 2 dòng, cả hai security definer.
-- select proname, prosecdef from pg_proc where proname in ('member_meal_times', 'member_medical_data');
