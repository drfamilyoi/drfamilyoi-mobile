-- 070 · Dược sĩ bị tạm ngưng không vào ca được (DFOI-26 AC3, UC-85).
--
-- Trước đây chỉ nút ở p11 bị khoá; PATCH thẳng pharmacist_profiles.on_duty = true của một dược
-- sĩ đang suspended vẫn thành công (018 mở cột on_duty cho chủ hồ sơ). Trigger này chặn ở máy
-- chủ:
--   * vừa bị tạm ngưng (suspended false -> true): tự ra ca (on_duty := false);
--   * đang tạm ngưng mà đặt on_duty = true: lỗi 42501, PostgREST trả 403, công tắc giữ Ngoài ca.
--
-- Chạy lại được: create or replace / drop trigger if exists. Chạy sau 013 + 018.
begin;

create or replace function public.guard_on_duty_suspended()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.suspended and not old.suspended then
    new.on_duty := false;
  elsif new.on_duty and new.suspended then
    raise exception 'forbidden: suspended pharmacist cannot go on duty' using errcode = '42501';
  end if;
  return new;
end $$;

drop trigger if exists pharmacist_profiles_guard_on_duty on public.pharmacist_profiles;
create trigger pharmacist_profiles_guard_on_duty
  before update of on_duty, suspended on public.pharmacist_profiles
  for each row execute function public.guard_on_duty_suspended();

-- Sửa một lần: hàng đã vừa tạm ngưng vừa đang trong ca từ trước khi có trigger.
update public.pharmacist_profiles set on_duty = false where suspended and on_duty;

commit;

-- Kiểm tra (đọc, không sửa dữ liệu):
--   select tgname, tgenabled from pg_trigger
--    where tgrelid = 'public.pharmacist_profiles'::regclass and tgname = 'pharmacist_profiles_guard_on_duty';
--   -- 1 dòng, tgenabled = 'O'
--   select count(*) from public.pharmacist_profiles where suspended and on_duty;
--   -- 0
