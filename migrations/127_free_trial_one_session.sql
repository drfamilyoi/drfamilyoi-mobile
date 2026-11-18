-- 127_free_trial_one_session.sql — gói Miễn phí: 1 lượt gọi thử trọn đời, không hết hạn.
--
-- Trước đây (096/098): 3 lượt, cấp khi số điện thoại xác minh lần đầu, hết hạn sau 30 ngày. Giờ 1 lượt
-- (= một phiên dùng lượt, 099), vẫn một lần mỗi tài khoản / mỗi số trọn đời, và không hết hạn.
-- "Không hết hạn" = cycle_end 9999-12-31 (cùng quy ước thuốc dài hạn, 059): check của 098 cần
-- cycle_end > cycle_start nên không để null; app coi năm 9999 là không có hạn.
-- Túi lượt thử đã cấp trước 127 giữ nguyên số lượt và hạn cũ (sổ không sửa dòng GRANT).
--
-- Chạy sau 098. Chạy lại được. Không cần deploy BE; app cũ hiện "hết hạn 31/12" cho túi mới tới khi cài bản mới.

update public.subscription_packages set trial_calls = 1 where code = 'FREE';

create or replace function private.quota_grant_trial(p_user uuid, p_phone text)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_calls integer;
begin
  if p_phone is null or exists (select 1 from public.call_quota_ledger
                                 where owner_id = p_user and source = 'TRIAL' and entry_type = 'GRANT') then
    return;
  end if;
  select trial_calls into v_calls from public.subscription_packages where code = 'FREE';
  if coalesce(v_calls, 0) <= 0 then
    return;
  end if;
  insert into private.trial_phones (phone, user_id) values (p_phone, p_user) on conflict do nothing;
  if not found then
    return;
  end if;
  insert into public.call_quota_ledger (owner_id, source, entry_type, amount, cycle_start, cycle_end, reason)
  values (p_user, 'TRIAL', 'GRANT', v_calls, now(), timestamptz '9999-12-31 00:00:00+07', 'PHONE_VERIFIED')
  on conflict do nothing;
end;
$$;
revoke all on function private.quota_grant_trial(uuid, text) from public, anon, authenticated;

-- Kiểm:
--   select trial_calls from public.subscription_packages where code = 'FREE';                 → 1
--   select position('9999-12-31' in prosrc) > 0 from pg_proc where proname = 'quota_grant_trial'; → true
--   -- tài khoản mới xác minh số:
--   select amount, cycle_end from public.call_quota_ledger
--    where source = 'TRIAL' and entry_type = 'GRANT' order by created_at desc limit 1;     → 1, 9999-12-31
