-- 116_block_plan_downgrade.sql — DFOI-385 (Huy, 13/11/2026).
--
-- ĐÃ CHẠY trên live 13/11/2026. 114 (DFOI-398) chạy SAU và dựng trên hàm này (giữ kiểm tra gói thấp hơn, thêm khoá
-- một thanh toán mở). **Đừng chạy lại 116 sau 114** — sẽ mất khoá của 114; lỡ chạy thì chạy lại 114.
--
-- Không mua được gói THẤP hơn gói đang hiệu lực của chính mình (đang "Sức khỏe là Vàng" thì không mua "Gia đình là
-- số 1"). Chỉ được gia hạn cùng gói (mọi kỳ hạn, nối tiếp ngày hết hạn — như cũ) hoặc nâng lên gói cao hơn (bắt đầu
-- ngay — như cũ). Xuống gói chỉ qua huỷ/hết hạn (DFOI-233/295). "Gói đang hiệu lực" = gói của chính người mua
-- (`active_package`), không tính gói của chủ nhóm. Hạng gói = `subscription_packages.sort` (FREE 1 < FAMILY 2 < GOLD 3).
--
-- `create_subscription_payment` lấy nguyên từ live (13/11, bản 096) + một kiểm tra: gói xin mua có `sort` nhỏ hơn
-- gói đang hiệu lực → `conflict: lower plan than active`. BE cũng kiểm trước (409 `lower plan than active`); đây là
-- lớp chặn cuối cho mọi đường gọi.
--
-- Chạy được trước hay sau khi deploy BE / cài app (BE cũ gặp lỗi này thì trả 5xx thay vì 409 — chỉ khi ai đó cố mua
-- gói thấp hơn). Chạy sau 096.

begin;

create or replace function public.create_subscription_payment(p_user uuid, p_package text, p_gateway text,
                                                              p_charge_vnd integer default null,
                                                              p_period text default 'MONTHLY')
returns table (id uuid, reference text, order_code bigint, amount numeric, created_at timestamptz)
language plpgsql security definer set search_path = '' as $$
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
  -- DFOI-385: không xuống gói khi gói cao hơn còn hiệu lực.
  if exists (select 1 from public.subscription_packages cur, public.subscription_packages req
              where cur.code = public.active_package(p_user) and req.code = p_package and req.sort < cur.sort) then
    raise exception 'conflict: lower plan than active';
  end if;

  return query
    insert into public.payments as p (patient_id, amount, list_price_vnd, package, gateway, payment_method, status, period)
    values (p_user, coalesce(p_charge_vnd, v_price), v_price, p_package, p_gateway, p_gateway, 'PENDING', p_period)
    returning p.id, p.reference, p.order_code, p.amount, p.created_at;
end;
$$;

commit;

-- Kiểm (SQL editor):
--   select pg_get_functiondef('public.create_subscription_payment(uuid, text, text, integer, text)'::regprocedure)
--          like '%lower plan than active%';                                                       → true
--   Mô phỏng (tự hoàn tác) với test.gold1 (đang GOLD):
--   do $$ begin
--     perform * from public.create_subscription_payment('<id test.gold1>', 'FAMILY', 'VNPAY');
--     raise exception 'SAI: vẫn tạo được thanh toán FAMILY';
--   exception when others then
--     if sqlerrm <> 'conflict: lower plan than active' then raise; end if;
--     raise exception 'ĐÚNG: % — đã hoàn tác', sqlerrm;
--   end $$;
--   Cùng gói / nâng gói vẫn tạo được (GOLD → GOLD, FAMILY → GOLD): thử trong khối tương tự rồi raise để hoàn tác.
-- Gỡ: chạy lại khối create_subscription_payment của 096 (file này không đổi gì khác).
