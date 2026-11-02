-- DFOI-353 · kiểm 088. Chạy sau 088, tự rollback.
begin;
do $t$
declare
  v_done uuid := (select a.id from auth.users a where a.raw_user_meta_data ? 'terms_accepted_at' limit 1);
  v_new uuid := (select a.id from auth.users a where not (a.raw_user_meta_data ? 'terms_accepted_at') limit 1);
begin
  -- client không ghi users.phone được nữa
  assert not has_column_privilege('authenticated', 'public.users', 'phone', 'UPDATE'), 'phone grant revoked';
  -- tài khoản đã xong đăng ký: xác minh số → public.users.phone đổi theo
  update auth.users set phone = '84900000001', phone_confirmed_at = now() where id = v_done;
  assert (select phone from public.users where id = v_done) = '+84900000001', 'copied for completed account';
  -- đang giữa wizard: chưa ghi
  if v_new is not null then
    update auth.users set phone = '84900000002', phone_confirmed_at = now() where id = v_new;
    assert (select phone from public.users where id = v_new) is distinct from '+84900000002', 'not before terms';
    -- bấm Tạo tài khoản (createAccount ghi terms_accepted_at) → ghi
    update auth.users set raw_user_meta_data = raw_user_meta_data || jsonb_build_object('terms_accepted_at', now()) where id = v_new;
    assert (select phone from public.users where id = v_new) = '+84900000002', 'copied at create account';
  end if;
  -- số đã có người dùng
  assert not public.phone_available('+84900000001') or (select auth.uid()) = v_done, 'taken';
  assert public.phone_registered('+84900000001'), 'registered';
  assert not public.phone_registered('+84900000009'), 'unknown';
  raise notice 'test088 OK';
end
$t$;
rollback;
