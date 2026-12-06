-- Kiểm 184 trên dữ liệu thật, trong một giao dịch rồi huỷ: khối cuối luôn raise để rollback.
-- Chạy sau 184. Kết quả nằm trong thông báo lỗi "TEST184 {...}"; mọi khoá "ok_*" phải là true.
-- auth.uid() giả bằng request.jwt.claims: dược sĩ khi báo giá, người dùng khi sửa thuốc, rỗng = máy chủ.
do $$
declare
  v_pharm   uuid;
  v_patient uuid;
  v_drug    uuid;
  v_req     uuid := gen_random_uuid();
  o         uuid;
  v_plan    uuid;
  v_own     uuid;
  v_sched   uuid;
  v_today   date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
  v_line    jsonb;
  p         public.medication_plans%rowtype;
  v_out     jsonb := '{}'::jsonb;
begin
  select pp.user_id into v_pharm from public.pharmacist_profiles pp
   where private.plan_pharmacist_ok(pp.user_id, false) limit 1;
  select id into v_patient from public.users
   where role in ('USER','PATIENT','HOST','MEMBER') and deleted_at is null and id <> v_pharm limit 1;
  select id into v_drug from public.commercial_drugs where private.order_drug_online_ok(id) limit 1;
  insert into private.prescription_purchase_requests (id, patient_id, pharmacist_id, status, drugs)
  values (v_req, v_patient, v_pharm, 'REVIEWING', jsonb_build_array(jsonb_build_object(
    'name', 'TEST184 thuốc', 'details', '', 'drugId', v_drug,
    'rx', '{"dose":1,"doseUnit":"viên","timesPerDay":2,"days":5,"instructions":"Uống sau ăn"}'::jsonb)));

  -- 1. Báo giá thiếu xác nhận liều bị từ chối.
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_pharm, 'role', 'authenticated')::text, true);
  begin
    perform public.prescription_purchase_quote_with_counter(v_req, jsonb_build_array(jsonb_build_object(
      'classification', 'OTC', 'packaging', 'Viên', 'unitPriceVnd', 1000)), 0, null, null);
    v_out := v_out || '{"ok_needs_confirm": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_needs_confirm', sqlerrm like 'invalid: confirm each dosage%');
  end;
  -- 2. Liều sai giá trị bị từ chối.
  begin
    perform public.prescription_purchase_quote_with_counter(v_req, jsonb_build_array(jsonb_build_object(
      'classification', 'OTC', 'packaging', 'Viên', 'unitPriceVnd', 1000, 'rxConfirmed', true,
      'rx', '{"dose":0}'::jsonb)), 0, null, null);
    v_out := v_out || '{"ok_bad_dose": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_bad_dose', sqlerrm like 'invalid: dosage values%');
  end;
  -- 3. Dược sĩ sửa cho khớp toa (không lý do) và xác nhận.
  perform public.prescription_purchase_quote_with_counter(v_req, jsonb_build_array(jsonb_build_object(
    'classification', 'OTC', 'packaging', 'Viên', 'unitPriceVnd', 1000, 'rxConfirmed', true,
    'rx', '{"dose":2,"doseUnit":"viên","timesPerDay":2,"days":5,"instructions":"Uống sau ăn"}'::jsonb)), 0, null, null);
  select drugs -> 0 into v_line from private.prescription_purchase_requests where id = v_req;
  v_out := v_out || jsonb_build_object(
    'ok_quote_rx', v_line -> 'rx' ->> 'dose' = '2' and v_line -> 'rxOriginal' ->> 'dose' = '1'
      and v_line -> 'rxConfirmed' = 'true'::jsonb and not (v_line -> 'rxChange' ? 'reason'));
  -- 4. Đã gửi báo giá: liều khoá.
  begin
    update private.prescription_purchase_requests
       set drugs = jsonb_set(drugs, '{0,rx,dose}', '3') where id = v_req;
    v_out := v_out || '{"ok_locked_after_quote": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_locked_after_quote', sqlerrm like 'invalid: dosage follows%');
  end;

  -- 5. Nhận hàng (máy chủ): thuốc khoá liều, theo liều dược sĩ xác nhận.
  perform set_config('request.jwt.claims', '', true);
  insert into public.orders (user_id, pharmacist_id, delivery_method, status, prescription_id)
  values (v_patient, v_pharm, 'PICKUP', 'SHIPPING', v_req) returning id into o;
  insert into public.order_items (order_id, commercial_drug_id, drug_name, quantity, packaging, prescription_line_index)
  values (o, v_drug, 'TEST184 thuốc', 20, 'Viên', 0);
  perform public.order_received(v_patient, o);
  select * into p from public.medication_plans
   where patient_id = v_patient and custom_medicine_name = 'TEST184 thuốc' and status = 'ACTIVE';
  v_plan := p.id;
  v_out := v_out || jsonb_build_object(
    'ok_received_locked', p.dose_locked and p.dosage = '2 viên' and p.end_date = v_today + 4
      and (select count(*) from public.medication_schedules s where s.plan_id = p.id) = 2);

  -- 6. Người dùng sửa: liều / ngày / tên giữ nguyên, tồn kho và chuông đổi được.
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_patient, 'role', 'authenticated')::text, true);
  update public.medication_plans
     set dosage = '5 viên', end_date = v_today + 30, custom_medicine_name = 'TEST184 khác',
         stock_quantity = 99, alarm_enabled = false, dose_locked = false
   where id = v_plan;
  select * into p from public.medication_plans where id = v_plan;
  v_out := v_out || jsonb_build_object(
    'ok_user_cannot_change_dose', p.dosage = '2 viên' and p.end_date = v_today + 4
      and p.custom_medicine_name = 'TEST184 thuốc' and p.dose_locked,
    'ok_user_can_change_rest', p.stock_quantity = 99 and not p.alarm_enabled);

  -- 7. Không thêm / xoá giờ uống; đổi giờ cụ thể được.
  begin
    insert into public.medication_schedules (plan_id, reminder_time) values (v_plan, '12:00');
    v_out := v_out || '{"ok_no_add_time": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_no_add_time', sqlerrm like 'invalid: dosage follows%');
  end;
  select id into v_sched from public.medication_schedules where plan_id = v_plan order by reminder_time limit 1;
  begin
    delete from public.medication_schedules where id = v_sched;
    v_out := v_out || '{"ok_no_remove_time": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_no_remove_time', sqlerrm like 'invalid: dosage follows%');
  end;
  update public.medication_schedules set reminder_time = '08:15' where id = v_sched;
  v_out := v_out || jsonb_build_object('ok_move_time',
    (select reminder_time from public.medication_schedules where id = v_sched) = time '08:15');

  -- 8. Người dùng không tự khoá / mở khoá thuốc của mình.
  insert into public.medication_plans (patient_id, custom_medicine_name, dosage, stock_quantity, start_date, end_date, status, dose_locked)
  values (v_patient, 'TEST184 tự thêm', '1 viên', 5, v_today, v_today + 5, 'ACTIVE', true) returning id into v_own;
  update public.medication_plans set dose_locked = true, dosage = '2 viên' where id = v_own;
  select * into p from public.medication_plans where id = v_own;
  v_out := v_out || jsonb_build_object('ok_user_plan_unlocked', not p.dose_locked and p.dosage = '2 viên');
  insert into public.medication_schedules (plan_id, reminder_time) values (v_own, '09:00');
  v_out := v_out || '{"ok_user_plan_times_free": true}';

  -- 9. Máy chủ vẫn sửa được thuốc khoá.
  perform set_config('request.jwt.claims', '', true);
  update public.medication_plans set dosage = '3 viên' where id = v_plan;
  v_out := v_out || jsonb_build_object('ok_server_bypass',
    (select dosage from public.medication_plans where id = v_plan) = '3 viên');

  raise exception 'TEST184 %', v_out;
end $$;
