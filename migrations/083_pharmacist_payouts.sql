-- 083 · Thu nhập dược sĩ: chuyển khoản tự động hằng tháng (DFOI-309). Chạy sau 082. Chạy lại được.
--
-- D16: job chạy 09:00 giờ VN mỗi ngày. Từ ngày 05 (giờ VN), mọi thu nhập chưa trả của các tháng đã đóng
--      được gộp thành một kỳ cho tháng vừa qua, trừ phí nền tảng (tỉ lệ chụp lúc trả). Chuyển lỗi: thử lại sau
--      1 ngày, tối đa 3 lần, rồi hiện ở web Admin. Không TK đã xác minh / đang tạm ngưng / net ≤ 0: giữ lại.
-- D18: xoá sạch mô hình 062 (kỳ chốt theo cuộc gọi, Admin chuyển tay) và ví/rút tiền của 006/009.
--      payable_calls (061) giữ nguyên: đó là dữ liệu cuộc gọi, không còn là tiền.
-- Mẫu claim → act → complete (như claim_refunds của 082): kỳ được tạo và gắn vào các dòng thu nhập TRONG SQL
-- trước khi gọi cổng (BR-new-16), nên chạy hai lần trong ngày hay sập giữa chừng không trả hai lần; cổng nhận
-- id kỳ làm khoá idempotent.
--
-- §0 Kiểm trước khi chạy (chỉ đọc):
--   select count(*) from pharmacist_payouts;   -- 1
--   select count(*) from wallets;              -- 2
--   select count(*) from withdraw_requests;    -- 0

-- ============================================================================ §1 xoá mô hình cũ
begin;
drop view if exists public.pharmacist_month_earnings;
drop view if exists public.pharmacist_payout_status;
drop function if exists public.compute_monthly_payouts(date);
drop function if exists public.record_payout_paid(uuid, uuid);
drop function if exists public.payout_rate_per_call();
do $$
begin
  -- Chỉ bảng dạng 062 (có payable_calls). Lần chạy thứ hai gặp bảng mới thì để nguyên.
  if exists (select 1 from information_schema.columns where table_schema = 'public'
              and table_name = 'pharmacist_payouts' and column_name = 'payable_calls') then
    drop table public.pharmacist_payouts cascade;
  end if;
  if to_regclass('public.withdraw_requests') is not null then delete from public.withdraw_requests; end if;
  if to_regclass('public.wallets') is not null then delete from public.wallets; end if;
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobname) from cron.job where jobname in ('payouts-compute', 'payouts-overdue');
  end if;
end $$;
drop function if exists public.pharmacist_payouts_lock_paid();
commit;

-- ============================================================================ §2 bảng kỳ chuyển khoản
begin;
create table if not exists public.pharmacist_payouts (
  id uuid primary key default gen_random_uuid(),
  pharmacist_id uuid not null references public.users (id),
  period date not null check (extract(day from period) = 1),   -- tháng vừa đóng khi tạo kỳ
  gross_vnd bigint not null check (gross_vnd > 0),
  commission_rate numeric(5,4) not null,                       -- chụp lúc trả (BR-new-11)
  commission_vnd bigint not null,
  net_vnd bigint not null,
  status text not null default 'PROCESSING' check (status in ('PROCESSING', 'PAID', 'FAILED')),
  attempts integer not null default 0,
  next_attempt_at timestamptz,
  failure_reason text,
  gateway text not null default 'SANDBOX',
  gateway_ref text,
  bank_snapshot jsonb not null,                                -- TK đã xác minh lúc trả
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (pharmacist_id, period),
  constraint pharmacist_payouts_net check (net_vnd = gross_vnd - commission_vnd and net_vnd > 0),
  constraint pharmacist_payouts_paid check (status <> 'PAID' or (paid_at is not null and gateway_ref is not null))
);

-- Kỳ đã PAID bị khoá; không xoá kỳ nào.
create or replace function private.pharmacist_payouts_lock_paid()
returns trigger
language plpgsql
set search_path = ''
as $fn$
begin
  if tg_op = 'DELETE' then
    raise exception 'pharmacist_payouts: payouts are never deleted';
  end if;
  if old.status = 'PAID' then
    raise exception 'pharmacist_payouts: a PAID payout is locked';
  end if;
  return new;
end;
$fn$;
revoke execute on function private.pharmacist_payouts_lock_paid() from public, anon, authenticated;
drop trigger if exists pharmacist_payouts_lock_paid on public.pharmacist_payouts;
create trigger pharmacist_payouts_lock_paid before update or delete on public.pharmacist_payouts
  for each row execute function private.pharmacist_payouts_lock_paid();

alter table public.pharmacist_payouts enable row level security;
revoke all on public.pharmacist_payouts from anon, authenticated;
grant select on public.pharmacist_payouts to authenticated;
drop policy if exists "payouts read own" on public.pharmacist_payouts;
create policy "payouts read own" on public.pharmacist_payouts
  for select to authenticated using (pharmacist_id = (select auth.uid()));

alter table public.pharmacist_earnings drop constraint if exists pharmacist_earnings_payout_fk;
alter table public.pharmacist_earnings add constraint pharmacist_earnings_payout_fk
  foreign key (payout_id) references public.pharmacist_payouts (id);
create index if not exists pharmacist_earnings_unpaid
  on public.pharmacist_earnings (pharmacist_id) where payout_id is null;
create index if not exists pharmacist_earnings_by_payout
  on public.pharmacist_earnings (payout_id) where payout_id is not null;
commit;

-- ============================================================================ §3 hàm (chỉ service_role)
begin;

-- Một phần tử của claim: những gì BE cần để chuyển khoản.
create or replace function private.payout_claim(p public.pharmacist_payouts)
returns jsonb
language sql
immutable
set search_path = ''
as $fn$
  select jsonb_build_object('payoutId', p.id, 'pharmacistId', p.pharmacist_id, 'period', p.period,
    'netVnd', p.net_vnd, 'bank', p.bank_snapshot, 'attempt', p.attempts + 1);
$fn$;

-- TK nhận tiền: TK VERIFIED mới nhất; null nếu chưa có.
create or replace function private.verified_bank(p_pharmacist uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $fn$
  select jsonb_build_object('payoutAccountId', a.id, 'bankName', a.bank_name, 'bankBin', a.bank_bin,
           'accountNumber', a.account_number, 'accountHolderName', a.account_holder_name, 'verifiedAt', a.verified_at)
    from public.payout_accounts a
   where a.user_id = p_pharmacist and a.status = 'VERIFIED'
   order by a.verified_at desc nulls last
   limit 1;
$fn$;
-- Giữ lại (không trả) khi dược sĩ đang tạm ngưng hoặc chưa có TK đã xác minh: dùng cho cả kỳ mới lẫn thử lại.
create or replace function private.payout_held(p_pharmacist uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select exists (select 1 from public.pharmacist_profiles pp where pp.user_id = p_pharmacist and pp.suspended)
      or private.verified_bank(p_pharmacist) is null;
$fn$;
revoke execute on function private.payout_claim(public.pharmacist_payouts), private.verified_bank(uuid),
  private.payout_held(uuid) from public, anon, authenticated;

-- Job hằng ngày: (1) kỳ lỗi đến hạn thử lại, (2) kỳ PROCESSING bỏ dở quá 15 phút, (3) từ ngày 05, kỳ mới.
create or replace function public.claim_due_payouts(p_now timestamptz default now())
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_today  date := (p_now at time zone 'Asia/Ho_Chi_Minh')::date;
  v_month  date := date_trunc('month', v_today)::date;
  v_period date := (date_trunc('month', v_today) - interval '1 month')::date;
  v_rate   numeric;
  v_comm   bigint;
  v_bank   jsonb;
  v_out    jsonb := '[]'::jsonb;
  v_p      public.pharmacist_payouts%rowtype;
  r        record;
begin
  -- Thử lại: cùng cổng với kỳ mới (tạm ngưng / không TK thì giữ), và trả vào TK đã xác minh hiện tại.
  for v_p in
    update public.pharmacist_payouts x
       set status = 'PROCESSING', bank_snapshot = private.verified_bank(x.pharmacist_id), updated_at = p_now
     where x.status = 'FAILED' and x.attempts < 3 and x.next_attempt_at <= p_now
       and not private.payout_held(x.pharmacist_id)
    returning *
  loop
    v_out := v_out || private.payout_claim(v_p);
  end loop;

  -- PROCESSING bỏ dở: chỉ chặn khi tạm ngưng. KHÔNG làm mới TK và KHÔNG chặn theo TK, vì lần chuyển trước
  -- có thể đã chạy với id kỳ này; cổng nhận id kỳ làm khoá idempotent nên phải gửi lại đúng TK cũ.
  for v_p in
    update public.pharmacist_payouts x set updated_at = p_now
     where x.status = 'PROCESSING' and x.updated_at < p_now - interval '15 minutes'
       and not exists (select 1 from public.pharmacist_profiles pp where pp.user_id = x.pharmacist_id and pp.suspended)
    returning *
  loop
    v_out := v_out || private.payout_claim(v_p);
  end loop;

  if extract(day from v_today) >= 5 then
    select commission_rate into v_rate from public.platform_settings;
    v_rate := coalesce(v_rate, 0.3);
    for r in
      select e.pharmacist_id, sum(e.amount_vnd)::bigint as gross, array_agg(e.id) as ids
        from public.pharmacist_earnings e
        join public.pharmacist_profiles pp on pp.user_id = e.pharmacist_id and not pp.suspended
       where e.payout_id is null and e.earned_month < v_month
         and not exists (select 1 from public.pharmacist_payouts x
                          where x.pharmacist_id = e.pharmacist_id and x.period = v_period)
       group by e.pharmacist_id
       order by e.pharmacist_id
    loop
      v_comm := round(r.gross * v_rate);
      continue when r.gross - v_comm <= 0;                 -- net ≤ 0: chờ tháng sau (BR-new-12)
      v_bank := private.verified_bank(r.pharmacist_id);
      continue when v_bank is null;                        -- chưa có TK đã xác minh: giữ lại
      insert into public.pharmacist_payouts (pharmacist_id, period, gross_vnd, commission_rate, commission_vnd,
                                             net_vnd, bank_snapshot, created_at, updated_at)
      values (r.pharmacist_id, v_period, r.gross, v_rate, v_comm, r.gross - v_comm, v_bank, p_now, p_now)
      on conflict (pharmacist_id, period) do nothing
      returning * into v_p;
      continue when not found;                             -- lần chạy song song đã tạo kỳ này
      update public.pharmacist_earnings set payout_id = v_p.id
       where id = any(r.ids);
      v_out := v_out || private.payout_claim(v_p);
    end loop;
  end if;
  return jsonb_build_object('payouts', v_out);
end;
$fn$;

-- Cổng đã chuyển: PROCESSING → PAID. Đã PAID thì không làm gì. Trả token để BE push.
create or replace function public.complete_payout(p_payout uuid, p_gateway_ref text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_p public.pharmacist_payouts%rowtype;
begin
  update public.pharmacist_payouts
     set status = 'PAID', paid_at = now(), gateway_ref = p_gateway_ref, failure_reason = null,
         next_attempt_at = null, updated_at = now()
   where id = p_payout and status = 'PROCESSING'
  returning * into v_p;
  if not found then
    return jsonb_build_object('changed', false);
  end if;
  return jsonb_build_object('changed', true, 'pharmacistId', v_p.pharmacist_id, 'netVnd', v_p.net_vnd,
    'period', v_p.period, 'accountNumber', v_p.bank_snapshot ->> 'accountNumber',
    'token', (select u.fcm_token from public.users u where u.id = v_p.pharmacist_id));
end;
$fn$;

-- Cổng lỗi: FAILED, thử lại từ đầu ngày VN kế tiếp (job 09:00 luôn bắt được); đủ 3 lần thì dừng (escalated) cho Admin.
drop function if exists public.fail_payout(uuid, text);
create or replace function public.fail_payout(p_payout uuid, p_reason text, p_now timestamptz default now())
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_p public.pharmacist_payouts%rowtype;
begin
  update public.pharmacist_payouts
     set status = 'FAILED', attempts = attempts + 1, failure_reason = left(p_reason, 500),
         next_attempt_at = case when attempts + 1 < 3 then
           ((p_now at time zone 'Asia/Ho_Chi_Minh')::date + 1)::timestamp at time zone 'Asia/Ho_Chi_Minh' end,
         updated_at = p_now
   where id = p_payout and status = 'PROCESSING'
  returning * into v_p;
  if not found then
    raise exception 'conflict: not processing';
  end if;
  return jsonb_build_object('attempts', v_p.attempts, 'escalated', v_p.attempts >= 3, 'pharmacistId', v_p.pharmacist_id,
    'token', (select u.fcm_token from public.users u where u.id = v_p.pharmacist_id));
end;
$fn$;

-- Admin thử lại một kỳ lỗi: lấy TK đã xác minh mới nhất rồi BE chuyển ngay trong request.
create or replace function public.admin_retry_payout(p_admin uuid, p_payout uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_p public.pharmacist_payouts%rowtype;
  v_bank jsonb;
begin
  perform private.require_admin(p_admin);
  select * into v_p from public.pharmacist_payouts where id = p_payout for update;
  if not found then
    raise exception 'not found: payout';
  end if;
  if v_p.status <> 'FAILED' then
    raise exception 'conflict: not failed';
  end if;
  if exists (select 1 from public.pharmacist_profiles where user_id = v_p.pharmacist_id and suspended) then
    raise exception 'conflict: pharmacist suspended';
  end if;
  v_bank := private.verified_bank(v_p.pharmacist_id);
  if v_bank is null then
    raise exception 'conflict: no verified bank account';
  end if;
  update public.pharmacist_payouts
     set status = 'PROCESSING', bank_snapshot = v_bank, next_attempt_at = null, updated_at = now()
   where id = v_p.id
  returning * into v_p;
  return private.payout_claim(v_p);
end;
$fn$;

-- Admin điều chỉnh (thưởng/trừ) một dược sĩ: một dòng ADJUSTMENT của tháng hiện tại.
create or replace function public.admin_add_adjustment(p_admin uuid, p_pharmacist uuid, p_amount_vnd bigint, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_id uuid;
begin
  perform private.require_admin(p_admin);
  if coalesce(p_amount_vnd, 0) = 0 then
    raise exception 'invalid: amount must not be 0';
  end if;
  if p_reason is null or length(btrim(p_reason)) not between 1 and 500 then
    raise exception 'invalid: reason 1-500 characters';
  end if;
  if not exists (select 1 from public.pharmacist_profiles where user_id = p_pharmacist) then
    raise exception 'not found: pharmacist';
  end if;
  insert into public.pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, reason, created_by)
  values (p_pharmacist, 'ADJUSTMENT', p_amount_vnd,
          date_trunc('month', now() at time zone 'Asia/Ho_Chi_Minh')::date, btrim(p_reason), p_admin)
  returning id into v_id;
  return jsonb_build_object('id', v_id);
end;
$fn$;

-- Số cho dashboard Admin: hoa hồng của tháng (kỳ đã tạo + phần chưa trả × tỉ lệ), tiền đã chuyển, tiền đã hoàn.
create or replace function public.admin_finance_summary(p_admin uuid, p_month date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  v_m date := date_trunc('month', p_month)::date;
  v_rate numeric;
  v_comm bigint;
  v_net bigint;
  v_unpaid bigint;
  v_refunds bigint;
begin
  perform private.require_admin(p_admin);
  select commission_rate into v_rate from public.platform_settings;
  select coalesce(sum(commission_vnd), 0), coalesce(sum(net_vnd) filter (where status = 'PAID'), 0)
    into v_comm, v_net from public.pharmacist_payouts where period = v_m;
  select coalesce(sum(amount_vnd), 0) into v_unpaid
    from public.pharmacist_earnings where earned_month = v_m and payout_id is null;
  select coalesce(sum(amount), 0) into v_refunds from public.payments
   where purpose = 'CONSULTATION' and status = 'REFUNDED'
     and refunded_at >= (v_m::timestamp at time zone 'Asia/Ho_Chi_Minh')
     and refunded_at < ((v_m + interval '1 month')::timestamp at time zone 'Asia/Ho_Chi_Minh');
  return jsonb_build_object('month', v_m,
    'commissionVnd', v_comm + round(greatest(v_unpaid, 0) * coalesce(v_rate, 0.3))::bigint,
    'payoutsNetVnd', v_net, 'refundsVnd', v_refunds);
end;
$fn$;

do $$
declare f text;
begin
  foreach f in array array[
    'claim_due_payouts(timestamptz)', 'complete_payout(uuid, text)', 'fail_payout(uuid, text, timestamptz)',
    'admin_retry_payout(uuid, uuid)', 'admin_add_adjustment(uuid, uuid, bigint, text)',
    'admin_finance_summary(uuid, date)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
commit;

-- ============================================================================ §4 kiểm tra sau khi chạy
-- select policyname, cmd from pg_policies where tablename = 'pharmacist_payouts';        -- payouts read own / SELECT
-- select status, count(*) from pharmacist_payouts group by 1;                            -- 0 dòng ngay sau khi chạy
-- select count(*) from wallets;                                                          -- 0
-- select jobname from cron.job where jobname in ('payouts-compute', 'payouts-overdue');  -- 0 dòng
-- select has_function_privilege('authenticated', 'public.claim_due_payouts(timestamptz)', 'execute'); -- false
