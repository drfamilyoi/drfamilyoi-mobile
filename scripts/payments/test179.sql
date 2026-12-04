-- Kiểm 179 (DFOI-498) trên dữ liệu thật, trong một giao dịch rồi huỷ: khối cuối luôn raise để rollback.
-- Kết quả nằm trong thông báo lỗi "TEST179 {...}"; mọi khoá "ok_*" phải là true.
do $$
declare
  v_order uuid;
  v_rx uuid;
  v_out jsonb := '{}'::jsonb;
begin
  select id into v_order from public.orders order by created_at desc limit 1;
  select id into v_rx from private.prescription_purchase_requests order by created_at desc limit 1;

  update public.orders set delivery_fee_vnd = 0 where id = v_order;
  update public.orders set delivery_fee_vnd = 100000 where id = v_order;
  v_out := v_out || '{"ok_order_0_and_100000": true}';
  begin
    update public.orders set delivery_fee_vnd = 100001 where id = v_order;
    v_out := v_out || '{"ok_order_100001": false}';
  exception when check_violation then
    v_out := v_out || '{"ok_order_100001": true}';
  end;

  update private.prescription_purchase_requests set quote_delivery_fee_vnd = 100000 where id = v_rx;
  v_out := v_out || '{"ok_quote_100000": true}';
  begin
    update private.prescription_purchase_requests set quote_delivery_fee_vnd = 100001 where id = v_rx;
    v_out := v_out || '{"ok_quote_100001": false}';
  exception when check_violation then
    v_out := v_out || '{"ok_quote_100001": true}';
  end;

  raise exception 'TEST179 %', v_out;
end $$;
