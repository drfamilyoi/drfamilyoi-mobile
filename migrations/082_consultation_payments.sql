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
