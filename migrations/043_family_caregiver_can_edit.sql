-- 043 · Chủ nhóm gia đình mặc định sửa được thuốc của thành viên. Chạy sau 042.
--
-- Quyết định của nhóm (06/10/2026): vào nhóm bằng mã mời/QR là đồng ý cho chủ nhóm
-- (caregiver) xem VÀ sửa lịch thuốc của mình — S-màn nhập mã nói rõ điều đó.
-- Quyền sửa đi qua private.can_edit_patient() (005 block 4: medication_plans,
-- medication_schedules, medication_logs), hàm này đọc family_relationships.can_edit.
--
-- Client vẫn KHÔNG ghi được can_edit (042 chỉ grant update cột leave_requested):
-- muốn tắt quyền sửa cho một người thì làm trong SQL editor, hoặc thêm hàm riêng
-- cho chính thành viên đó gọi — không bao giờ để caregiver tự bật cho mình.
-- Chạy lại được.

begin;

alter table public.family_relationships alter column can_edit set default true;

-- KHÔNG bật cho quan hệ đã có: trước 042 ai cũng tạo được quan hệ mà người kia không
-- đồng ý (RLS tắt, force_add_family_member), bật hàng loạt là trao quyền sửa cho cả
-- những dòng đó. Chỉ quan hệ mới — vào bằng mã mời, đã thấy câu cảnh báo — được bật.
-- Nhóm cũ cần quyền sửa thì kiểm từng dòng rồi bật trong SQL editor:
--   update public.family_relationships set can_edit = true where id = '<id đã kiểm>';

-- accept_family_invite: như 042, chỉ khác can_edit = true.
create or replace function public.accept_family_invite(invite_token text, patient_relationship text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  invite_row record;
  member_count int;
  existing_caregiver uuid;
begin
  if auth.uid() is null then
    raise exception 'Cần đăng nhập để tham gia nhóm.';
  end if;

  select * into invite_row
  from public.family_invites
  where token = invite_token
  limit 1;

  if not found or invite_row.status = 'expired' or invite_row.expires_at < now() then
    raise exception 'Mã mời/QR không hợp lệ hoặc đã hết hạn.';
  end if;

  if invite_row.status = 'revoked' then
    raise exception 'Lời mời này đã bị người quản lý nhóm thu hồi.';
  end if;

  if invite_row.status != 'pending' then
    raise exception 'Mã mời/QR không hợp lệ hoặc đã hết hạn.';
  end if;

  if invite_row.caregiver_id = auth.uid() then
    raise exception 'Bạn không thể tham gia nhóm do chính mình làm chủ.';
  end if;

  -- BR-17: tối đa một nhóm
  select caregiver_id into existing_caregiver from public.family_relationships where patient_id = auth.uid() limit 1;
  if existing_caregiver is not null then
    if existing_caregiver = invite_row.caregiver_id then
       raise exception 'Bạn đã tham gia vào nhóm gia đình này.';
    else
       raise exception 'Bạn đã là thành viên của một nhóm gia đình khác.';
    end if;
  end if;

  select count(*) into member_count from public.family_relationships where caregiver_id = invite_row.caregiver_id;
  if member_count >= 6 then
    raise exception 'Nhóm gia đình này đã đạt số lượng thành viên tối đa.';
  end if;

  -- Mã mời không đổi trạng thái để còn dùng tiếp
  insert into public.family_relationships (caregiver_id, patient_id, relationship, can_edit)
  values (invite_row.caregiver_id, auth.uid(), patient_relationship, true);
end;
$$;

revoke execute on function public.accept_family_invite(text, text) from public, anon;
grant execute on function public.accept_family_invite(text, text) to authenticated;

commit;

-- Kiểm tra (mong đợi):
-- select column_default from information_schema.columns
--  where table_name = 'family_relationships' and column_name = 'can_edit';                 -- true
-- select has_column_privilege('authenticated', 'public.family_relationships', 'can_edit', 'update'); -- false
