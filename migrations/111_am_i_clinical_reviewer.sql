-- 111_am_i_clinical_reviewer.sql — app đọc được cờ kiểm duyệt chuyên môn của chính mình (DFOI-355/359).
--
-- Cờ `pharmacist_profiles.is_clinical_reviewer` do docs/sql/05_clinical_review.sql (repo BE) thêm, nhưng
-- `pharmacist_profiles` chỉ cấp SELECT theo cột từ 020 và 05 không cấp cột mới cho `authenticated`. App
-- `select('is_clinical_reviewer')` bị từ chối quyền, `isClinicalReviewer()` nuốt lỗi và trả false, nên mục
-- "Kiểm duyệt chuyên môn" ở P36 bị ẩn với mọi dược sĩ — P57/P58 không vào được từ giao diện.
--
-- Không mở grant cột: mọi người dùng đã đăng nhập sẽ đọc được ai là người kiểm duyệt. Hàm này chỉ trả cờ của
-- chính người gọi (auth.uid()); không có hồ sơ dược sĩ, bị tạm ngưng hay chưa đăng nhập đều là false.
-- BE vẫn tự kiểm quyền ở mọi endpoint /api/v1/clinical-reviews — hàm chỉ quyết định có hiện mục hay không.
--
-- Chạy lại được (create or replace). Chạy sau 020 và sau docs/sql/05 của BE (cột phải có trước).
-- Không cần deploy BE. Chạy trước khi cài bản app gọi rpc('am_i_clinical_reviewer'); app cũ không bị ảnh hưởng.

create or replace function public.am_i_clinical_reviewer()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select p.is_clinical_reviewer and not coalesce(p.suspended, false)
       from public.pharmacist_profiles p
      where p.user_id = auth.uid()),
    false
  );
$$;

revoke all on function public.am_i_clinical_reviewer() from public, anon;
grant execute on function public.am_i_clinical_reviewer() to authenticated;

comment on function public.am_i_clinical_reviewer() is
  'DFOI-355/359: cờ kiểm duyệt chuyên môn của chính người gọi (false khi bị tạm ngưng). Chỉ để hiện mục ở P36.';

-- Kiểm (SQL editor không có auth.uid() nên hàm luôn trả false ở đây — kiểm cờ thật bằng JWT của dược sĩ):
--   select public.am_i_clinical_reviewer();                                              -- false
--   select has_function_privilege('authenticated', 'public.am_i_clinical_reviewer()', 'execute');  -- true
--   select has_function_privilege('anon', 'public.am_i_clinical_reviewer()', 'execute');           -- false
--   select has_column_privilege('authenticated', 'public.pharmacist_profiles', 'is_clinical_reviewer', 'SELECT');  -- vẫn false, cố ý
