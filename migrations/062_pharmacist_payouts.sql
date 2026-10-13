-- 062 · Chi trả dược sĩ hằng tháng (DFOI-17 Admin, DFOI-32 thu nhập, DFOI-33 lịch sử).
--
-- Thay hẳn luồng cũ "dược sĩ tự xin rút tiền" (wallets / withdraw_requests /
-- request_withdrawal giữ nguyên, không ai gọi nữa).
--
--   * Đơn giá: payout_rate_per_call() — 30.000₫ cho mỗi dòng của payable_calls
--     (061: một phiên có cuộc gọi kết nối từ 60 giây). Đổi giá thì đổi đúng hàm
--     này; mỗi kỳ đã chốt giữ rate_vnd của lúc chốt, nên lịch sử không đổi theo.
--   * Ngày 1 tháng M+1 (giờ VN), BE gọi compute_monthly_payouts() cho tháng M. Mỗi
--     dược sĩ có ít nhất một cuộc tính tiền được một dòng PENDING, hạn ngày 5.
--     Không có cuộc nào thì không có dòng. Chạy lại không nhân đôi. Không chốt
--     được tháng chưa hết.
--   * "Quá hạn" suy ra (PENDING và đã qua due_date theo giờ VN) trong view
--     pharmacist_payout_status — không có job nào phải lật trạng thái.
--   * Admin chuyển khoản tay rồi record_payout_paid(): ghi người ghi nhận, thời
--     điểm và bản chụp tài khoản ĐÃ DUYỆT mới nhất (đề nghị đổi đang chờ không
--     dùng). Từ đó dòng bị khoá: trigger từ chối mọi update/delete. Ba cột đó
--     cùng trigger là nhật ký kiểm toán của việc chi trả.
--
-- Dược sĩ đọc thẳng qua RLS (view pharmacist_month_earnings cho tháng đang chạy,
-- pharmacist_payout_status cho các kỳ đã chốt); BE chỉ chạy job và việc của Admin.
--
-- Chạy sau 061. Chạy lại được.

begin;

create or replace function public.payout_rate_per_call()
returns integer
language sql
immutable
as $fn$ select 30000 $fn$;

create table if not exists public.pharmacist_payouts (
  id uuid primary key default gen_random_uuid(),
  pharmacist_id uuid not null references public.users (id),
  period date not null check (extract(day from period) = 1),   -- ngày đầu tháng được trả
  payable_calls integer not null check (payable_calls > 0),
  rate_vnd integer not null check (rate_vnd > 0),
  amount_vnd bigint generated always as (payable_calls::bigint * rate_vnd) stored,
  due_date date generated always as ((period + interval '1 month')::date + 4) stored,
  status text not null default 'PENDING' check (status in ('PENDING', 'PAID')),
  paid_at timestamptz,
  recorded_by uuid references public.users (id),
  bank_snapshot jsonb,
  created_at timestamptz not null default now(),
  unique (pharmacist_id, period),
  constraint payout_paid_complete check (
    status <> 'PAID' or (paid_at is not null and recorded_by is not null and bank_snapshot is not null))
);

create index if not exists payouts_by_period on public.pharmacist_payouts (period desc, status);

-- Kỳ đã trả là bất biến.
create or replace function public.pharmacist_payouts_lock_paid()
returns trigger
language plpgsql
set search_path = ''
as $fn$
begin
  if old.status = 'PAID' then
    raise exception 'payout % already paid', old.id;
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$fn$;

drop trigger if exists pharmacist_payouts_lock_paid on public.pharmacist_payouts;
create trigger pharmacist_payouts_lock_paid
  before update or delete on public.pharmacist_payouts
  for each row execute function public.pharmacist_payouts_lock_paid();

alter table public.pharmacist_payouts enable row level security;
drop policy if exists "payouts read own" on public.pharmacist_payouts;
create policy "payouts read own" on public.pharmacist_payouts
  for select to authenticated using (pharmacist_id = auth.uid());

-- Các kỳ kèm trạng thái hiển thị (PENDING / OVERDUE / PAID).
create or replace view public.pharmacist_payout_status
with (security_invoker = true) as
select p.*,
       case when p.status = 'PENDING' and (now() at time zone 'Asia/Ho_Chi_Minh')::date > p.due_date
            then 'OVERDUE' else p.status end as display_status
  from public.pharmacist_payouts p;

-- Thu nhập tạm tính theo tháng (giờ VN), kể cả tháng đang chạy.
create or replace view public.pharmacist_month_earnings
with (security_invoker = true) as
select c.pharmacist_id,
       date_trunc('month', c.ended_at at time zone 'Asia/Ho_Chi_Minh')::date as month,
       count(*)::integer as payable_calls,
       public.payout_rate_per_call() as rate_vnd,
       count(*) * public.payout_rate_per_call() as amount_vnd
  from public.payable_calls c
 group by 1, 2;

-- Chốt một tháng đã hết. null = tháng trước (giờ VN). Trả về số dòng mới.
create or replace function public.compute_monthly_payouts(p_period date default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_this  date := date_trunc('month', now() at time zone 'Asia/Ho_Chi_Minh')::date;
  v_month date := coalesce(date_trunc('month', p_period)::date, (v_this - interval '1 month')::date);
  v_from  timestamptz := v_month::timestamp at time zone 'Asia/Ho_Chi_Minh';
  v_to    timestamptz := (v_month + interval '1 month')::timestamp at time zone 'Asia/Ho_Chi_Minh';
  v_n     integer;
begin
  if v_month >= v_this then
    raise exception 'period % not closed yet', v_month;
  end if;
  insert into public.pharmacist_payouts (pharmacist_id, period, payable_calls, rate_vnd)
  select c.pharmacist_id, v_month, count(*), public.payout_rate_per_call()
    from public.payable_calls c
   where c.ended_at >= v_from and c.ended_at < v_to
   group by c.pharmacist_id
  on conflict (pharmacist_id, period) do nothing;
  get diagnostics v_n = row_count;
  return v_n;
end;
$fn$;

-- Admin đã chuyển khoản tay → ghi nhận. Lỗi (BE đổi thành mã HTTP):
--   'not an admin' 403 · 'payout not found' 404 · 'already paid' 409 · 'no verified bank account' 422
create or replace function public.record_payout_paid(p_payout uuid, p_admin uuid)
returns public.pharmacist_payouts
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_row  public.pharmacist_payouts%rowtype;
  v_bank public.payout_accounts%rowtype;
begin
  if (select role from public.users where id = p_admin) is distinct from 'ADMIN' then
    raise exception 'not an admin';
  end if;
  select * into v_row from public.pharmacist_payouts where id = p_payout for update;
  if not found then
    raise exception 'payout not found';
  end if;
  if v_row.status = 'PAID' then
    raise exception 'payout % already paid', p_payout;
  end if;
  select * into v_bank from public.payout_accounts
   where user_id = v_row.pharmacist_id and status = 'VERIFIED'
   order by verified_at desc nulls last
   limit 1;
  if not found then
    raise exception 'no verified bank account';
  end if;

  update public.pharmacist_payouts
     set status = 'PAID', paid_at = now(), recorded_by = p_admin,
         bank_snapshot = jsonb_build_object(
           'payout_account_id', v_bank.id, 'bank_name', v_bank.bank_name, 'bank_bin', v_bank.bank_bin,
           'account_number', v_bank.account_number, 'account_holder_name', v_bank.account_holder_name,
           'verified_at', v_bank.verified_at)
   where id = p_payout
   returning * into v_row;
  return v_row;
end;
$fn$;

revoke execute on function public.compute_monthly_payouts(date) from public, anon, authenticated;
grant  execute on function public.compute_monthly_payouts(date) to service_role;
revoke execute on function public.record_payout_paid(uuid, uuid) from public, anon, authenticated;
grant  execute on function public.record_payout_paid(uuid, uuid) to service_role;

commit;

-- ---------------------------------------------------------------------------
-- Lịch chạy (chạy riêng, sau khi BE có /jobs/payouts/*; cùng cách với
-- /jobs/reminders — pg_cron + pg_net, header X-Cron-Secret). Giờ UTC:
--   17:30 UTC ngày cuối tháng ≈ 00:30 ngày 1 giờ VN → chạy 17:30 UTC hằng ngày
--   và để hàm tự bỏ qua là đơn giản nhất: compute chạy lại không nhân đôi.
--
--   select cron.schedule('payouts-compute', '30 17 * * *', $$
--     select net.http_post('https://drfamilyoi-backend.onrender.com/jobs/payouts/compute',
--       headers := jsonb_build_object('X-Cron-Secret', '<CRON_SECRET>'), body := '{}'::jsonb) $$);
--   select cron.schedule('payouts-overdue', '0 2 * * *', $$
--     select net.http_post('https://drfamilyoi-backend.onrender.com/jobs/payouts/overdue',
--       headers := jsonb_build_object('X-Cron-Secret', '<CRON_SECRET>'), body := '{}'::jsonb) $$);
--
-- ---------------------------------------------------------------------------
-- Kiểm tra.
--
--   select public.payout_rate_per_call();   -- 30000
--   select policyname, cmd from pg_policies where tablename = 'pharmacist_payouts';   -- 1 dòng, SELECT
--
-- Hạn trả ngày 5 tháng sau:
--   select period, due_date from public.pharmacist_payouts order by period desc limit 5;
--
-- Hai hàm chỉ service_role gọi được:
--   select p.proname, r.rolname
--     from pg_proc p
--     join pg_namespace n on n.oid = p.pronamespace
--     cross join lateral aclexplode(p.proacl) a
--     join pg_roles r on r.oid = a.grantee
--    where n.nspname = 'public' and p.proname in ('compute_monthly_payouts', 'record_payout_paid');
