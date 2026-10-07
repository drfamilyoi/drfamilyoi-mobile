-- 051 · Giấu users.fcm_token khỏi client.
--
-- Vì sao: policy "users read own or related" (002) cho thành viên gia đình và bên kia của phiên tư vấn
-- đọc cả hàng users, kể cả fcm_token. Có token của người khác thì ghi nó vào hàng của mình: trigger 046
-- gỡ token khỏi tài khoản nạn nhân → nhắc thuốc và cảnh báo quên liều của họ dừng im lặng tới lần mở app
-- sau (và kẻ kia lặp lại được). App chỉ ghi token, không bao giờ đọc; BE và job đọc bằng service_role
-- hoặc hàm security definer — nên không ai cần đọc cột này qua quyền authenticated.
--
-- Cùng cách với 020: grant SELECT theo CỘT, mọi cột trừ fcm_token. Hệ quả: **`select=*` trên users bị
-- từ chối** — liệt kê cột. Thêm cột mới vào users thì chạy lại file này (nó đọc danh sách cột thật).
-- Chạy SAU khi bản app có profile_service liệt kê cột đã ở trên máy mọi người; bản cũ lỗi màn hồ sơ.
-- Kiểm offline: cd scripts/users && npm install --no-save @electric-sql/pglite@0.5.8 && node test051.mjs

begin;

-- Thu SELECT cả bảng (kéo theo mọi grant theo cột đã có), rồi cấp lại từng cột trừ fcm_token.
revoke select on public.users from anon, authenticated;

do $$
declare cols text;
begin
  select string_agg(quote_ident(column_name), ', ' order by ordinal_position) into cols
    from information_schema.columns
   where table_schema = 'public' and table_name = 'users' and column_name <> 'fcm_token';
  execute format('grant select (%s) on public.users to authenticated', cols);
end $$;

commit;

-- Kiểm tra (mong đợi):
-- select column_name from information_schema.column_privileges
--  where table_schema = 'public' and table_name = 'users' and grantee = 'authenticated'
--    and privilege_type = 'SELECT' and column_name = 'fcm_token';                         -- 0 dòng
-- select has_column_privilege('authenticated', 'public.users', 'full_name', 'SELECT');  -- true
