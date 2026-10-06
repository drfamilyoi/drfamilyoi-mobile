-- 042 · Bịt các lỗ quyền của nhóm gia đình (022, 036). Chạy sau 022, 036, 038.
--
-- Vì sao gấp: 005 block 4 (đã chạy) cho caregiver đọc medication_plans của patient qua
-- private.can_access_patient(), tức là qua family_relationships. Trước file này:
--   1. 022 TẮT RLS của family_relationships → ai cũng insert được dòng
--      (caregiver_id = mình, patient_id = nạn nhân) và đọc thuốc của người đó.
--   2. 036 force_add_family_member: SECURITY DEFINER, PUBLIC execute, không kiểm người gọi
--      → cùng lỗ đó, kể cả anon. get_user_id_by_email cho dò email ra uuid.
--      App không còn gọi hai hàm này (lời mời đi qua accept_family_invite) → xoá.
--   3. 022 "invites read by anyone": mọi người đăng nhập liệt kê được mọi token mời
--      → vào nhóm bất kỳ. accept_family_invite là SECURITY DEFINER, tự đọc theo token.
--
-- Mô hình còn lại: dòng quan hệ chỉ sinh ra qua accept_family_invite (người được mời
-- đồng ý bằng mã/QR). Hai bên đọc/xoá được dòng của mình; chỉ sửa được leave_requested.
-- create or replace / if exists: chạy lại được.

begin;

-- 2. Hàm thừa, hở
drop function if exists public.force_add_family_member(uuid, uuid, text);
drop function if exists public.get_user_id_by_email(text);

-- 1. family_relationships
alter table public.family_relationships enable row level security;

drop policy if exists "family insert by patient" on public.family_relationships;  -- 005, nếu đã chạy
drop policy if exists "family update by patient" on public.family_relationships;  -- 005, nếu đã chạy

drop policy if exists "family read own side" on public.family_relationships;
create policy "family read own side" on public.family_relationships
  for select to authenticated
  using ( (select auth.uid()) in (caregiver_id, patient_id) );

drop policy if exists "family delete own side" on public.family_relationships;
create policy "family delete own side" on public.family_relationships
  for delete to authenticated
  using ( (select auth.uid()) in (caregiver_id, patient_id) );

-- Thành viên xin rời (true), chủ nhóm từ chối (false). Grant theo cột bên dưới giữ
-- caregiver_id/patient_id/can_edit không đổi được: nếu không, caregiver tự bật can_edit
-- (quyền sửa thuốc của người khác) hoặc trỏ dòng sang patient khác.
drop policy if exists "family update own side" on public.family_relationships;
create policy "family update own side" on public.family_relationships
  for update to authenticated
  using ( (select auth.uid()) in (caregiver_id, patient_id) )
  with check ( (select auth.uid()) in (caregiver_id, patient_id) );

revoke all on public.family_relationships from anon;
revoke insert, update on public.family_relationships from authenticated;
grant select, delete on public.family_relationships to authenticated;
grant update (leave_requested) on public.family_relationships to authenticated;

-- 3. family_invites: chủ nhóm vẫn quản lý lời mời của mình ("invites caregiver manage").
drop policy if exists "invites read by anyone" on public.family_invites;
revoke all on public.family_invites from anon;

-- accept_family_invite: như 022, thêm kiểm đăng nhập, search_path, chặn anon.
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
  values (invite_row.caregiver_id, auth.uid(), patient_relationship, false);
end;
$$;

revoke execute on function public.accept_family_invite(text, text) from public, anon;
grant execute on function public.accept_family_invite(text, text) to authenticated;

commit;

-- Kiểm tra (mong đợi):
-- select relrowsecurity from pg_class where oid = 'public.family_relationships'::regclass;  -- true
-- select policyname, cmd from pg_policies where tablename in ('family_relationships', 'family_invites') order by 1;
--   -> family delete own side / DELETE, family read own side / SELECT, family update own side / UPDATE,
--      invites caregiver manage / ALL   (không còn "invites read by anyone", "family insert by patient")
-- select to_regprocedure('public.force_add_family_member(uuid,uuid,text)'),
--        to_regprocedure('public.get_user_id_by_email(text)');                               -- null, null
-- select has_table_privilege('authenticated', 'public.family_relationships', 'insert'),       -- false
--        has_column_privilege('authenticated', 'public.family_relationships', 'can_edit', 'update'),        -- false
--        has_column_privilege('authenticated', 'public.family_relationships', 'leave_requested', 'update'), -- true
--        has_function_privilege('anon', 'public.accept_family_invite(text,text)', 'execute');              -- false
