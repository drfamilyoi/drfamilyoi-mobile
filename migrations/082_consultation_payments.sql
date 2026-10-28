-- 082 · Tư vấn trả trước (DFOI-308)
--
-- Mỗi phiên tư vấn (yêu cầu tức thì hoặc lịch hẹn) được trả trước qua cổng sandbox; bỏ gói Gold.
-- Tiền nằm ở Postgres như từ 060: mọi quyết định tiền là hàm chỉ service_role gọi, BE chỉ làm
-- việc bên ngoài (mở checkout, gọi hoàn tiền sandbox, push).
--
--   §1 Giá theo kinh nghiệm đã thẩm định (D8, D19, D20): platform_settings (giá gốc 30.000₫, hoa
--      hồng 30%), consultation_price_tiers (0/3/5/10 năm → ×1.0/1.5/2.0/3.0), consultation_fee(s).
--      Dược sĩ mất quyền tự sửa years_experience; Admin đổi qua admin_set_years_experience().
--   §2 Sổ tiền (D2, D3, D6, D13, D14): payments thêm cột cho tư vấn và hoàn tiền; giữ khung
--      5 phút (consultation_slot_holds); thu nhập dược sĩ chỉ ghi thêm (pharmacist_earnings);
--      hoá đơn bất biến (consultation_invoices); outbox push (payment_events). Gold ngừng bán và
--      huỷ ngay các kỳ đang chạy, không hoàn tiền; consultation_covered() luôn true.
--   §3 Checkout và xác nhận thanh toán (create_consultation_payment, confirm_payment, fail_payment, request_refund).
--   §4 Chốt và hoàn tiền theo trạng thái: trigger trên phiên và lịch hẹn (settle_consultation,
--      refund_no_shows, pharmacist_took_part).
--   §5 Hàng đợi hoàn tiền (claim_refunds, complete_refund, fail_refund, admin_retry_refund), outbox push
--      (claim_payment_events, ack_payment_event) và hoàn tiền khi khiếu nại được chấp nhận.
--   §6 Câu kiểm tra sau khi chạy (chỉ là chú thích).
--
-- Trạng thái thanh toán (máy trạng thái, mọi bước là UPDATE … WHERE status = <từ>):
--   PENDING → PAID → SETTLED;  PAID → REFUND_PENDING → REFUNDED;  SETTLED → REFUND_PENDING
--   (khiếu nại được chấp nhận);  PENDING → FAILED / CANCELLED.
--
-- Chạy sau 060, 065, 067, 068, 073, 074. Mỗi mục một begin…commit. Chạy lại được.
-- Kiểm: scripts/payments/test082.mjs.

-- ============================================================================ §1 giá
begin;

-- Một dòng duy nhất (id luôn true).
create table if not exists public.platform_settings (
  id boolean primary key default true check (id),
  base_fee_vnd integer not null check (base_fee_vnd > 0),
  commission_rate numeric(5,4) not null check (commission_rate between 0 and 1),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.users (id)
);
insert into public.platform_settings (id, base_fee_vnd, commission_rate)
values (true, 30000, 0.30)
on conflict (id) do nothing;

create table if not exists public.consultation_price_tiers (
  tier smallint primary key check (tier between 1 and 9),
  min_years integer not null unique check (min_years >= 0),
  multiplier numeric(3,1) not null check (multiplier > 0)
);
-- Chỉ gieo khi bảng rỗng: Admin đã sửa bảng giá thì chạy lại file không được dựng lại bậc mặc định.
insert into public.consultation_price_tiers (tier, min_years, multiplier)
select v.tier, v.min_years, v.multiplier
  from (values (1::smallint, 0, 1.0::numeric), (2::smallint, 3, 1.5), (3::smallint, 5, 2.0), (4::smallint, 10, 3.0))
       as v (tier, min_years, multiplier)
 where not exists (select 1 from public.consultation_price_tiers);

-- Giá không bí mật: ai đăng nhập cũng đọc được. Chỉ Admin (qua hàm) đổi.
alter table public.platform_settings enable row level security;
alter table public.consultation_price_tiers enable row level security;
revoke all on public.platform_settings, public.consultation_price_tiers from anon, authenticated;
grant select on public.platform_settings, public.consultation_price_tiers to authenticated;
drop policy if exists "settings read" on public.platform_settings;
create policy "settings read" on public.platform_settings for select to authenticated using (true);
drop policy if exists "tiers read" on public.consultation_price_tiers;
create policy "tiers read" on public.consultation_price_tiers for select to authenticated using (true);

-- Giá của nhiều dược sĩ. Chỉ dược sĩ đã duyệt, không tạm ngưng (như request_api 'create' của 063)
-- mới có giá. Số năm null hoặc âm tính là 0 → bậc 1 (D8).
create or replace function public.consultation_fees(p_pharmacists uuid[])
returns table (pharmacist_id uuid, tier smallint, multiplier numeric, fee_vnd integer)
language sql
stable
security definer
set search_path = ''
as $fn$
  select p.user_id, t.tier, t.multiplier, round(s.base_fee_vnd * t.multiplier)::integer
    from public.pharmacist_profiles p
    join public.users u on u.id = p.user_id
    join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
    cross join public.platform_settings s
    cross join lateral (
      select x.tier, x.multiplier from public.consultation_price_tiers x
       where x.min_years <= greatest(coalesce(p.years_experience, 0), 0)
       order by x.min_years desc
       limit 1) t
   where p.user_id = any (p_pharmacists)
     and a.status = 'APPROVED' and not p.suspended
     and u.role = 'PHARMACIST' and u.deleted_at is null;
$fn$;

create or replace function public.consultation_fee(p_pharmacist uuid)
returns table (tier smallint, multiplier numeric, fee_vnd integer)
language sql
stable
security definer
set search_path = ''
as $fn$
  select f.tier, f.multiplier, f.fee_vnd from public.consultation_fees(array[p_pharmacist]) f;
$fn$;

create or replace function private.require_admin(p_admin uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if not exists (select 1 from public.users u where u.id = p_admin and u.role = 'ADMIN' and u.deleted_at is null) then
    raise exception 'forbidden: not an admin';
  end if;
end;
$fn$;
revoke execute on function private.require_admin(uuid) from public, anon, authenticated;

-- Số năm kinh nghiệm đã thẩm định (D8): chỉ Admin đổi, không có luồng đề nghị.
create or replace function public.admin_set_years_experience(p_admin uuid, p_pharmacist uuid, p_years integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_fee record;
begin
  perform private.require_admin(p_admin);
  if p_years is null or p_years not between 0 and 80 then
    raise exception 'invalid: years';
  end if;
  update public.pharmacist_profiles set years_experience = p_years, updated_at = now()
   where user_id = p_pharmacist;
  if not found then
    raise exception 'not found: pharmacist';
  end if;
  select * into v_fee from public.consultation_fee(p_pharmacist);
  return jsonb_build_object('pharmacistId', p_pharmacist, 'years', p_years,
    'tier', v_fee.tier, 'feeVnd', v_fee.fee_vnd);
end;
$fn$;

-- Thay cả bảng giá. p_tiers: [{tier, minYears, multiplier}], thay hết các bậc cũ; phải có bậc
-- minYears = 0 để ai cũng có giá. Thanh toán cũ không đổi: chúng đã chụp giá lúc mở.
create or replace function public.admin_update_pricing(
  p_admin uuid, p_base_fee_vnd integer, p_commission_rate numeric, p_tiers jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_n integer;
begin
  perform private.require_admin(p_admin);
  if p_base_fee_vnd is null or p_base_fee_vnd <= 0 then
    raise exception 'invalid: base fee';
  end if;
  if p_commission_rate is null or p_commission_rate not between 0 and 1 then
    raise exception 'invalid: commission rate';
  end if;
  -- Kiểu trước, giá trị sau: hai câu if để không ép kiểu một chuỗi lạ.
  if p_tiers is null or jsonb_typeof(p_tiers) <> 'array' or jsonb_array_length(p_tiers) = 0
     or exists (select 1 from jsonb_array_elements(p_tiers) x
                 where jsonb_typeof(x) <> 'object'
                    or jsonb_typeof(x->'tier') is distinct from 'number'
                    or jsonb_typeof(x->'minYears') is distinct from 'number'
                    or jsonb_typeof(x->'multiplier') is distinct from 'number') then
    raise exception 'invalid: tiers';
  end if;
  v_n := jsonb_array_length(p_tiers);
  if exists (select 1 from jsonb_array_elements(p_tiers) x
              where (x->>'tier')::numeric not in (1, 2, 3, 4, 5, 6, 7, 8, 9)
                 or (x->>'minYears')::numeric < 0
                 or (x->>'minYears')::numeric <> trunc((x->>'minYears')::numeric)
                 or (x->>'minYears')::numeric > 100
                 or (x->>'multiplier')::numeric not between 0.1 and 99.9
                 or round(p_base_fee_vnd * (x->>'multiplier')::numeric) < 1
                 or (x->>'multiplier')::numeric <> round((x->>'multiplier')::numeric, 1))
     or (select count(distinct (x->>'tier')::numeric) from jsonb_array_elements(p_tiers) x) <> v_n
     or (select count(distinct (x->>'minYears')::numeric) from jsonb_array_elements(p_tiers) x) <> v_n
     or not exists (select 1 from jsonb_array_elements(p_tiers) x where (x->>'minYears')::numeric = 0) then
    raise exception 'invalid: tiers';
  end if;

  -- Khoá dòng cài đặt: hai Admin sửa giá cùng lúc phải đi lần lượt.
  perform 1 from public.platform_settings where id for update;
  delete from public.consultation_price_tiers;
  insert into public.consultation_price_tiers (tier, min_years, multiplier)
  select (x->>'tier')::smallint, (x->>'minYears')::integer, (x->>'multiplier')::numeric
    from jsonb_array_elements(p_tiers) x;
  update public.platform_settings
     set base_fee_vnd = p_base_fee_vnd, commission_rate = p_commission_rate,
         updated_by = p_admin, updated_at = now()
   where id;

  return (select jsonb_build_object(
      'baseFeeVnd', s.base_fee_vnd, 'commissionRate', s.commission_rate,
      'updatedAt', s.updated_at, 'updatedBy', s.updated_by,
      'tiers', (select jsonb_agg(jsonb_build_object('tier', t.tier, 'minYears', t.min_years,
                  'multiplier', t.multiplier, 'feeVnd', round(s.base_fee_vnd * t.multiplier)::integer)
                  order by t.tier)
                  from public.consultation_price_tiers t))
    from public.platform_settings s);
end;
$fn$;

revoke execute on function public.consultation_fees(uuid[]) from public, anon, authenticated;
grant  execute on function public.consultation_fees(uuid[]) to service_role;
revoke execute on function public.consultation_fee(uuid) from public, anon;
grant  execute on function public.consultation_fee(uuid) to authenticated, service_role;
revoke execute on function public.admin_set_years_experience(uuid, uuid, integer) from public, anon, authenticated;
grant  execute on function public.admin_set_years_experience(uuid, uuid, integer) to service_role;
revoke execute on function public.admin_update_pricing(uuid, integer, numeric, jsonb) from public, anon, authenticated;
grant  execute on function public.admin_update_pricing(uuid, integer, numeric, jsonb) to service_role;

-- Số năm quyết định giá: dược sĩ không tự sửa nữa (018 mở 7 cột, 082 thu lại years_experience, còn 6).
revoke update (years_experience) on public.pharmacist_profiles from authenticated;

commit;

-- ============================================================================ §2 sổ tiền
begin;

-- ---- payments: thêm phần tư vấn và hoàn tiền. Hàng cũ (gói) nhận purpose = SUBSCRIPTION.
alter table public.payments
  add column if not exists purpose text not null default 'SUBSCRIPTION',
  add column if not exists pharmacist_id uuid references public.users (id),
  add column if not exists booking_id uuid unique references public.consultation_bookings (id),
  add column if not exists request jsonb,                 -- {topic, requestNote, startsAt}
  add column if not exists tier smallint,                 -- tier/multiplier/list_price_vnd: chụp lúc mở
  add column if not exists multiplier numeric(3,1),
  add column if not exists settled_at timestamptz,
  add column if not exists refund_reason text,
  add column if not exists refund_report_id uuid references public.reports (id),
  add column if not exists refund_requested_at timestamptz,
  add column if not exists refunded_at timestamptz,
  add column if not exists refund_gateway_ref text,
  add column if not exists refund_attempts integer not null default 0,
  add column if not exists refund_next_attempt_at timestamptz,
  add column if not exists refund_failure text,
  add column if not exists refund_escalated_at timestamptz;

-- NOT VALID như 060: áp cho hàng mới, không bắt hàng cũ khớp.
alter table public.payments drop constraint if exists payments_purpose_check;
alter table public.payments add constraint payments_purpose_check
  check (purpose in ('SUBSCRIPTION', 'CONSULTATION')) not valid;
alter table public.payments drop constraint if exists payments_status_check;
alter table public.payments add constraint payments_status_check
  check (status in ('PENDING', 'PAID', 'FAILED', 'CANCELLED', 'SETTLED', 'REFUND_PENDING', 'REFUNDED')) not valid;
alter table public.payments drop constraint if exists payments_refund_reason_check;
alter table public.payments add constraint payments_refund_reason_check
  check (refund_reason in ('REJECTED', 'EXPIRED', 'CANCELLED_BY_PATIENT', 'BOOKING_CANCELLED', 'NO_SHOW',
    'PHARMACIST_UNAVAILABLE', 'SLOT_TAKEN', 'LATE_PAYMENT', 'REQUEST_FAILED', 'COMPLAINT')) not valid;
alter table public.payments drop constraint if exists payments_consultation_shape;
alter table public.payments add constraint payments_consultation_shape
  check (purpose <> 'CONSULTATION' or (pharmacist_id is not null and request is not null
    and list_price_vnd is not null and tier is not null and multiplier is not null)) not valid;

create unique index if not exists payments_consultation_session
  on public.payments (session_id) where session_id is not null and purpose = 'CONSULTATION';
create index if not exists payments_refund_due
  on public.payments (refund_next_attempt_at) where status = 'REFUND_PENDING';

-- "payments read own" (060) giữ nguyên cho bệnh nhân; dược sĩ đọc thanh toán tư vấn của mình.
-- Dược sĩ chỉ thấy thanh toán đã gắn phiên hoặc lịch hẹn: yêu cầu còn PENDING/CANCELLED chưa tới họ.
drop policy if exists "payments read as pharmacist" on public.payments;
create policy "payments read as pharmacist" on public.payments
  for select to authenticated using (pharmacist_id = (select auth.uid()) and purpose = 'CONSULTATION'
    and (session_id is not null or booking_id is not null));
create index if not exists payments_by_pharmacist on public.payments (pharmacist_id) where purpose = 'CONSULTATION';

-- ---- Giữ khung lịch hẹn 5 phút từ lúc mở checkout (D6). Bảng riêng, không thêm trạng thái lịch:
-- không hàm lịch hẹn nào của 068 đổi dạng. Khung đã nhả (released_at) không còn chặn ai.
create table if not exists public.consultation_slot_holds (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null unique references public.payments (id),
  patient_id uuid not null references public.users (id),
  pharmacist_id uuid not null references public.users (id),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  expires_at timestamptz not null,
  released_at timestamptz,
  created_at timestamptz not null default now(),
  constraint consultation_slot_holds_window check (ends_at > starts_at),
  constraint consultation_slot_holds_no_overlap exclude using gist
    (pharmacist_id with =, tstzrange(starts_at, ends_at) with &&) where (released_at is null)
);
-- RLS bật, 0 policy, CỐ Ý: chỉ hàm service_role đọc/ghi.
alter table public.consultation_slot_holds enable row level security;
revoke all on public.consultation_slot_holds from anon, authenticated;

-- ---- Thu nhập dược sĩ (D13): sổ chỉ ghi thêm, tổng = tổng các dòng. Chỉ payout_id được gắn sau
-- (khoá ngoại của nó thêm ở 083). Hoàn tiền sau khi đã chốt = một dòng REVERSAL âm.
create table if not exists public.pharmacist_earnings (
  id uuid primary key default gen_random_uuid(),
  pharmacist_id uuid not null references public.users (id),
  kind text not null check (kind in ('CONSULTATION', 'REVERSAL', 'ADJUSTMENT')),
  amount_vnd bigint not null,
  earned_month date not null check (extract(day from earned_month) = 1),
  session_id uuid references public.consultation_sessions (id),
  payment_id uuid references public.payments (id),
  reason text,
  created_by uuid references public.users (id),
  payout_id uuid,
  created_at timestamptz not null default now(),
  constraint pharmacist_earnings_sign check (
    (kind = 'CONSULTATION' and amount_vnd > 0) or (kind = 'REVERSAL' and amount_vnd < 0)
    or (kind = 'ADJUSTMENT' and amount_vnd <> 0)),
  constraint pharmacist_earnings_consultation_refs check (kind <> 'CONSULTATION' or (session_id is not null and payment_id is not null)),
  constraint pharmacist_earnings_reversal_refs check (kind <> 'REVERSAL' or payment_id is not null)
);
create unique index if not exists pharmacist_earnings_one_per_session
  on public.pharmacist_earnings (session_id) where kind = 'CONSULTATION';
create unique index if not exists pharmacist_earnings_one_reversal
  on public.pharmacist_earnings (payment_id) where kind = 'REVERSAL';
create index if not exists pharmacist_earnings_by_month
  on public.pharmacist_earnings (pharmacist_id, earned_month);

create or replace function private.pharmacist_earnings_append_only()
returns trigger
language plpgsql
set search_path = ''
as $fn$
begin
  if tg_op = 'DELETE' then
    raise exception 'pharmacist_earnings is append-only';
  end if;
  if (to_jsonb(old) - 'payout_id') is distinct from (to_jsonb(new) - 'payout_id') then
    raise exception 'pharmacist_earnings is append-only: only payout_id may change';
  end if;
  -- payout_id chỉ được gắn một lần: null → giá trị.
  if old.payout_id is distinct from new.payout_id and old.payout_id is not null then
    raise exception 'pharmacist_earnings is append-only: payout_id is set once';
  end if;
  return new;
end;
$fn$;
drop trigger if exists pharmacist_earnings_append_only on public.pharmacist_earnings;
create trigger pharmacist_earnings_append_only before update or delete on public.pharmacist_earnings
  for each row execute function private.pharmacist_earnings_append_only();

alter table public.pharmacist_earnings enable row level security;
revoke all on public.pharmacist_earnings from anon, authenticated;
grant select on public.pharmacist_earnings to authenticated;
drop policy if exists "earnings read own" on public.pharmacist_earnings;
create policy "earnings read own" on public.pharmacist_earnings
  for select to authenticated using (pharmacist_id = (select auth.uid()));

-- ---- Hoá đơn: một thanh toán một hoá đơn, mã HD000001…; details chụp lúc chốt, bất biến.
create table if not exists public.consultation_invoices (
  id uuid primary key default gen_random_uuid(),
  number bigint generated always as identity unique,
  reference text generated always as ('HD' || lpad(number::text, greatest(6, length(number::text)), '0')) stored unique,
  payment_id uuid not null unique references public.payments (id),
  session_id uuid not null references public.consultation_sessions (id),
  patient_id uuid not null references public.users (id),
  pharmacist_id uuid not null references public.users (id),
  issued_at timestamptz not null default now(),
  details jsonb not null
);

create or replace function private.consultation_invoices_immutable()
returns trigger
language plpgsql
set search_path = ''
as $fn$
begin
  raise exception 'consultation_invoices is immutable';
end;
$fn$;
drop trigger if exists consultation_invoices_immutable on public.consultation_invoices;
create trigger consultation_invoices_immutable before update or delete on public.consultation_invoices
  for each row execute function private.consultation_invoices_immutable();

alter table public.consultation_invoices enable row level security;
revoke all on public.consultation_invoices from anon, authenticated;
grant select on public.consultation_invoices to authenticated;
drop policy if exists "invoices read own" on public.consultation_invoices;
create policy "invoices read own" on public.consultation_invoices
  for select to authenticated using ((select auth.uid()) in (patient_id, pharmacist_id));
create index if not exists consultation_invoices_patient on public.consultation_invoices (patient_id);
create index if not exists consultation_invoices_pharmacist on public.consultation_invoices (pharmacist_id);

-- ---- Outbox push về tiền (D14), ghi cùng giao dịch với thay đổi tiền: không mất push, không push
-- cho thay đổi đã rollback. Cùng dạng request_events của 063.
create table if not exists public.payment_events (
  id bigint generated always as identity primary key,
  payment_id uuid not null references public.payments (id),
  type text not null check (type in ('PAYMENT_REFUNDED', 'INVOICE_ISSUED')),
  recipient_id uuid not null references public.users (id),
  data jsonb not null default '{}',
  created_at timestamptz not null default now(),
  lease_until timestamptz,
  sent_at timestamptz,
  attempts integer not null default 0
);
-- RLS bật, 0 policy, CỐ Ý: chỉ hàm service_role đọc/ghi.
alter table public.payment_events enable row level security;
revoke all on public.payment_events from anon, authenticated;

-- ---- Bỏ Gold (D2): ngừng bán, huỷ ngay mọi kỳ đang chạy, không hoàn tiền. Hàng cũ giữ cho lịch sử
-- thanh toán. Chủ nhóm Gold cũ rơi về gói thật của họ; 073 tự đóng băng/khoá theo gói đó.
alter table public.subscription_packages add column if not exists sellable boolean not null default true;
update public.subscription_packages set sellable = false, includes_consultation = false where code = 'GOLD';
update public.subscriptions set cancelled_at = now(), cancel_reason = 'Gói Gold ngừng kinh doanh'
 where package = 'GOLD' and cancelled_at is null and now() < ends_at;

-- Như 060, từ chối gói không còn bán.
create or replace function public.create_subscription_payment(
  p_user uuid, p_package text, p_gateway text, p_charge_vnd integer default null
)
returns table (id uuid, reference text, order_code bigint, amount numeric, created_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_price integer;
begin
  select k.price_vnd into v_price from public.subscription_packages k where k.code = p_package and k.sellable;
  if v_price is null or p_package = 'FREE' then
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
    insert into public.payments as p (patient_id, amount, list_price_vnd, package, gateway, payment_method, status)
    values (p_user, coalesce(p_charge_vnd, v_price), v_price, p_package, p_gateway, p_gateway, 'PENDING')
    returning p.id, p.reference, p.order_code, p.amount, p.created_at;
end;
$fn$;
revoke execute on function public.create_subscription_payment(uuid, text, text, integer) from public, anon, authenticated;
grant  execute on function public.create_subscription_payment(uuid, text, text, integer) to service_role;

-- D3: tư vấn giờ trả từng phiên, không theo gói, nên ai cũng "được tư vấn". Hàm còn vì 068 ('join')
-- và 073 (cancel_uncovered_bookings) vẫn gọi: lịch đã CONFIRMED thời Gold chạy tiếp không cần trả
-- tiền, và không lịch nào bị huỷ vì hết gói nữa.
create or replace function public.consultation_covered(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select true;
$fn$;
revoke execute on function public.consultation_covered(uuid) from public, anon, authenticated;
grant  execute on function public.consultation_covered(uuid) to service_role;

commit;

-- ============================================================================ §3 checkout và xác nhận
begin;

-- Hoàn tiền (D5, D11): chỉ chuyển PAID → REFUND_PENDING (hoặc SETTLED khi khiếu nại được chấp nhận,
-- kèm một dòng REVERSAL âm trong sổ thu nhập). Việc gọi cổng hoàn tiền là của BE, qua claim/complete
-- ở §5. Trả true khi có đổi; trạng thái khác thì không làm gì, nên gọi lại vô hại.
create or replace function private.request_refund(p_payment uuid, p_reason text, p_report uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_pay public.payments%rowtype;
begin
  select * into v_pay from public.payments where id = p_payment for update;
  if not found then
    return false;
  end if;
  if v_pay.status = 'PAID' or (v_pay.status = 'SETTLED' and p_reason = 'COMPLAINT') then
    update public.payments
       set status = 'REFUND_PENDING', refund_reason = p_reason, refund_report_id = p_report,
           refund_requested_at = now(), refund_next_attempt_at = now(), refund_attempts = 0,
           refund_failure = null, refund_escalated_at = null, updated_at = now()
     where id = v_pay.id;
    if v_pay.status = 'SETTLED' then
      insert into public.pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, session_id, payment_id, reason)
      values (v_pay.pharmacist_id, 'REVERSAL', -v_pay.list_price_vnd,
              date_trunc('month', now() at time zone 'Asia/Ho_Chi_Minh')::date, v_pay.session_id, v_pay.id, 'COMPLAINT');
    end if;
    return true;
  end if;
  return false;
end;
$fn$;
revoke execute on function private.request_refund(uuid, text, uuid) from public, anon, authenticated;

-- Như 068, thêm một nhánh loại khung đang bị giữ (checkout chưa trả, còn trong 5 phút).
create or replace function dfoi_consultation.booking_free_slots(p_pharmacist uuid, p_now timestamptz)
returns table(starts_at timestamptz, ends_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $fn$
  with prof as (
    select make_interval(mins => p.booking_slot_minutes) len
      from public.pharmacist_profiles p
      join public.users u on u.id = p.user_id
      join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
     where p.user_id = p_pharmacist and u.role = 'PHARMACIST' and u.deleted_at is null
       and a.status = 'APPROVED' and not p.suspended
  ), days as (
    select (p_now at time zone 'Asia/Ho_Chi_Minh')::date + i as d from generate_series(0, 6) i
  ), windows as (
    select (days.d + w.starts_at) at time zone 'Asia/Ho_Chi_Minh' as ws,
           (days.d + w.ends_at) at time zone 'Asia/Ho_Chi_Minh' as we
      from days
      join public.availability_periods w on w.user_id = p_pharmacist and w.weekday = extract(isodow from days.d)
  ), slots as (
    select s, s + prof.len as e
      from windows, prof, generate_series(windows.ws, windows.we - prof.len, prof.len) s
  )
  select distinct slots.s, slots.e
    from slots
   where slots.s >= p_now + interval '1 hour'
     and not exists (
       select 1 from public.consultation_bookings b
        where b.pharmacist_id = p_pharmacist
          and b.status in ('REQUESTED','CONFIRMED')
          and dfoi_consultation.booking_status(b, p_now) in ('REQUESTED','CONFIRMED')
          and tstzrange(b.starts_at, b.ends_at) && tstzrange(slots.s, slots.e))
     and not exists (
       select 1 from public.consultation_slot_holds h
        where h.pharmacist_id = p_pharmacist and h.released_at is null and h.expires_at > p_now
          and tstzrange(h.starts_at, h.ends_at) && tstzrange(slots.s, slots.e))
   order by slots.s;
$fn$;
revoke execute on function dfoi_consultation.booking_free_slots(uuid, timestamptz) from public, anon, authenticated;

-- fail_payment như 060, thêm: thanh toán tư vấn rời PENDING thì nhả khung đang giữ.
create or replace function public.fail_payment(p_reference text, p_status text, p_reason text)
returns text
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_status  text;
  v_id      uuid;
  v_purpose text;
begin
  if p_status not in ('FAILED', 'CANCELLED') then
    raise exception 'status must be FAILED or CANCELLED';
  end if;
  update public.payments
     set status = p_status, failure_reason = p_reason, updated_at = now()
   where reference = p_reference and status = 'PENDING'
   returning id, purpose into v_id, v_purpose;
  if v_purpose = 'CONSULTATION' then
    update public.consultation_slot_holds set released_at = now() where payment_id = v_id and released_at is null;
  end if;
  select status into v_status from public.payments where reference = p_reference;
  if v_status is null then
    raise exception 'payment not found';
  end if;
  return v_status;
end;
$fn$;
revoke execute on function public.fail_payment(text, text, text) from public, anon, authenticated;
grant  execute on function public.fail_payment(text, text, text) to service_role;

-- Mở checkout tư vấn (D6, D9): người mua luôn là người được tư vấn. Trả cùng dạng
-- {code, httpStatus, message, data} với yêu cầu tức thì (063) và lịch hẹn (068). Lịch hẹn: khung được
-- giữ 5 phút trong cùng giao dịch với hàng payments; hai người cùng bấm một khung thì đúng một người được.
create or replace function public.create_consultation_payment(
  p_user uuid, p_pharmacist uuid, p_topic text, p_note text, p_starts_at timestamptz, p_gateway text,
  p_charge_vnd integer default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_now   timestamptz := clock_timestamp();
  v_role  text;
  v_topic text := btrim(p_topic);
  v_fee   record;
  v_end   timestamptz;
  v_count integer;
  v_old   record;
  v_pay   public.payments%rowtype;
  v_hold  timestamptz;
begin
  select u.role into v_role from public.users u where u.id = p_user and u.deleted_at is null;
  if not found or coalesce(v_role, '') not in ('PATIENT', 'USER', 'HOST', 'MEMBER') then
    return jsonb_build_object('code',4007,'httpStatus',403,'message','patient account required');
  end if;
  if p_pharmacist is null or p_pharmacist = p_user
     or v_topic is null or char_length(v_topic) not between 1 and 200
     or char_length(p_note) > 2000
     or p_gateway is null or p_gateway not in ('VNPAY', 'MOMO', 'PAYOS')
     or (p_charge_vnd is not null and p_charge_vnd <= 0) then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid request');
  end if;
  select * into v_fee from public.consultation_fee(p_pharmacist);
  if not found then
    return jsonb_build_object('code',4009,'httpStatus',403,'message','pharmacist unavailable');
  end if;
  -- p_charge_vnd chỉ để giảm giá khi thử (sandbox); không bao giờ thu hơn giá niêm yết.
  if p_charge_vnd > v_fee.fee_vnd then
    return jsonb_build_object('code',4001,'httpStatus',400,'message','invalid request');
  end if;

  if p_starts_at is null then
    if not exists (select 1 from public.pharmacist_profiles p where p.user_id = p_pharmacist and p.on_duty) then
      return jsonb_build_object('code',4004,'httpStatus',409,'message','CONS_009');
    end if;
  else
    -- Một bệnh nhân một lúc: giới hạn 3 lịch không bị đua (như 068).
    -- no key update: settle chốt thanh toán rồi kiểm khoá ngoại tới users (FOR KEY SHARE); for update sẽ deadlock với nó.
    perform 1 from public.users where id = p_user for no key update;
    v_now := clock_timestamp();
    update public.consultation_slot_holds set released_at = v_now
     where pharmacist_id = p_pharmacist and expires_at <= v_now and released_at is null;
    -- Bấm lại đúng khung mình đang giữ (thoát trang cổng rồi quay lại): huỷ lần mở cũ, không tự chặn mình.
    -- Nếu lần cũ vẫn thành công muộn, confirm_payment thấy CANCELLED và hoàn tiền LATE_PAYMENT.
    for v_old in
      select pm.reference from public.consultation_slot_holds h
        join public.payments pm on pm.id = h.payment_id
       where h.patient_id = p_user and h.pharmacist_id = p_pharmacist and h.starts_at = p_starts_at
         and h.released_at is null and h.expires_at > v_now and pm.status = 'PENDING'
    loop
      perform public.fail_payment(v_old.reference, 'CANCELLED', 'superseded by retry');
    end loop;
    select (select count(*) from public.consultation_bookings b
             where b.patient_id = p_user and b.ends_at > v_now
               and dfoi_consultation.booking_status(b, v_now) in ('REQUESTED', 'CONFIRMED'))
         + (select count(*) from public.consultation_slot_holds h
             where h.patient_id = p_user and h.released_at is null and h.expires_at > v_now)
      into v_count;
    if v_count >= 3 then
      return jsonb_build_object('code',4102,'httpStatus',409,'message','too many open bookings');
    end if;
    select f.ends_at into v_end from dfoi_consultation.booking_free_slots(p_pharmacist, v_now) f
     where f.starts_at = p_starts_at;
    if v_end is null then
      if exists (select 1 from public.consultation_bookings b
                  where b.pharmacist_id = p_pharmacist and b.status in ('REQUESTED', 'CONFIRMED')
                    and tstzrange(b.starts_at, b.ends_at) @> p_starts_at)
         or exists (select 1 from public.consultation_slot_holds h
                     where h.pharmacist_id = p_pharmacist and h.released_at is null and h.expires_at > v_now
                       and tstzrange(h.starts_at, h.ends_at) @> p_starts_at) then
        return jsonb_build_object('code',4101,'httpStatus',409,'message','slot taken');
      end if;
      return jsonb_build_object('code',4001,'httpStatus',400,'message','not a bookable slot');
    end if;
  end if;

  -- Khối con: va chạm khung ở bước giữ thì hàng payments cũng quay lại.
  begin
    insert into public.payments (patient_id, pharmacist_id, purpose, amount, list_price_vnd, tier, multiplier,
                                 gateway, payment_method, status, request)
    values (p_user, p_pharmacist, 'CONSULTATION', coalesce(p_charge_vnd, v_fee.fee_vnd), v_fee.fee_vnd,
            v_fee.tier, v_fee.multiplier, p_gateway, p_gateway, 'PENDING',
            jsonb_build_object('topic', v_topic, 'requestNote', nullif(btrim(p_note), ''), 'startsAt', p_starts_at))
    returning * into v_pay;
    if p_starts_at is not null then
      v_hold := v_now + interval '5 minutes';
      insert into public.consultation_slot_holds (payment_id, patient_id, pharmacist_id, starts_at, ends_at, expires_at)
      values (v_pay.id, p_user, p_pharmacist, p_starts_at, v_end, v_hold);
    end if;
  exception when exclusion_violation then
    return jsonb_build_object('code',4101,'httpStatus',409,'message','slot taken');
  end;

  return jsonb_build_object('code',0,'httpStatus',201,'message','OK','data', jsonb_build_object(
    'paymentId', v_pay.id, 'reference', v_pay.reference, 'orderCode', v_pay.order_code,
    'amount', v_pay.amount, 'createdAt', v_pay.created_at,
    'fee', jsonb_build_object('tier', v_fee.tier, 'multiplier', v_fee.multiplier, 'feeVnd', v_fee.fee_vnd),
    'holdExpiresAt', v_hold));
end;
$fn$;

-- Cửa duy nhất BE gọi sau khi cổng báo thành công đã kiểm chứng (webhook, hỏi lại cổng, reconcile).
-- Gói: như cũ (activate_subscription). Tư vấn: ghi PAID rồi tạo yêu cầu/lịch hẹn; không làm được
-- (hết ca, khung bị lấy, trả muộn…) thì chuyển REFUND_PENDING cùng giao dịch — tiền không bao giờ
-- ở lại PAID mà không có gì được tạo.
create or replace function public.confirm_payment(p_reference text, p_amount numeric, p_gateway_txn text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_now    timestamptz := clock_timestamp();
  v_pay    public.payments%rowtype;
  v_was    text;
  v_sub    uuid;
  v_reason text;
  v_out    jsonb;
  v_res    jsonb;
  v_hold   public.consultation_slot_holds%rowtype;
  v_b      public.consultation_bookings%rowtype;
  v_count  integer;
  v_patient uuid;
begin
  -- Thứ tự khoá chung với create_consultation_payment: người dùng → thanh toán → khung giữ.
  -- patient_id không bao giờ đổi nên đọc trước khi khoá là an toàn.
  select patient_id into v_patient from public.payments where reference = p_reference;
  if not found then
    raise exception 'payment not found';
  end if;
  -- no key update: settle chốt thanh toán rồi kiểm khoá ngoại tới users (FOR KEY SHARE); for update sẽ deadlock với nó.
  perform 1 from public.users where id = v_patient for no key update;
  select * into v_pay from public.payments where reference = p_reference for update;
  if not found then
    raise exception 'payment not found';
  end if;
  v_now := clock_timestamp();

  if v_pay.purpose = 'SUBSCRIPTION' then
    if v_pay.status in ('PAID', 'SETTLED', 'REFUND_PENDING', 'REFUNDED') then
      return jsonb_build_object('outcome', 'ALREADY_CONFIRMED', 'purpose', 'SUBSCRIPTION', 'paymentId', v_pay.id);
    end if;
    -- Gói đã ngừng bán (Gold mở trước lúc cắt, hoặc thành công muộn): nhận tiền rồi hoàn, không cấp kỳ.
    if not coalesce((select k.sellable from public.subscription_packages k where k.code = v_pay.package), true) then
      if p_amount is distinct from v_pay.amount then
        raise exception 'amount mismatch: expected %, got %', v_pay.amount, p_amount;
      end if;
      update public.payments
         set status = 'PAID', paid_at = v_now, gateway_txn_id = p_gateway_txn, failure_reason = null, updated_at = v_now
       where id = v_pay.id;
      perform private.request_refund(v_pay.id, 'LATE_PAYMENT', null);
      return jsonb_build_object('outcome', 'CONFIRMED', 'purpose', 'SUBSCRIPTION', 'paymentId', v_pay.id,
        'patientId', v_pay.patient_id, 'refundReason', 'LATE_PAYMENT');
    end if;
    v_sub := public.activate_subscription(p_reference, p_amount, p_gateway_txn);
    return jsonb_build_object('outcome', 'CONFIRMED', 'purpose', 'SUBSCRIPTION', 'paymentId', v_pay.id,
      'subscriptionId', v_sub, 'patientId', v_pay.patient_id);
  end if;

  if v_pay.status in ('PAID', 'SETTLED', 'REFUND_PENDING', 'REFUNDED') then
    -- Kèm phiên/lịch đã tạo để BE thử lại sau sập vẫn biết đường nối.
    return jsonb_strip_nulls(jsonb_build_object('outcome', 'ALREADY_CONFIRMED', 'purpose', 'CONSULTATION',
      'paymentId', v_pay.id, 'sessionId', v_pay.session_id, 'bookingId', v_pay.booking_id));
  end if;
  if p_amount is distinct from v_pay.amount then
    raise exception 'amount mismatch: expected %, got %', v_pay.amount, p_amount;
  end if;
  v_was := v_pay.status;
  update public.payments
     set status = 'PAID', paid_at = v_now, gateway_txn_id = p_gateway_txn, failure_reason = null, updated_at = v_now
   where id = v_pay.id;

  v_out := jsonb_build_object('outcome', 'CONFIRMED', 'purpose', 'CONSULTATION', 'paymentId', v_pay.id,
    'patientId', v_pay.patient_id, 'pharmacistId', v_pay.pharmacist_id);

  if v_was in ('FAILED', 'CANCELLED') then
    v_reason := 'LATE_PAYMENT';

  elsif v_pay.request->>'startsAt' is null then
    -- Tức thì: cùng đường với POST /consultations cũ, nên kiểm tra ca trực/tạm ngưng là của 063.
    v_res := dfoi_consultation.request_api('create', v_pay.patient_id, jsonb_build_object(
      'pharmacistId', v_pay.pharmacist_id, 'topic', v_pay.request->>'topic', 'requestNote', v_pay.request->>'requestNote'));
    if (v_res->>'code')::integer = 0 then
      update public.payments set session_id = (v_res->'data'->'session'->>'id')::uuid, updated_at = now()
       where id = v_pay.id;
      v_out := v_out || jsonb_build_object('sessionId', v_res->'data'->'session'->>'id', 'notifySession', true);
    elsif (v_res->>'code')::integer = 4004 then
      v_reason := 'PHARMACIST_UNAVAILABLE';
    else
      v_reason := 'REQUEST_FAILED';
    end if;

  else
    -- Lịch hẹn: giữ khung hết hạn vẫn được nếu khung còn trống (D6), nên chỉ nhả giữ rồi thử tạo lịch.
    select * into v_hold from public.consultation_slot_holds where payment_id = v_pay.id for update;
    if not found then
      v_reason := 'REQUEST_FAILED';
    else
      update public.consultation_slot_holds set released_at = v_now where id = v_hold.id and released_at is null;
      -- Khoá hồ sơ dược sĩ như 068 create: tạm ngưng/đổi duyệt không chen vào giữa lúc tạo lịch.
      perform 1 from public.pharmacist_profiles p
        join public.users u on u.id = p.user_id
        join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
       where p.user_id = v_pay.pharmacist_id and u.role = 'PHARMACIST' and u.deleted_at is null
         and a.status = 'APPROVED' and not p.suspended
         for share of p;
      if not found then
        v_reason := 'PHARMACIST_UNAVAILABLE';
      elsif v_hold.starts_at - interval '1 hour' <= v_now then
        v_reason := 'SLOT_TAKEN';
      elsif exists (select 1 from public.consultation_slot_holds h
                     where h.payment_id <> v_pay.id and h.pharmacist_id = v_pay.pharmacist_id
                       and h.released_at is null and h.expires_at > v_now
                       and tstzrange(h.starts_at, h.ends_at) && tstzrange(v_hold.starts_at, v_hold.ends_at)) then
        -- Khung đang được người khác giữ còn hiệu lực: giữ hết hạn của ta không được lấy lại (D6).
        v_reason := 'SLOT_TAKEN';
      else
        -- Khi trigger §4 có mặt, quét này hoàn tiền cho lịch quá hạn của bệnh nhân khác; cron quét cùng lúc
        -- có thể deadlock — Postgres huỷ một bên, BE thử lại.
        update public.consultation_bookings set status = 'EXPIRED'
         where pharmacist_id = v_pay.pharmacist_id and status = 'REQUESTED' and expires_at <= v_now;
        select count(*) into v_count from public.consultation_bookings b
         where b.patient_id = v_pay.patient_id and b.ends_at > v_now
           and dfoi_consultation.booking_status(b, v_now) in ('REQUESTED', 'CONFIRMED');
        if v_count >= 3 then
          v_reason := 'REQUEST_FAILED';
        else
          begin
            insert into public.consultation_bookings (patient_id, pharmacist_id, starts_at, ends_at, topic, request_note,
                                                      expires_at, created_at)
            values (v_pay.patient_id, v_pay.pharmacist_id, v_hold.starts_at, v_hold.ends_at, v_pay.request->>'topic',
                    v_pay.request->>'requestNote', least(v_now + interval '24 hours', v_hold.starts_at - interval '1 hour'), v_now)
            returning * into v_b;
          exception when exclusion_violation then
            v_reason := 'SLOT_TAKEN';
          end;
          if v_reason is null then
            update public.payments set booking_id = v_b.id, updated_at = now() where id = v_pay.id;
            v_out := v_out || jsonb_build_object('bookingId', v_b.id, 'notify', jsonb_build_object(
              'token', (select u.fcm_token from public.users u where u.id = v_pay.pharmacist_id and u.deleted_at is null),
              'type', 'BOOKING_REQUESTED',
              'patientName', (select u.full_name from public.users u where u.id = v_pay.patient_id),
              'startsAt', v_b.starts_at));
          end if;
        end if;
      end if;
    end if;
  end if;

  if v_reason is not null then
    perform private.request_refund(v_pay.id, v_reason, null);
    v_out := v_out || jsonb_build_object('refundReason', v_reason);
  end if;
  return v_out;
end;
$fn$;

revoke execute on function public.create_consultation_payment(uuid, uuid, text, text, timestamptz, text, integer) from public, anon, authenticated;
grant  execute on function public.create_consultation_payment(uuid, uuid, text, text, timestamptz, text, integer) to service_role;
revoke execute on function public.confirm_payment(text, numeric, text) from public, anon, authenticated;
grant  execute on function public.confirm_payment(text, numeric, text) to service_role;

commit;

-- ============================================================================ §4 chốt và hoàn tiền theo trạng thái
begin;

-- D12: dược sĩ "có tham gia" phiên khi có biên nhận vào phòng, một tin nhắn của họ, hoặc một cuộc gọi
-- mà chính họ đã vào (người gọi: caller_joined_at; người nhận: callee_joined_at).
create or replace function private.pharmacist_took_part(p_session uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select exists (select 1 from public.consultation_sessions s
                  where s.id = p_session
                    and (exists (select 1 from dfoi_consultation.room_receipts r
                                  where r.session_id = s.id and r.user_id = s.pharmacist_id)
                         or exists (select 1 from public.chat_messages m
                                     where m.session_id = s.id and m.sender_id = s.pharmacist_id)
                         or exists (select 1 from public.call_records c
                                     where c.session_id = s.id
                                       and ((c.caller_id = s.pharmacist_id and c.caller_joined_at is not null)
                                         or (c.caller_id is distinct from s.pharmacist_id and c.callee_joined_at is not null)))));
$fn$;
revoke execute on function private.pharmacist_took_part(uuid) from public, anon, authenticated;

-- Chốt một phiên đã kết thúc: thanh toán PAID → SETTLED, một dòng thu nhập, một hoá đơn, hai sự kiện
-- outbox. Chạy lại vô hại: chỉ thanh toán còn PAID mới đi tiếp (và hai chỉ mục duy nhất đỡ lưng).
-- Khoá: gọi từ trigger khi hàng phiên đã bị khoá, nên thứ tự là phiên → thanh toán.
create or replace function private.settle_consultation(p_session uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_pay  public.payments%rowtype;
  v_s    public.consultation_sessions%rowtype;
  v_rate numeric;
  v_comm integer;
  v_inv  public.consultation_invoices%rowtype;
begin
  select * into v_pay from public.payments
   where session_id = p_session and purpose = 'CONSULTATION' and status = 'PAID' for update;
  if not found then
    return;
  end if;
  select * into v_s from public.consultation_sessions where id = p_session;

  -- Lịch hẹn mà dược sĩ không hề tham gia: hoàn tiền thay vì chốt. Phiên tức thì luôn chốt (dược sĩ đã nhận).
  if exists (select 1 from public.consultation_bookings where session_id = p_session)
     and not private.pharmacist_took_part(p_session) then
    perform private.request_refund(v_pay.id, 'NO_SHOW', null);
    return;
  end if;

  update public.payments set status = 'SETTLED', settled_at = now(), updated_at = now() where id = v_pay.id;

  insert into public.pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, session_id, payment_id)
  values (v_pay.pharmacist_id, 'CONSULTATION', v_pay.list_price_vnd,
          date_trunc('month', coalesce(v_s.ended_at, now()) at time zone 'Asia/Ho_Chi_Minh')::date, p_session, v_pay.id);

  -- Cố ý không raise: hàng cài đặt hỏng không được chặn consult_end; mặc định 30%.
  select coalesce(commission_rate, 0.3) into v_rate from public.platform_settings;
  v_rate := coalesce(v_rate, 0.3);
  v_comm := round(v_pay.list_price_vnd * v_rate)::integer;
  insert into public.consultation_invoices (payment_id, session_id, patient_id, pharmacist_id, details)
  values (v_pay.id, p_session, v_pay.patient_id, v_pay.pharmacist_id, jsonb_build_object(
    'sessionId', p_session, 'topic', v_s.topic,
    'startedAt', coalesce(v_s.accepted_at, v_s.created_at), 'endedAt', v_s.ended_at,
    'channels', (select coalesce(jsonb_agg(c.ch order by c.ord), '[]'::jsonb) from (
        select 1 ord, 'CHAT' ch where exists (select 1 from public.chat_messages m where m.session_id = p_session)
        union all select 2, 'VOICE' where exists (select 1 from public.call_records r
                  where r.session_id = p_session and r.type = 'VOICE' and r.connected_at is not null)
        union all select 3, 'VIDEO' where exists (select 1 from public.call_records r
                  where r.session_id = p_session and r.type = 'VIDEO' and r.connected_at is not null)) c),
    'patientName', (select u.full_name from public.users u where u.id = v_pay.patient_id),
    'pharmacistName', (select u.full_name from public.users u where u.id = v_pay.pharmacist_id),
    'tier', v_pay.tier, 'multiplier', v_pay.multiplier,
    'baseFeeVnd', round(v_pay.list_price_vnd / v_pay.multiplier)::integer, 'feeVnd', v_pay.list_price_vnd,
    'amountPaidVnd', v_pay.amount, 'gateway', v_pay.gateway, 'gatewayRef', v_pay.gateway_txn_id, 'paidAt', v_pay.paid_at,
    'commissionRate', v_rate, 'commissionVnd', v_comm, 'netVnd', v_pay.list_price_vnd - v_comm))
  returning * into v_inv;

  insert into public.payment_events (payment_id, type, recipient_id, data)
  select v_pay.id, 'INVOICE_ISSUED', r, jsonb_build_object('invoiceId', v_inv.id, 'reference', v_inv.reference)
    from unnest(array[v_pay.patient_id, v_pay.pharmacist_id]) r;
end;
$fn$;
revoke execute on function private.settle_consultation(uuid) from public, anon, authenticated;

-- D11: mọi đường đổi trạng thái phiên (063/064/065) đi qua đây, nên không đường nào quên hoàn hay chốt.
create or replace function private.sessions_money()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_pay uuid;
begin
  if old.status = 'PENDING' and new.status in ('REJECTED', 'EXPIRED', 'CANCELLED') then
    select id into v_pay from public.payments where session_id = new.id and purpose = 'CONSULTATION';
    if found then
      perform private.request_refund(v_pay,
        case new.status when 'CANCELLED' then 'CANCELLED_BY_PATIENT' else new.status end, null);
    end if;
  elsif old.status = 'ACTIVE' and new.status = 'COMPLETED' then
    perform private.settle_consultation(new.id);
  end if;
  return null;
end;
$fn$;
revoke execute on function private.sessions_money() from public, anon, authenticated;
drop trigger if exists consultation_sessions_money on public.consultation_sessions;
create trigger consultation_sessions_money after update of status on public.consultation_sessions
  for each row when (old.status is distinct from new.status) execute function private.sessions_money();

-- Lịch hẹn: vào phiên thì nối thanh toán với phiên; từ chối/hết hạn/huỷ thì hoàn tiền. Lịch cũ
-- từ thời Gold không có thanh toán nên không có dòng để hoàn, không làm gì.
create or replace function private.bookings_money()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_pay uuid;
begin
  if old.session_id is null and new.session_id is not null then
    update public.payments set session_id = new.session_id, updated_at = now()
     where booking_id = new.id and purpose = 'CONSULTATION' and session_id is null;
  end if;
  if old.status is distinct from new.status then
    select id into v_pay from public.payments where booking_id = new.id and purpose = 'CONSULTATION';
    if found then
      if old.status = 'REQUESTED' and new.status in ('REJECTED', 'EXPIRED') then
        perform private.request_refund(v_pay, new.status, null);
      elsif new.status = 'CANCELLED' and new.session_id is null then
        -- Đã vào phiên thì kết cục do trigger của phiên quyết định.
        perform private.request_refund(v_pay, 'BOOKING_CANCELLED', null);
      end if;
    end if;
  end if;
  return null;
end;
$fn$;
revoke execute on function private.bookings_money() from public, anon, authenticated;
drop trigger if exists consultation_bookings_money on public.consultation_bookings;
create trigger consultation_bookings_money after update of status, session_id on public.consultation_bookings
  for each row when (old.status is distinct from new.status or old.session_id is distinct from new.session_id)
  execute function private.bookings_money();

-- Lịch đã xác nhận, hết giờ mà không có phiên: hoàn NO_SHOW. Khoá lịch trước rồi mới tới thanh toán
-- (cùng thứ tự với trigger); `for update` kiểm lại điều kiện nên join chen vào giữa thì bị bỏ qua.
create or replace function private.refund_no_shows()
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_id uuid;
  v_n  integer := 0;
begin
  for v_id in
    select p.id from public.payments p
      join public.consultation_bookings b on b.id = p.booking_id
     where p.purpose = 'CONSULTATION' and p.status = 'PAID'
       and b.status = 'CONFIRMED' and b.ends_at <= now() and b.session_id is null
       order by b.id
       for update of b
  loop
    if private.request_refund(v_id, 'NO_SHOW', null) then
      v_n := v_n + 1;
    end if;
  end loop;
  return v_n;
end;
$fn$;
revoke execute on function private.refund_no_shows() from public, anon, authenticated;

commit;

-- Kiểm tra sau khi chạy: hai trigger có mặt, hàm private không có grant cho client.
-- select tgname from pg_trigger where tgname in ('consultation_sessions_money', 'consultation_bookings_money');
-- select proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
--  where n.nspname = 'private' and proname in ('settle_consultation', 'refund_no_shows', 'pharmacist_took_part');

-- ============================================================================ §5 hàng đợi hoàn tiền, outbox, khiếu nại
begin;

-- Mẫu claim → act → complete có lease (D5): BE nhận hàng đến hạn, gọi cổng sandbox, rồi báo kết quả.
-- Lease 10 phút đặt ngay lúc nhận, nên hai lần chạy song song không hoàn một khoản hai lần.
-- Quét lịch vắng mặt trước để NO_SHOW vào hàng đợi cùng lượt.
create or replace function public.claim_refunds(p_limit integer default 20)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_out jsonb;
begin
  perform private.refund_no_shows();
  with picked as (
    select p.id from public.payments p
     where p.status = 'REFUND_PENDING' and p.refund_escalated_at is null and p.refund_next_attempt_at <= now()
     order by p.refund_next_attempt_at, p.id
     limit greatest(coalesce(p_limit, 20), 0)
       for update skip locked
  ), upd as (
    update public.payments p
       set refund_next_attempt_at = now() + interval '10 minutes', updated_at = now()
      from picked where p.id = picked.id
    returning p.*
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'paymentId', upd.id, 'reference', upd.reference, 'gateway', upd.gateway, 'amount', upd.amount,
           'gatewayTxn', upd.gateway_txn_id, 'reason', upd.refund_reason, 'attempt', upd.refund_attempts + 1)
         order by upd.refund_requested_at, upd.id), '[]'::jsonb)
    into v_out from upd;
  return jsonb_build_object('refunds', v_out);
end;
$fn$;

-- Cổng đã hoàn: REFUND_PENDING → REFUNDED, đúng một sự kiện cho bệnh nhân. Đã REFUNDED (hoặc không
-- đang hoàn) thì không làm gì.
create or replace function public.complete_refund(p_payment uuid, p_gateway_ref text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_pay public.payments%rowtype;
begin
  select * into v_pay from public.payments where id = p_payment for update;
  if not found or v_pay.status <> 'REFUND_PENDING' then
    return jsonb_build_object('changed', false);
  end if;
  update public.payments
     set status = 'REFUNDED', refunded_at = now(), refund_gateway_ref = p_gateway_ref,
         refund_failure = null, refund_next_attempt_at = null, updated_at = now()
   where id = v_pay.id;
  insert into public.payment_events (payment_id, type, recipient_id, data)
  values (v_pay.id, 'PAYMENT_REFUNDED', v_pay.patient_id,
    jsonb_strip_nulls(jsonb_build_object('reason', v_pay.refund_reason, 'amount', v_pay.amount,
      'reportReference', (select r.reference from public.reports r where r.id = v_pay.refund_report_id))));
  return jsonb_build_object('changed', true);
end;
$fn$;

-- Cổng hoàn lỗi: tăng số lần, thử lại sau n × 30 phút; đủ 3 lần thì báo Admin (hiện ở web Admin).
create or replace function public.fail_refund(p_payment uuid, p_error text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_pay public.payments%rowtype;
  v_attempts integer;
  v_escalated boolean;
begin
  select * into v_pay from public.payments where id = p_payment for update;
  if not found or v_pay.status <> 'REFUND_PENDING' then
    raise exception 'conflict: not refunding';
  end if;
  v_attempts := v_pay.refund_attempts + 1;
  v_escalated := v_attempts >= 3;
  update public.payments
     set refund_attempts = v_attempts, refund_failure = left(p_error, 500),
         refund_escalated_at = case when v_escalated then now() else refund_escalated_at end,
         refund_next_attempt_at = case when v_escalated then null else now() + v_attempts * interval '30 minutes' end,
         updated_at = now()
   where id = v_pay.id;
  return jsonb_build_object('attempts', v_attempts, 'escalated', v_escalated);
end;
$fn$;

-- Admin cho thử lại khoản đã báo: giữ refund_attempts nên lỗi tiếp là báo ngay.
create or replace function public.admin_retry_refund(p_admin uuid, p_payment uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_id uuid;
begin
  perform private.require_admin(p_admin);
  -- Chỉ hàng đã báo Admin: hàng job đang giữ (lease 10 phút) mà mở lại thì lần chạy sau gọi cổng lần hai.
  update public.payments
     set refund_escalated_at = null, refund_next_attempt_at = now(), updated_at = now()
   where id = p_payment and status = 'REFUND_PENDING' and refund_escalated_at is not null
  returning id into v_id;
  if v_id is null then
    raise exception 'conflict: not an escalated refund';
  end if;
  return jsonb_build_object('id', v_id, 'status', 'REFUND_PENDING');
end;
$fn$;

-- Chấp nhận khiếu nại kèm hoàn tiền. Khoá báo cáo trước (admin_update_report), rồi mới tới thanh toán
-- (request_refund). Gọi lại cho cùng báo cáo không hoàn hai lần (request_refund chỉ đổi từ SETTLED);
-- lỗi sau khi cập nhật báo cáo thì cả giao dịch lùi.
create or replace function public.admin_resolve_report_with_refund(p_admin uuid, p_report uuid, p_admin_notes text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_session uuid;
  v_pay public.payments%rowtype;
  v_report jsonb;
begin
  perform private.require_admin(p_admin);
  select r.session_id into v_session from public.reports r where r.id = p_report;
  if not found then
    raise exception 'not found: report';
  end if;
  if v_session is null then
    raise exception 'invalid: report has no session';
  end if;
  select * into v_pay from public.payments where session_id = v_session and purpose = 'CONSULTATION';
  if not found or not (v_pay.status = 'SETTLED'
      or (v_pay.status in ('REFUND_PENDING', 'REFUNDED') and v_pay.refund_reason = 'COMPLAINT' and v_pay.refund_report_id = p_report)) then
    raise exception 'conflict: nothing to refund';
  end if;
  v_report := public.admin_update_report(p_admin, p_report, 'RESOLVED', p_admin_notes);
  perform private.request_refund(v_pay.id, 'COMPLAINT', p_report);
  select * into v_pay from public.payments where id = v_pay.id;
  if v_pay.refund_reason is distinct from 'COMPLAINT' or v_pay.refund_report_id is distinct from p_report then
    raise exception 'conflict: nothing to refund'; -- thanh toán đổi trạng thái giữa chừng
  end if;
  return jsonb_build_object('report', v_report,
    'payment', jsonb_build_object('id', v_pay.id, 'status', v_pay.status, 'refundReason', v_pay.refund_reason));
end;
$fn$;

-- Outbox push (D14): nhận tối đa p_limit sự kiện chưa gửi, lease 2 phút, tối đa 5 lần.
-- role suy từ thanh toán: người nhận là bệnh nhân hay dược sĩ.
create or replace function public.claim_payment_events(p_limit integer default 50)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_out jsonb;
begin
  with picked as (
    select e.id from public.payment_events e
     where e.sent_at is null and e.attempts < 5 and (e.lease_until is null or e.lease_until < now())
     order by e.id
     limit greatest(coalesce(p_limit, 50), 0)
       for update skip locked
  ), upd as (
    update public.payment_events e
       set lease_until = now() + interval '2 minutes', attempts = e.attempts + 1
      from picked where e.id = picked.id
    returning e.*
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', upd.id, 'type', upd.type, 'paymentId', upd.payment_id, 'recipientId', upd.recipient_id,
           'role', case when upd.recipient_id = p.patient_id then 'PATIENT' else 'PHARMACIST' end,
           'token', u.fcm_token, 'data', upd.data) order by upd.id), '[]'::jsonb)
    into v_out
    from upd
    join public.payments p on p.id = upd.payment_id
    left join public.users u on u.id = upd.recipient_id;
  return jsonb_build_object('events', v_out);
end;
$fn$;

create or replace function public.ack_payment_event(p_id bigint, p_sent boolean)
returns void
language sql
security definer
set search_path = ''
as $fn$
  update public.payment_events
     -- Gửi lỗi thì giữ lease 2 phút của lần claim: không vòng lại ngay và đốt hết 5 lần trong vài giây.
     set lease_until = case when p_sent then null else lease_until end,
         sent_at = case when p_sent then now() else sent_at end
   where id = p_id;
$fn$;

-- Chỉ service_role. Default privileges của Supabase cấp cho anon/authenticated nên phải thu rõ.
do $$
declare f text;
begin
  foreach f in array array[
    'claim_refunds(integer)', 'complete_refund(uuid, text)', 'fail_refund(uuid, text)',
    'admin_retry_refund(uuid, uuid)', 'admin_resolve_report_with_refund(uuid, uuid, text)',
    'claim_payment_events(integer)', 'ack_payment_event(bigint, boolean)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
commit;

-- ============================================================================ §6 kiểm tra sau khi chạy
-- Policy của bảng mới: platform_settings / consultation_price_tiers (select, authenticated);
-- payments "payments read as pharmacist"; pharmacist_earnings "earnings read own";
-- consultation_invoices "invoices read own"; consultation_slot_holds và payment_events: 0 policy, cố ý.
-- select tablename, policyname, cmd from pg_policies
--  where tablename in ('platform_settings', 'consultation_price_tiers', 'consultation_slot_holds',
--    'pharmacist_earnings', 'consultation_invoices', 'payment_events') or policyname = 'payments read as pharmacist'
--  order by 1, 2;
--
-- Grant của mọi hàm mới: chỉ service_role (authenticated_can = false), trừ consultation_fee còn cho authenticated.
-- select p.proname, has_function_privilege('authenticated', p.oid, 'EXECUTE') as authenticated_can,
--        has_function_privilege('service_role', p.oid, 'EXECUTE') as service_role_can
--   from pg_proc p join pg_namespace n on n.oid = p.pronamespace
--  where n.nspname = 'public' and p.proname in ('consultation_fee', 'consultation_fees', 'admin_set_years_experience',
--    'admin_update_pricing', 'create_consultation_payment', 'confirm_payment', 'fail_payment', 'claim_refunds',
--    'complete_refund', 'fail_refund', 'admin_retry_refund', 'admin_resolve_report_with_refund',
--    'claim_payment_events', 'ack_payment_event')
--  order by 1;
--
-- Gold ngừng bán, FAMILY còn bán:
-- select code, sellable, includes_consultation from public.subscription_packages order by 1;
--
-- Không còn kỳ Gold nào đang chạy → 0:
-- select count(*) from public.subscriptions where package = 'GOLD' and cancelled_at is null and now() < ends_at;
--
-- Giá mỗi dược sĩ (tier, multiplier, fee_vnd):
-- select * from public.consultation_fees(array(select user_id from public.pharmacist_profiles));
