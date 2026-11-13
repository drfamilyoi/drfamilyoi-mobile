-- 114_one_open_subscription_checkout (DFOI-398)
--
-- Hai máy cùng tài khoản bấm "Thanh toán" gần như cùng lúc thì mở được hai thanh toán gói và trả tiền hai lần.
-- Không mất kỳ nào (activate_subscription của 096 khoá users và nối kỳ thứ hai vào sau kỳ thứ nhất), nhưng người
-- dùng không định mua hai kỳ. Từ bản này mỗi tài khoản chỉ có **một** thanh toán gói đang mở:
--
--   create_subscription_payment khoá hàng users (cùng thứ tự khoá với confirm_payment của 082: users → payments)
--   rồi từ chối `conflict: checkout in progress <id>` khi còn một thanh toán gói PENDING tạo chưa tới 15 phút.
--   BE trả 409 {"error": "checkout in progress"}; app (S38) tự đọc dòng PENDING của mình, cho chờ hoặc huỷ nó
--   qua POST /payments/{id}/cancel (BE hỏi cổng trước: vừa trả xong thì ghi PAID, không huỷ).
--
-- 15 phút = thời hạn trang của VNPay và PayOS (VnpayGateway.EXPIRES). Quá hạn đó trang của cổng không trả được
-- nữa, nên dòng PENDING cũ (reconcile đóng sau 2 giờ) không chặn ai.
-- ponytail: kiểm trong hàm dưới khoá hàng, không phải unique index — index không chứa được "tạo chưa tới 15 phút".
-- Mọi thanh toán gói đều đi qua hàm này, nên khoá là đủ. MoMo không đặt hạn trang: trả muộn sau 15 phút trong lúc
-- đã mở thanh toán mới thì vẫn ra hai kỳ nối nhau như trước, không mất tiền.
--
-- Theo **tài khoản**, không theo nhóm gia đình: gói thuộc từng người (subscriptions.user_id), thành viên tự mua
-- gói của mình là một giao dịch hợp lệ khác (098).
--
-- Chỉ `create or replace` hàm, giữ nguyên chữ ký của 096: chạy lại được. Chạy trước hay sau BE/app đều được —
-- BE cũ gặp lỗi này thì trả 502 (app báo "Không mở được cổng thanh toán"), nên chạy cùng lúc deploy BE.
--
-- Dựng trên bản live 13/11 = 096 + kiểm tra DFOI-385 của 116 (Huy, `conflict: lower plan than active`). Giữ nguyên
-- kiểm tra đó; chạy lại 116 sau file này thì mất khoá một-thanh-toán-mở — lỡ chạy thì chạy lại 114.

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
  v_open  uuid;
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
  -- no key update như confirm_payment (082): FOR UPDATE sẽ deadlock với kiểm khoá ngoại tới users.
  perform 1 from public.users u where u.id = p_user for no key update;
  if not found then
    raise exception 'user not found';
  end if;
  -- DFOI-385 (116): không xuống gói khi gói cao hơn còn hiệu lực.
  if exists (select 1 from public.subscription_packages cur, public.subscription_packages req
              where cur.code = public.active_package(p_user) and req.code = p_package and req.sort < cur.sort) then
    raise exception 'conflict: lower plan than active';
  end if;

  select p.id into v_open
    from public.payments p
   where p.patient_id = p_user and p.purpose = 'SUBSCRIPTION' and p.status = 'PENDING'
     and p.created_at > now() - interval '15 minutes'
   order by p.created_at desc
   limit 1;
  if v_open is not null then
    raise exception 'conflict: checkout in progress %', v_open;
  end if;

  return query
    insert into public.payments as p (patient_id, amount, list_price_vnd, package, gateway, payment_method, status, period)
    values (p_user, coalesce(p_charge_vnd, v_price), v_price, p_package, p_gateway, p_gateway, 'PENDING', p_period)
    returning p.id, p.reference, p.order_code, p.amount, p.created_at;
end;
$fn$;
revoke execute on function public.create_subscription_payment(uuid, text, text, integer, text) from public, anon, authenticated;
grant  execute on function public.create_subscription_payment(uuid, text, text, integer, text) to service_role;

-- Kiểm (SQL editor, sau khi chạy):
--   select p.oid::regprocedure from pg_proc p where proname = 'create_subscription_payment';  → đúng 1 dòng, 5 tham số.
--   select position('checkout in progress' in pg_get_functiondef('public.create_subscription_payment(uuid,text,text,integer,text)'::regprocedure)) > 0;  → true
--   … và position('lower plan than active' in …) > 0 → true (kiểm tra 385 còn nguyên)
--   Hành vi: scripts/payments/test114.mjs (PGlite, tuần tự: lần mở thứ hai trong 15 phút → `conflict:`).
--   Song song thật (live, sau khi chạy): hai máy cùng tài khoản bấm "Thanh toán" cùng lúc → một máy mở cổng, máy kia
--   hiện "Đang có giao dịch chưa xong"; `select count(*) from payments where patient_id = '<uid>' and status = 'PENDING'
--   and purpose = 'SUBSCRIPTION' and created_at > now() - interval '15 minutes'` → 1.
