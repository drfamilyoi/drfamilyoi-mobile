-- 096_subscription_plans.sql — DFOI-373 (phần DB): ba gói Miễn phí / "Gia đình là số 1" / "Sức khỏe là Vàng",
-- giá tháng và năm, lượt gọi dược sĩ mỗi tháng, lượt gọi thử, độ dài cuộc gọi, giới hạn AI, quyền lợi Gold.
-- Một chỗ duy nhất cho các con số này: 098 (lượt gọi), 099 (luật cuộc gọi), DFOI-318 (AI) đều đọc từ đây.
-- price_vnd giữ nghĩa giá THÁNG (BE, app, 060/073/082 đã đọc cột này); yearly_price_vnd là giá năm.
-- GOLD bán lại (082 đã ngừng). max_groups không còn dùng (DFOI-342: một nhóm mỗi tài khoản) nhưng giữ cột.
-- Chạy lại được. Chạy TRƯỚC khi deploy BE có `period` (BE cũ vẫn chạy: p_period có mặc định).

alter table public.subscription_packages
  add column if not exists yearly_price_vnd integer,
  add column if not exists monthly_call_quota integer not null default 0,
  add column if not exists trial_calls integer not null default 0,
  add column if not exists max_call_minutes integer not null default 5,
  add column if not exists ai_daily_limit integer not null default 5,
  add column if not exists priority_matching boolean not null default false,
  add column if not exists can_choose_pharmacist boolean not null default false,
  add column if not exists session_summary boolean not null default false;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'subscription_packages_plan_numbers') then
    alter table public.subscription_packages add constraint subscription_packages_plan_numbers check (
      (yearly_price_vnd is null or yearly_price_vnd > 0) and monthly_call_quota >= 0 and trial_calls >= 0
      and max_call_minutes between 1 and 60 and ai_daily_limit >= 0);
  end if;
end $$;

update public.subscription_packages set name = 'Miễn phí', price_vnd = 0, yearly_price_vnd = null,
  monthly_call_quota = 0, trial_calls = 3, max_call_minutes = 5, ai_daily_limit = 5,
  priority_matching = false, can_choose_pharmacist = false, session_summary = false, sellable = true
 where code = 'FREE';
update public.subscription_packages set name = 'Gia đình là số 1', price_vnd = 179000, yearly_price_vnd = 1790000,
  monthly_call_quota = 4, trial_calls = 0, max_call_minutes = 5, ai_daily_limit = 15,
  priority_matching = false, can_choose_pharmacist = false, session_summary = false, sellable = true
 where code = 'FAMILY';
update public.subscription_packages set name = 'Sức khỏe là Vàng', price_vnd = 399000, yearly_price_vnd = 3990000,
  monthly_call_quota = 6, trial_calls = 0, max_call_minutes = 10, ai_daily_limit = 30,
  priority_matching = true, can_choose_pharmacist = true, session_summary = true, sellable = true
 where code = 'GOLD';

grant select on public.subscription_packages to authenticated;

alter table public.payments add column if not exists period text;
alter table public.subscriptions add column if not exists period text not null default 'MONTHLY';
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'payments_period_check') then
    alter table public.payments add constraint payments_period_check check (period is null or period in ('MONTHLY', 'YEARLY'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'subscriptions_period_check') then
    alter table public.subscriptions add constraint subscriptions_period_check check (period in ('MONTHLY', 'YEARLY'));
  end if;
end $$;

-- Thêm p_period: bỏ bản 4 tham số trước, nếu không PostgREST thấy hai hàm và báo mơ hồ.
drop function if exists public.create_subscription_payment(uuid, text, text, integer);
create or replace function public.create_subscription_payment(
  p_user uuid, p_package text, p_gateway text, p_charge_vnd integer default null, p_period text default 'MONTHLY'
)
returns table (id uuid, reference text, order_code bigint, amount numeric, created_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_price integer;
begin
  if p_period is null or p_period not in ('MONTHLY', 'YEARLY') then
    raise exception 'unknown period: %', p_period;
  end if;
  select case p_period when 'YEARLY' then k.yearly_price_vnd else k.price_vnd end into v_price
    from public.subscription_packages k where k.code = p_package and k.sellable;
  if v_price is null or v_price <= 0 or p_package = 'FREE' then
    raise exception 'package not purchasable: %', p_package;
  end if;
  if p_gateway is null or p_gateway not in ('VNPAY', 'MOMO', 'PAYOS') then
    raise exception 'unknown gateway: %', p_gateway;
  end if;
  if p_charge_vnd is not null and p_charge_vnd <= 0 then
    raise exception 'charge must be positive';
  end if;
  if not exists (select 1 from public.users u where u.id = p_user) then
    raise exception 'user not found';
  end if;

  return query
    insert into public.payments as p (patient_id, amount, list_price_vnd, package, gateway, payment_method, status, period)
    values (p_user, coalesce(p_charge_vnd, v_price), v_price, p_package, p_gateway, p_gateway, 'PENDING', p_period)
    returning p.id, p.reference, p.order_code, p.amount, p.created_at;
end;
$fn$;
revoke execute on function public.create_subscription_payment(uuid, text, text, integer, text) from public, anon, authenticated;
grant  execute on function public.create_subscription_payment(uuid, text, text, integer, text) to service_role;

-- Như bản live (073), chỉ thêm: kỳ năm kéo dài 1 năm, ghi period. Thanh toán cũ (period null) là MONTHLY.
create or replace function public.activate_subscription(p_reference text, p_amount numeric, p_gateway_txn text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_pay    public.payments%rowtype;
  v_start  timestamptz;
  v_sub    uuid;
  v_period text;
begin
  select * into v_pay from public.payments where reference = p_reference for update;
  if not found then
    raise exception 'payment not found';
  end if;
  if v_pay.status = 'PAID' then
    select s.id into v_sub from public.subscriptions s where s.payment_id = v_pay.id;
    return v_sub;
  end if;
  if v_pay.package is null then
    raise exception 'not a subscription payment';
  end if;
  if p_amount is distinct from v_pay.amount then
    raise exception 'amount mismatch: expected %, got %', v_pay.amount, p_amount;
  end if;
  v_period := coalesce(v_pay.period, 'MONTHLY');

  perform 1 from public.users where id = v_pay.patient_id for update;
  select greatest(now(), coalesce(max(ends_at), now())) into v_start
    from public.subscriptions
   where user_id = v_pay.patient_id and package = v_pay.package and cancelled_at is null;

  update public.payments
     set status = 'PAID', paid_at = now(), gateway_txn_id = p_gateway_txn,
         failure_reason = null, updated_at = now()
   where id = v_pay.id;

  insert into public.subscriptions (user_id, package, starts_at, ends_at, payment_id, period)
  values (v_pay.patient_id, v_pay.package, v_start,
          v_start + case v_period when 'YEARLY' then interval '1 year' else interval '1 month' end, v_pay.id, v_period)
  returning id into v_sub;
  return v_sub;
end;
$fn$;
revoke execute on function public.activate_subscription(text, numeric, text) from public, anon, authenticated;
grant  execute on function public.activate_subscription(text, numeric, text) to service_role;

-- Kiểm (SQL editor, sau khi chạy):
--   select code, name, price_vnd, yearly_price_vnd, monthly_call_quota, trial_calls, max_call_minutes,
--          ai_daily_limit, sellable from subscription_packages order by sort;
--   → FREE 0/-/0/3/5/5, FAMILY 179000/1790000/4/0/5/15, GOLD 399000/3990000/6/0/10/30, cả ba sellable.
--   select p.oid::regprocedure from pg_proc p where proname = 'create_subscription_payment';  → đúng 1 dòng, 5 tham số.
