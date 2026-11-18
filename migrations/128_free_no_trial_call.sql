-- 128_free_no_trial_call.sql — gói Miễn phí: 0 lượt gọi thử. Người Miễn phí trả tiền từng phiên
-- (checkout, giá cố định 106).
--
-- (1) trial_calls = 0: quota_grant_trial (127) thấy <= 0 thì không cấp nữa — không cần sửa hàm.
-- (2) Túi lượt thử còn dư (cấp trước 128) bị xoá bằng dòng EXPIRE (sổ chỉ ghi thêm, không sửa GRANT).
--     Phiên đang giữ lượt thử (DEDUCT chưa chốt) vẫn chốt/trả như cũ; lượt trả về sau 128 thì nằm lại
--     trong túi — chạy lại file này là xoá.
-- (3) consultation_call_source: trialEligible = false khi FREE không còn lượt thử và túi rỗng, để S31
--     không hiện "Lượt gọi thử đang khoá · Xác thực số điện thoại". Thân hàm lấy từ live 18/11, chỉ đổi
--     dòng v_eligible.
--
-- Chạy sau 127. Chạy lại được. Không cần deploy BE hay bản app mới (app đọc trial_calls / trialEligible).
-- Gỡ: chạy lại 127_free_trial_one_session (đặt lại 1 lượt; túi đã EXPIRE không quay lại).

update public.subscription_packages set trial_calls = 0 where code = 'FREE';

insert into public.call_quota_ledger (owner_id, source, entry_type, amount, grant_id, reason)
select p.owner_id, 'TRIAL', 'EXPIRE', -p.remaining, p.grant_id, 'FREE_NO_TRIAL'
  from (select g.owner_id, g.id as grant_id,
               (g.amount + coalesce((select sum(e.amount) from public.call_quota_ledger e where e.grant_id = g.id), 0))::integer as remaining
          from public.call_quota_ledger g
         where g.entry_type = 'GRANT' and g.source = 'TRIAL' and g.cycle_end > now()) p
 where p.remaining > 0;

create or replace function public.consultation_call_source(p_user uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $function$
declare
  v_owner   uuid;
  v_trial   integer;
  v_trial_end timestamptz;
  v_group   integer;
  v_group_end timestamptz;
  v_own     integer;
  v_allowed boolean;
  v_eligible boolean;
  v_pick    record;
  v_pkg     public.subscription_packages%rowtype;
  v_free    public.subscription_packages%rowtype;
  v_source  text;
  v_pot     uuid;
begin
  if p_user is null then
    raise exception 'forbidden: not signed in';
  end if;
  perform private.quota_grant_cycle(p_user, now());
  v_owner := private.quota_owner(p_user);
  if v_owner <> p_user then
    perform private.quota_grant_cycle(v_owner, now());
  end if;
  select coalesce(sum(remaining), 0), min(cycle_end) filter (where remaining > 0) into v_trial, v_trial_end
    from private.quota_pots(p_user, 'TRIAL', now());
  select coalesce(sum(remaining), 0), min(cycle_end) filter (where remaining > 0) into v_group, v_group_end
    from private.quota_pots(v_owner, 'GROUP', now());
  select coalesce(sum(remaining), 0) into v_own from private.quota_pots(p_user, 'GROUP', now());
  v_allowed := v_owner = p_user or private.quota_member_allowed(v_owner, p_user);
  select * into v_free from public.subscription_packages where code = 'FREE';
  -- 128: không còn lượt thử để cấp và túi rỗng → không mời xác thực số để "mở khoá" lượt thử.
  v_eligible := public.active_package(p_user) = 'FREE' and (v_trial > 0 or coalesce(v_free.trial_calls, 0) > 0);
  select * into v_pick from private.quota_pick(p_user);
  v_source := case when v_pick.grant_id is null then 'NONE' when v_pick.source = 'TRIAL' then 'TRIAL' else 'GROUP_QUOTA' end;
  select grant_id into v_pot from private.quota_pots(v_owner, 'GROUP', now()) where remaining > 0 limit 1;
  select * into v_pkg from public.subscription_packages
   where code = coalesce(private.quota_pot_package(v_pot), public.active_package(v_owner));
  return jsonb_build_object(
    'source', v_source,
    'trialRemaining', v_trial, 'trialExpiresAt', v_trial_end, 'trialEligible', v_eligible,
    'groupRemaining', v_group, 'groupCycleEndsAt', v_group_end, 'ownRemaining', v_own,
    'memberAllowed', v_allowed, 'ownerId', v_owner, 'package', v_pkg.code,
    'maxCallMinutes', case v_source when 'TRIAL' then v_free.max_call_minutes else v_pkg.max_call_minutes end);
end;
$function$;

-- Kiểm:
--   select trial_calls from public.subscription_packages where code = 'FREE';                          → 0
--   select count(*) from public.call_quota_ledger g where g.entry_type = 'GRANT' and g.source = 'TRIAL'
--      and g.cycle_end > now()
--      and g.amount + coalesce((select sum(e.amount) from public.call_quota_ledger e where e.grant_id = g.id), 0) > 0; → 0
--   select position('trial_calls, 0) > 0' in prosrc) > 0 from pg_proc where proname = 'consultation_call_source'; → true
