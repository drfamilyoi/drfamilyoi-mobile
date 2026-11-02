-- 088 · DFOI-353 · Số điện thoại chỉ do Supabase Auth xác minh.
--
-- Mã OTP do Supabase Auth sinh, hết hạn (SMS OTP Expiry = 300 s) và ràng buộc mục đích
-- (phone_change cho đăng ký/đổi số, sms cho khôi phục mật khẩu); Send SMS Hook send-sms-zns
-- gửi qua Zalo. Ở đây chỉ: (1) client thôi ghi users.phone; (2) trigger chép số đã xác minh
-- của auth.users sang public.users.phone, chỉ cho tài khoản đã xong đăng ký
-- (raw_user_meta_data.terms_accepted_at) — nên giữa wizard chưa ghi gì (AC3), ghi ở Tạo tài khoản (AC5);
-- (3) hai hàm kiểm tra trước khi gửi mã.
-- CHẠY CÙNG APK có DFOI-353: APK cũ ghi phone từ S08 sẽ bị 403.
-- Kiểm: scripts/phone/test088.sql.

begin;

-- Số cũ chưa từng xác minh (02/11: 1 hàng, 0 số auth đã xác minh) không được ở lại public.users.
update public.users u set phone = null
 where u.phone is not null
   and not exists (select 1 from auth.users a where a.id = u.id and a.phone_confirmed_at is not null
                    and '+' || a.phone = u.phone);

revoke update (phone) on public.users from authenticated;

create or replace function private.sync_verified_phone()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if new.phone is not null and new.phone <> '' and new.phone_confirmed_at is not null
     and coalesce(new.raw_user_meta_data ->> 'terms_accepted_at', '') <> '' then
    update public.users set phone = '+' || new.phone, updated_at = now()
     where id = new.id and phone is distinct from '+' || new.phone;
  end if;
  return new;
end;
$fn$;
revoke execute on function private.sync_verified_phone() from public, anon, authenticated;

drop trigger if exists on_auth_phone_verified on auth.users;
create trigger on_auth_phone_verified
  after update of phone, phone_confirmed_at, raw_user_meta_data on auth.users
  for each row execute function private.sync_verified_phone();

-- S46 / p51 / S61: số này còn trống không (trừ chính mình). p_phone dạng +84…
create or replace function public.phone_available(p_phone text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select not exists (select 1 from auth.users a
                      where a.phone = ltrim(p_phone, '+') and a.id is distinct from auth.uid())
     and not exists (select 1 from public.users u
                      where u.phone = p_phone and u.id is distinct from auth.uid());
$fn$;
revoke execute on function public.phone_available(text) from public, anon;
grant execute on function public.phone_available(text) to authenticated;

-- S04: số này có thuộc một tài khoản đã xong đăng ký không (như email_taken của 011/016).
create or replace function public.phone_registered(p_phone text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select exists (select 1 from auth.users a
                  where a.phone = ltrim(p_phone, '+') and a.phone_confirmed_at is not null
                    and coalesce(a.raw_user_meta_data ->> 'terms_accepted_at', '') <> '');
$fn$;
revoke execute on function public.phone_registered(text) from public;
grant execute on function public.phone_registered(text) to anon, authenticated;

commit;

-- Kiểm: select has_column_privilege('authenticated','public.users','phone','UPDATE');  -- false
--       select tgname from pg_trigger where tgrelid = 'auth.users'::regclass and tgname = 'on_auth_phone_verified';
