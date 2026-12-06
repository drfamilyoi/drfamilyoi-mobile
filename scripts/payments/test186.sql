-- Kiểm 186 trên dữ liệu thật, trong một giao dịch rồi huỷ: khối cuối luôn raise để rollback.
-- Chạy sau 186. Kết quả nằm trong thông báo lỗi "TEST186 {...}"; mọi khoá "ok_*" phải là true.
do $$
declare
  v_pharm   uuid;
  v_patient uuid;
  v_drugs   uuid[];
  v_cart    uuid;
  v_per     numeric;
  v_req     uuid := gen_random_uuid();
  o         uuid;
  v_out     jsonb := '{}'::jsonb;
begin
  select pp.user_id into v_pharm from public.pharmacist_profiles pp
   where private.plan_pharmacist_ok(pp.user_id, false) limit 1;
  select id into v_patient from public.users
   where role in ('USER','PATIENT','HOST','MEMBER') and deleted_at is null and id <> v_pharm limit 1;
  -- Thuốc giỏ từ các dòng giỏ đã có (quét cả dược thư mất vài phút).
  select d.id, private.pack_count(d.dong_goi::text) into v_cart, v_per
    from public.commercial_drugs d
   where d.id in (select commercial_drug_id from public.order_items where prescription_line_index is null)
     and private.order_drug_online_ok(d.id) and private.pack_count(d.dong_goi::text) between 2 and 500 limit 1;
  select array_agg(id) into v_drugs from (select id from public.commercial_drugs
   where private.order_drug_online_ok(id) and id <> v_cart limit 3) x;

  v_out := v_out || jsonb_build_object('ok_pack_count',
    private.pack_count('Hộp 10 vỉ x 10 viên') = 100 and private.pack_count('Hộp 20 gói x 3g') = 20
    and private.pack_count(E'Hộp 1 vỉ x 10 viên\nHộp 2 vỉ x 10 viên') = 10
    and private.pack_count('Hộp 3 vỉ hoặc 9 vỉ hoặc 10 vỉ x 10 viên') is null
    and private.pack_count('Túi 100ml') is null and private.pack_count('Viên') is null);

  insert into private.prescription_purchase_requests (id, patient_id, pharmacist_id, status, drugs)
  values (v_req, v_patient, v_pharm, 'REVIEWING', jsonb_build_array(
    jsonb_build_object('name', 'TEST186 gói', 'details', '', 'drugId', v_drugs[1],
      'rx', '{"dose":1,"doseUnit":"gói","timesPerDay":2,"days":5,"instructions":"Uống sau ăn"}'::jsonb),
    jsonb_build_object('name', 'TEST186 hộp tối', 'details', '', 'drugId', v_drugs[2],
      'rx', '{"dose":1,"doseUnit":"viên","timesPerDay":1,"days":10,"instructions":"Uống trước khi ngủ"}'::jsonb),
    jsonb_build_object('name', 'TEST186 viên', 'details', '', 'drugId', v_drugs[3],
      'rx', '{"dose":1,"doseUnit":"viên","timesPerDay":2,"days":10,"instructions":"Uống sau ăn"}'::jsonb)));
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_pharm, 'role', 'authenticated')::text, true);
  perform public.prescription_purchase_quote_with_counter(v_req, jsonb_build_array(
    jsonb_build_object('classification', 'OTC', 'packaging', 'Gói', 'unitPriceVnd', 1000, 'rxConfirmed', true),
    jsonb_build_object('classification', 'OTC', 'packaging', 'Hộp', 'unitPriceVnd', 1000, 'rxConfirmed', true),
    jsonb_build_object('classification', 'OTC', 'packaging', 'Viên', 'unitPriceVnd', 1000, 'rxConfirmed', true)),
    0, null, null);

  perform set_config('request.jwt.claims', '', true);
  insert into public.orders (user_id, pharmacist_id, delivery_method, status, prescription_id)
  values (v_patient, v_pharm, 'PICKUP', 'SHIPPING', v_req) returning id into o;
  insert into public.order_items (order_id, commercial_drug_id, drug_name, quantity, packaging, prescription_line_index) values
    (o, v_drugs[1], 'TEST186 gói', 6, 'Gói', 0),
    (o, v_drugs[2], 'TEST186 hộp tối', 1, 'Hộp', 1),
    (o, v_drugs[3], 'TEST186 viên', 20, 'Viên', 2),
    (o, v_cart, 'TEST186 giỏ', 2, null, null);
  perform public.order_received(v_patient, o);

  v_out := v_out || jsonb_build_object(
    -- Quy cách trùng đơn vị liều: số mua.
    'ok_same_unit', (select stock_quantity from public.medication_plans
                      where patient_id = v_patient and custom_medicine_name = 'TEST186 gói') = 6,
    'ok_viên', (select stock_quantity from public.medication_plans
                 where patient_id = v_patient and custom_medicine_name = 'TEST186 viên') = 20,
    -- Hộp không ghi số viên, thuốc trước khi ngủ (không xếp giờ): đủ liệu trình 1 × 1 × 10, không còn "1 viên".
    'ok_box_course', (select stock_quantity from public.medication_plans
                       where patient_id = v_patient and custom_medicine_name = 'TEST186 hộp tối') = 10,
    -- Giỏ: quy cách dược thư "Hộp N vỉ x M viên" → 2 × N × M.
    'ok_cart_pack', (select stock_quantity from public.medication_plans
                      where patient_id = v_patient and custom_medicine_name = 'TEST186 giỏ') = 2 * v_per);

  raise exception 'TEST186 %', v_out;
end $$;
