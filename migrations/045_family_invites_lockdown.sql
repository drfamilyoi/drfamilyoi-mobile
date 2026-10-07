-- 045 · Chủ nhóm chỉ còn tạo mã mời chung và thu hồi lời mời — không ghi thẳng gì khác vào family_invites.
--
-- Vì sao: policy "invites caregiver manage" của 022 là FOR ALL, không giới hạn cột. Sau 043 người
-- đăng nhập tự chèn được hàng có invitee_id = bất kỳ ai, status = 'pending' (bỏ qua RPC mời và việc
-- gộp lời mời trùng của nó), hay đưa lời mời đã nhận/từ chối về 'pending'. Hệ quả: dội lời mời giả
-- vào S11 của người khác, và mỗi hàng giả là một lần gọi push của POST /family/invites/{id}/notify
-- (review BE 07/10; BE đã giới hạn theo người mời + người nhận, đây là gốc).
--
-- App chỉ làm hai việc trên bảng này (family_service.dart): createInvite chèn
-- (caregiver_id, token, expires_at) — mã/QR chung, không invitee; revokeInvite đặt status = 'revoked'.
-- Mời bằng email, chấp nhận, từ chối đều qua RPC security definer (042/043), không bị ảnh hưởng.
--
-- Chạy sau 043. Chạy lại được. Kiểm offline: scripts/family/test042.mjs (in "045 OK").

begin;

drop policy if exists "invites caregiver manage" on public.family_invites;

drop policy if exists "invites caregiver read" on public.family_invites;
create policy "invites caregiver read" on public.family_invites
  for select to authenticated
  using ( (select auth.uid()) = caregiver_id );

drop policy if exists "invites caregiver create code" on public.family_invites;
create policy "invites caregiver create code" on public.family_invites
  for insert to authenticated
  -- App đặt hạn 24 giờ; không cho tự đặt mã sống mãi.
  with check ( (select auth.uid()) = caregiver_id and invitee_id is null and status = 'pending'
               and expires_at <= now() + interval '2 days' );

drop policy if exists "invites caregiver revoke" on public.family_invites;
create policy "invites caregiver revoke" on public.family_invites
  for update to authenticated
  using ( (select auth.uid()) = caregiver_id )
  with check ( (select auth.uid()) = caregiver_id and status = 'revoked' );

revoke all on public.family_invites from anon, authenticated;
grant select on public.family_invites to authenticated;
grant insert (caregiver_id, token, expires_at) on public.family_invites to authenticated;
grant update (status) on public.family_invites to authenticated;

commit;

-- Kiểm tra (mong đợi):
-- select policyname, cmd from pg_policies where tablename = 'family_invites' order by 1;
--   -> invites caregiver create code / INSERT, invites caregiver read / SELECT, invites caregiver revoke / UPDATE
-- select has_column_privilege('authenticated', 'public.family_invites', 'invitee_id', 'insert'),  -- false
--        has_column_privilege('authenticated', 'public.family_invites', 'status', 'update'),      -- true
--        has_table_privilege('authenticated', 'public.family_invites', 'delete');                 -- false
