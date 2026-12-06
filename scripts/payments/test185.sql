-- Kiểm 185 trên dữ liệu thật, trong một giao dịch rồi huỷ: khối cuối luôn raise để rollback.
-- Chạy sau 185. Kết quả nằm trong thông báo lỗi "TEST185 {...}"; mọi khoá "ok_*" phải là true.
do $$
declare
  v_pharm   uuid;
  v_patient uuid;
  v_drugs   uuid[];
  v_req     uuid := gen_random_uuid();
  o         uuid;
  v_night   uuid;
  v_meal    uuid;
  v_bare    uuid;
  v_out     jsonb := '{}'::jsonb;
begin
  select pp.user_id into v_pharm from public.pharmacist_profiles pp
   where private.plan_pharmacist_ok(pp.user_id, false) limit 1;
  select id into v_patient from public.users
   where role in ('USER','PATIENT','HOST','MEMBER') and deleted_at is null and id <> v_pharm limit 1;
  select array_agg(id) into v_drugs from (select id from public.commercial_drugs where private.order_drug_online_ok(id) limit 3) x;
  insert into private.prescription_purchase_requests (id, patient_id, pharmacist_id, status, drugs)
  values (v_req, v_patient, v_pharm, 'REVIEWING', jsonb_build_array(
    jsonb_build_object('name', 'TEST185 tối', 'details', '', 'drugId', v_drugs[1],
      'rx', '{"dose":1,"doseUnit":"viên","timesPerDay":1,"days":10,"instructions":"Uống trước khi ngủ"}'::jsonb),
    jsonb_build_object('name', 'TEST185 bữa', 'details', '', 'drugId', v_drugs[2],
      'rx', '{"dose":1,"doseUnit":"viên","timesPerDay":2,"days":5,"instructions":"Uống sau ăn"}'::jsonb),
    jsonb_build_object('name', 'TEST185 không số lần', 'details', '', 'drugId', v_drugs[3],
      'rx', '{"dose":1,"doseUnit":"viên"}'::jsonb)));

  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_pharm, 'role', 'authenticated')::text, true);
  perform public.prescription_purchase_quote_with_counter(v_req, jsonb_build_array(
    jsonb_build_object('classification', 'OTC', 'packaging', 'Viên', 'unitPriceVnd', 1000, 'rxConfirmed', true),
    jsonb_build_object('classification', 'OTC', 'packaging', 'Viên', 'unitPriceVnd', 1000, 'rxConfirmed', true),
    jsonb_build_object('classification', 'OTC', 'packaging', 'Viên', 'unitPriceVnd', 1000, 'rxConfirmed', true)),
    0, null, null);

  perform set_config('request.jwt.claims', '', true);
  insert into public.orders (user_id, pharmacist_id, delivery_method, status, prescription_id)
  values (v_patient, v_pharm, 'PICKUP', 'SHIPPING', v_req) returning id into o;
  insert into public.order_items (order_id, commercial_drug_id, drug_name, quantity, packaging, prescription_line_index) values
    (o, v_drugs[1], 'TEST185 tối', 10, 'Viên', 0),
    (o, v_drugs[2], 'TEST185 bữa', 10, 'Viên', 1),
    (o, v_drugs[3], 'TEST185 không số lần', 10, 'Viên', 2);
  perform public.order_received(v_patient, o);
  select id into v_night from public.medication_plans where patient_id = v_patient and custom_medicine_name = 'TEST185 tối';
  select id into v_meal from public.medication_plans where patient_id = v_patient and custom_medicine_name = 'TEST185 bữa';
  select id into v_bare from public.medication_plans where patient_id = v_patient and custom_medicine_name = 'TEST185 không số lần';
  v_out := v_out || jsonb_build_object(
    'ok_bedtime_not_locked', not (select dose_locked from public.medication_plans where id = v_night)
      and not exists (select 1 from public.medication_schedules where plan_id = v_night),
    'ok_no_times_not_locked', not (select dose_locked from public.medication_plans where id = v_bare),
    'ok_meal_locked', (select dose_locked from public.medication_plans where id = v_meal)
      and (select count(*) from public.medication_schedules where plan_id = v_meal) = 2);

  -- Người dùng tự đặt giờ cho thuốc trước khi ngủ.
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_patient, 'role', 'authenticated')::text, true);
  insert into public.medication_schedules (plan_id, reminder_time) values (v_night, '21:30');
  insert into public.medication_schedules (plan_id, reminder_time) values (v_bare, '08:00'), (v_bare, '20:00');
  v_out := v_out || jsonb_build_object('ok_user_sets_times',
    (select count(*) from public.medication_schedules where plan_id = v_bare) = 2);
  v_out := v_out || jsonb_build_object('ok_user_sets_bedtime',
    exists (select 1 from public.medication_schedules where plan_id = v_night and reminder_time = time '21:30'));
  begin
    insert into public.medication_schedules (plan_id, reminder_time) values (v_meal, '12:00');
    v_out := v_out || '{"ok_meal_still_locked": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_meal_still_locked', sqlerrm like 'invalid: dosage follows%');
  end;

  raise exception 'TEST185 %', v_out;
end $$;
