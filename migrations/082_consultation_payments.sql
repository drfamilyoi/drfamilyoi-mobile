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
insert into public.consultation_price_tiers (tier, min_years, multiplier)
values (1, 0, 1.0), (2, 3, 1.5), (3, 5, 2.0), (4, 10, 3.0)
on conflict (tier) do nothing;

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
                 or (x->>'multiplier')::numeric not between 0.1 and 99.9)
     or (select count(distinct (x->>'tier')::numeric) from jsonb_array_elements(p_tiers) x) <> v_n
     or (select count(distinct (x->>'minYears')::numeric) from jsonb_array_elements(p_tiers) x) <> v_n
     or not exists (select 1 from jsonb_array_elements(p_tiers) x where (x->>'minYears')::numeric = 0) then
    raise exception 'invalid: tiers';
  end if;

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

-- Số năm quyết định giá: dược sĩ không tự sửa nữa (018 mở 7 cột, còn 6).
revoke update (years_experience) on public.pharmacist_profiles from authenticated;

commit;
