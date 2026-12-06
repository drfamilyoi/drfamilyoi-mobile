-- Kiểm 183 trên dữ liệu thật, trong một giao dịch rồi huỷ: khối cuối luôn raise để rollback.
-- Chạy sau 183. Kết quả nằm trong thông báo lỗi "TEST183 {...}"; mọi khoá "ok_*" phải là true.
-- Sau 183, bước chỉnh liều và bước 5 của test182.sql không còn đúng — cố ý.
-- Sau 184, bước 2 (khoá rx dòng toa) chỉ đúng với toa đã gửi báo giá; toa còn đang xem thì dược sĩ sửa được — cố ý.
do $$
declare
  v_pharm   uuid;
  v_patient uuid;
  v_drugs   uuid[];
  o         uuid;
  i1        uuid;
  v_req     uuid := gen_random_uuid();
  v_today   date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
  v_b       time;
  v_d       time;
  v_res     jsonb;
  p         public.medication_plans%rowtype;
  v_old_e   uuid;
  v_old_g   uuid;
  v_out     jsonb := '{}'::jsonb;
begin
  select pp.user_id into v_pharm from public.pharmacist_profiles pp
   where private.plan_pharmacist_ok(pp.user_id, false) limit 1;
  select id into v_patient from public.users
   where role in ('USER','PATIENT','HOST','MEMBER') and deleted_at is null and id <> v_pharm limit 1;
  select array_agg(id) into v_drugs from (select id from public.commercial_drugs where private.order_drug_online_ok(id) limit 7) x;
  select coalesce(h.breakfast_time, '07:00'), coalesce(h.dinner_time, '18:30') into v_b, v_d
    from (select 1) one left join public.health_profiles h on h.user_id = v_patient;

  -- 1. Liều dòng đơn không đổi được.
  insert into public.orders (user_id, pharmacist_id, delivery_method, status)
  values (v_patient, v_pharm, 'PICKUP', 'ACCEPTED') returning id into o;
  insert into public.order_items (order_id, commercial_drug_id, drug_name, quantity, packaging, rx)
  values (o, v_drugs[1], 'TEST183 thuốc A', 1, 'Hộp',
          '{"dose":1,"doseUnit":"viên","timesPerDay":2,"days":5,"instructions":"Uống sau ăn"}')
  returning id into i1;
  begin
    perform public.order_price(v_pharm, o, jsonb_build_object('items', jsonb_build_array(
      jsonb_build_object('id', i1, 'unitPriceVnd', 10000,
        'rx', '{"dose":2,"doseUnit":"viên","timesPerDay":2,"days":5}'::jsonb, 'rxReason', 'thử'))));
    v_out := v_out || '{"ok_order_locked": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_order_locked', sqlerrm like 'invalid: dosage follows%');
  end;
  -- Lên đơn không kèm liều vẫn được.
  perform public.order_price(v_pharm, o, jsonb_build_object('items', jsonb_build_array(
    jsonb_build_object('id', i1, 'unitPriceVnd', 10000))));
  v_out := v_out || jsonb_build_object('ok_price_without_rx',
    (select status from public.orders where id = o) = 'AWAITING_PAYMENT');

  -- 2. Liều dòng toa không đổi được; đổi khoá khác của dòng vẫn được.
  insert into private.prescription_purchase_requests (id, patient_id, drugs)
  values (v_req, v_patient, '[{"name":"TEST183 toa","details":"","rx":{"dose":1}}]');
  begin
    update private.prescription_purchase_requests
       set drugs = '[{"name":"TEST183 toa","details":"","rx":{"dose":2}}]' where id = v_req;
    v_out := v_out || '{"ok_rx_locked": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_rx_locked', sqlerrm like 'invalid: dosage follows%');
  end;
  update private.prescription_purchase_requests
     set drugs = '[{"name":"TEST183 toa","details":"","rx":{"dose":1},"classification":"ETC"}]' where id = v_req;
  v_out := v_out || '{"ok_other_keys_free": true}';

  -- 3. Nhận hàng: thuốc vào lịch uống.
  -- E: đang dùng 1 lần/ngày, toa mới 2 lần/ngày → thuốc cũ ngưng, thuốc mới theo toa, giữ tồn + chuông.
  -- F: đang dùng, dòng không có liều → chỉ nạp thêm.
  -- G: đang dùng đúng liều + số lần, giờ tự đặt 08:00 → chỉ nạp thêm, giữ giờ, kéo ngày kết thúc.
  -- Dòng giỏ lấy quy cách từ dược thư (trigger order_item_packaging), nên tồn = cả liệu trình.
  insert into public.medication_plans (patient_id, custom_medicine_name, dosage, frequency_type,
                                       stock_quantity, start_date, end_date, status, alarm_enabled, remind_before)
  values (v_patient, 'TEST183 thuốc E', '1 viên', 'daily', 5, v_today, v_today + 10, 'ACTIVE', false, true)
  returning id into v_old_e;
  insert into public.medication_plans (patient_id, custom_medicine_name, dosage, frequency_type,
                                       stock_quantity, start_date, end_date, status)
  values (v_patient, 'TEST183 thuốc F', '1 viên', 'daily', 4, v_today, v_today + 10, 'ACTIVE');
  insert into public.medication_plans (patient_id, custom_medicine_name, dosage, frequency_type,
                                       stock_quantity, start_date, end_date, status)
  values (v_patient, 'TEST183 thuốc G', '2 (Viên)', 'daily', 3, v_today, v_today + 2, 'ACTIVE')
  returning id into v_old_g;
  insert into public.medication_schedules (plan_id, reminder_time) values (v_old_g, '08:00');
  insert into public.order_items (order_id, commercial_drug_id, drug_name, quantity, packaging, rx) values
    (o, v_drugs[2], 'TEST183 thuốc B', 1, 'Hộp', '{"dose":1,"doseUnit":"viên","timesPerDay":1,"instructions":"Uống trước khi ngủ"}'),
    (o, v_drugs[3], 'TEST183 thuốc C', 3, 'Hộp', null),
    (o, v_drugs[4], 'TEST183 thuốc D', 18, 'Viên', '{"dose":2,"doseUnit":"viên","timesPerDay":3,"days":3,"instructions":"Uống trước ăn"}'),
    (o, v_drugs[5], 'TEST183 thuốc E', 10, 'Viên', '{"dose":1,"doseUnit":"viên","timesPerDay":2,"days":7}'),
    (o, v_drugs[6], 'TEST183 thuốc F', 6, 'Viên', null),
    (o, v_drugs[7], 'TEST183 thuốc G', 1, 'Hộp', '{"dose":2,"doseUnit":"viên","timesPerDay":1,"days":10}');
  update public.orders set status = 'SHIPPING' where id = o;
  v_res := public.order_received(v_patient, o);
  v_out := v_out || jsonb_build_object(
    'ok_added', (v_res ->> 'addedPlans')::int = 7,
    'ok_scheduled', (v_res ->> 'scheduledPlans')::int = 4);

  select * into p from public.medication_plans where patient_id = v_patient and custom_medicine_name = 'TEST183 thuốc A';
  v_out := v_out || jsonb_build_object(
    'ok_a_meal', p.schedule_mode = 'MEAL' and p.meal_offset_minutes = 30 and p.instructions = 'Bữa ăn: Sau ăn',
    'ok_a_dose', p.dosage = '1 viên' and p.end_date = v_today + 4 and p.stock_quantity = 10,
    'ok_a_slots', (select array_agg(s.meal || '@' || s.reminder_time::text order by s.reminder_time)
                     from public.medication_schedules s where s.plan_id = p.id)
                  = array['BREAKFAST@' || (v_b + interval '30 minutes')::time::text,
                          'DINNER@' || (v_d + interval '30 minutes')::time::text]);

  select * into p from public.medication_plans where patient_id = v_patient and custom_medicine_name = 'TEST183 thuốc B';
  v_out := v_out || jsonb_build_object('ok_b_bedtime_unscheduled', p.schedule_mode = 'CUSTOM'
    and not exists (select 1 from public.medication_schedules s where s.plan_id = p.id)
    and p.instructions like '%Mở thuốc để đặt giờ uống.');

  select * into p from public.medication_plans where patient_id = v_patient and custom_medicine_name = 'TEST183 thuốc C';
  v_out := v_out || jsonb_build_object('ok_c_no_rx', p.dosage = '1' and p.end_date = date '9999-12-31'
    and p.stock_quantity = 3 and not exists (select 1 from public.medication_schedules s where s.plan_id = p.id));

  select * into p from public.medication_plans where patient_id = v_patient and custom_medicine_name = 'TEST183 thuốc D';
  v_out := v_out || jsonb_build_object(
    'ok_d_before_meal', p.meal_offset_minutes = -30 and p.instructions = 'Bữa ăn: Trước ăn' and p.stock_quantity = 18,
    'ok_d_three_slots', (select count(*) from public.medication_schedules s where s.plan_id = p.id) = 3);

  select * into p from public.medication_plans
   where patient_id = v_patient and custom_medicine_name = 'TEST183 thuốc E' and status = 'ACTIVE';
  v_out := v_out || jsonb_build_object(
    'ok_e_old_stopped', (select status = 'COMPLETED' and tracking_ended_at is not null and not alarm_enabled
                           from public.medication_plans where id = v_old_e),
    'ok_e_new_dose', p.id <> v_old_e and p.dosage = '1 viên' and p.end_date = v_today + 6
      and p.instructions = 'Bữa ăn: Sau ăn' and p.stock_quantity = 19,
    'ok_e_keeps_alarm_choice', not p.alarm_enabled and p.remind_before,
    'ok_e_two_slots', (select count(*) from public.medication_schedules s where s.plan_id = p.id) = 2);

  v_out := v_out || jsonb_build_object('ok_f_refilled',
    (select count(*) from public.medication_plans where patient_id = v_patient and custom_medicine_name = 'TEST183 thuốc F') = 1
    and (select stock_quantity from public.medication_plans where patient_id = v_patient and custom_medicine_name = 'TEST183 thuốc F') = 10);

  select * into p from public.medication_plans where id = v_old_g;
  v_out := v_out || jsonb_build_object('ok_g_same_dose_refilled',
    p.status = 'ACTIVE' and p.stock_quantity = 23 and p.end_date = v_today + 9
    and (select count(*) from public.medication_plans where patient_id = v_patient and custom_medicine_name = 'TEST183 thuốc G') = 1
    and (select array_agg(reminder_time::text) from public.medication_schedules where plan_id = v_old_g) = array['08:00:00']);

  raise exception 'TEST183 %', v_out;
end $$;
