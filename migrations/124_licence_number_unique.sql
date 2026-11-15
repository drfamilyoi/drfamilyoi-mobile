-- 124_licence_number_unique.sql — fix #3 (Huy, 13/11/2026). ĐÃ CHẠY trên live 13/11/2026 dưới tên 118
-- (đổi sang 124 vì 118 trùng với 118_application_precheck của DFOI-336). Chạy lại được (create or replace).
--
-- Một số CCHN chỉ thuộc một người. `licence_number_available(p_number)` (authenticated) trả false khi số đó (bỏ khoảng
-- trắng, chữ hoa — dạng BE lưu) đã nằm ở hồ sơ dược sĩ chưa bị từ chối hoặc hồ sơ hành nghề đã duyệt của **người
-- khác**. Số bắt đầu bằng `TEST` (vd. TEST-0001) luôn được nhận — để QA nộp hồ sơ thử nhiều lần.
-- P03 gọi để báo ngay trên ô "Số CCHN"; BE `POST /api/v1/pharmacist-applications` kiểm lại bằng service_role
-- (409 `licence number already registered`).
--
-- Không thêm unique index: dữ liệu thử có thể đã trùng, và hồ sơ bị từ chối được nộp lại cùng số.
-- Chạy được trước hay sau BE/app (app thiếu hàm thì bỏ qua bước kiểm, BE vẫn kiểm).

begin;

create or replace function public.licence_number_available(p_number text)
returns boolean
language sql stable security definer set search_path = '' as $$
  with n as (select upper(regexp_replace(coalesce(p_number, ''), '\s', '', 'g')) as v)
  select (select v from n) like 'TEST%'
      or not exists (
        select 1 from public.pharmacist_applications a, n
         where a.status <> 'REJECTED'
           and a.user_id is distinct from auth.uid()
           and upper(regexp_replace(a.licence_number, '\s', '', 'g')) = n.v)
     and not exists (
        select 1 from public.pharmacist_profiles p, n
         where p.user_id is distinct from auth.uid()
           and upper(regexp_replace(p.licence_number, '\s', '', 'g')) = n.v);
$$;

revoke execute on function public.licence_number_available(text) from public, anon;
grant  execute on function public.licence_number_available(text) to authenticated, service_role;

commit;

-- Kiểm (SQL editor — không có auth.uid(), nên mọi hồ sơ đều tính là "của người khác"):
--   select public.licence_number_available('TEST-0001');                       → true
--   select public.licence_number_available('999999/CCHN-D-SYT-ZZ');            → true (số chưa ai dùng)
--   select public.licence_number_available(licence_number)
--     from public.pharmacist_profiles where licence_number is not null limit 1;  → false
-- Gỡ: drop function public.licence_number_available(text);
