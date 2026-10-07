-- 046 · Một máy (fcm_token) chỉ thuộc một tài khoản.
--
-- Vì sao: users.fcm_token là địa chỉ push của máy. Đăng xuất trước đây không xoá nó, nên máy dùng
-- chung trong nhà vẫn nhận nhắc thuốc (có tên thuốc) và lời mời gia đình của người cũ; người sau đăng
-- nhập trên máy đó thì CẢ HAI tài khoản trỏ cùng một máy. App giờ xoá token khi đăng xuất
-- (unregisterPushToken), nhưng đăng xuất lúc mất mạng thì không xoá được — trigger này lo phần đó:
-- ghi một token cho tài khoản này thì gỡ token đó khỏi mọi tài khoản khác.
--
-- Security definer vì người dùng chỉ sửa được hàng của mình (RLS users). Chỉ đặt null, chỉ trên hàng
-- có đúng token đó — không lộ, không sửa gì khác. Chạy lại được.
-- Kiểm offline: cd scripts/users && npm install --no-save @electric-sql/pglite@0.5.8 && node test046.mjs

begin;

create schema if not exists private;

create or replace function private.fcm_token_one_owner()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.fcm_token is not null and new.fcm_token is distinct from old.fcm_token then
    update public.users set fcm_token = null
     where fcm_token = new.fcm_token and id <> new.id;
  end if;
  return new;
end;
$$;

revoke all on function private.fcm_token_one_owner() from public, anon, authenticated;

drop trigger if exists fcm_token_one_owner on public.users;
create trigger fcm_token_one_owner
  before update of fcm_token on public.users
  for each row execute function private.fcm_token_one_owner();

-- Máy đang trỏ vào nhiều tài khoản: gỡ khỏi tất cả. Ai đang thật sự dùng máy đó sẽ ghi lại token ở
-- lần mở app kế tiếp (main.dart gọi registerPushToken khi còn phiên) — không đoán ai là chủ.
update public.users u set fcm_token = null
 where u.fcm_token is not null
   and exists (select 1 from public.users o where o.fcm_token = u.fcm_token and o.id <> u.id);

commit;

-- Kiểm tra (mong đợi):
-- select tgname from pg_trigger where tgrelid = 'public.users'::regclass and tgname = 'fcm_token_one_owner';  -- 1 dòng
-- select fcm_token, count(*) from public.users where fcm_token is not null group by 1 having count(*) > 1;     -- 0 dòng
