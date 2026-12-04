-- Kiểm 182 (DFOI-497) trên dữ liệu thật, trong một giao dịch rồi huỷ: khối cuối luôn raise để rollback.
-- Chạy sau 179–182. Kết quả nằm trong thông báo lỗi "TEST182 {...}"; mọi khoá "ok_*" phải là true.
do $$
declare
  v_pharm uuid;
  v_patient uuid;
  v_drugs uuid[];
  o uuid;
  i1 uuid;
  i2 uuid;
  d jsonb;
  v_code text;
  v_today date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
  p public.medication_plans%rowtype;
  v_out jsonb := '{}'::jsonb;
begin
  select pp.user_id into v_pharm from public.pharmacist_profiles pp
   where private.plan_pharmacist_ok(pp.user_id, false) limit 1;
  select id into v_patient from public.users
   where role in ('USER','PATIENT','HOST','MEMBER') and deleted_at is null and id <> v_pharm limit 1;
  select array_agg(id) into v_drugs from (select id from public.commercial_drugs where private.order_drug_online_ok(id) limit 2) x;
  insert into public.orders (user_id, pharmacist_id, delivery_method, status)
  values (v_patient, v_pharm, 'PICKUP', 'ACCEPTED') returning id into o;
  insert into public.order_items (order_id, commercial_drug_id, drug_name, quantity)
  values (o, v_drugs[1], 'TEST182 thuốc A', 2) returning id into i1;
  insert into public.order_items (order_id, commercial_drug_id, drug_name, quantity)
  values (o, v_drugs[2], 'TEST182 thuốc B', 1) returning id into i2;

  -- 1. Liều sai bị từ chối.
  begin
    perform public.order_price(v_pharm, o, jsonb_build_object('items', jsonb_build_array(
      jsonb_build_object('id', i1, 'unitPriceVnd', 10000, 'rx', '{"dose":0}'::jsonb),
      jsonb_build_object('id', i2, 'unitPriceVnd', 5000))));
    v_out := v_out || '{"ok_bad_dose": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_bad_dose', sqlerrm like 'invalid: dosage change%');
  end;
  -- 2. Phí giao > 100.000 bị từ chối.
  begin
    perform public.order_price(v_pharm, o, jsonb_build_object('deliveryFeeVnd', 100001, 'items', jsonb_build_array(
      jsonb_build_object('id', i1, 'unitPriceVnd', 10000), jsonb_build_object('id', i2, 'unitPriceVnd', 5000))));
    v_out := v_out || '{"ok_fee_cap": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_fee_cap', sqlerrm like 'invalid: delivery fee%');
  end;

  -- 3. Liều đầu tiên cho thuốc giỏ hàng: không cần lý do.
  d := public.order_price(v_pharm, o, jsonb_build_object('items', jsonb_build_array(
    jsonb_build_object('id', i1, 'unitPriceVnd', 10000,
      'rx', '{"dose":1,"doseUnit":"viên","timesPerDay":2,"days":5,"instructions":"Uống sau ăn"}'::jsonb),
    jsonb_build_object('id', i2, 'unitPriceVnd', 5000))));
  v_out := v_out || jsonb_build_object(
    'ok_dto_rx', (select x -> 'rx' ->> 'days' = '5' from jsonb_array_elements(d -> 'items') x where x ->> 'id' = i1::text),
    'ok_dto_original_empty', (select x -> 'rxOriginal' = '{}'::jsonb from jsonb_array_elements(d -> 'items') x where x ->> 'id' = i1::text),
    'ok_dto_no_rx', (select x -> 'rx' = 'null'::jsonb from jsonb_array_elements(d -> 'items') x where x ->> 'id' = i2::text),
    'ok_who', (select rx_changed_by = v_pharm and rx_changed_at is not null from public.order_items where id = i1));

  -- 4. Đã thanh toán thì order_price không chạy nữa.
  begin
    perform public.order_price(v_pharm, o, jsonb_build_object('items', jsonb_build_array(
      jsonb_build_object('id', i1, 'unitPriceVnd', 10000, 'rx', '{"days":3}'::jsonb, 'rxReason', 'x'),
      jsonb_build_object('id', i2, 'unitPriceVnd', 5000))));
    v_out := v_out || '{"ok_locked": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_locked', sqlerrm like 'conflict: order is%');
  end;

  -- 5. Đã nhận hàng: thuốc A theo liều cuối, thuốc B như cũ.
  update public.orders set status = 'SHIPPING' where id = o;
  perform public.order_received(v_patient, o);
  select private.order_code(x) into v_code from public.orders x where x.id = o;
  select * into p from public.medication_plans
   where patient_id = v_patient and custom_medicine_name = 'TEST182 thuốc A' and start_date = v_today;
  v_out := v_out || jsonb_build_object(
    'ok_dose', p.dosage = '1 viên',
    'ok_end', p.end_date = v_today + 4,
    'ok_instructions', p.instructions = 'Ngày 2 lần. Uống sau ăn. Thêm tự động từ đơn ' || v_code || '. Mở thuốc để đặt giờ uống.');
  select * into p from public.medication_plans
   where patient_id = v_patient and custom_medicine_name = 'TEST182 thuốc B' and start_date = v_today;
  v_out := v_out || jsonb_build_object(
    'ok_default_dose', p.dosage = '1',
    'ok_default_end', p.end_date = date '9999-12-31',
    'ok_default_instructions', p.instructions = 'Thêm tự động từ đơn ' || v_code || '. Mở thuốc để đặt giờ uống.');

  raise exception 'TEST182 %', v_out;
end $$;
