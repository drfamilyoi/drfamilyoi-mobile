-- Kiểm 181 (DFOI-497) trên dữ liệu thật, trong một giao dịch rồi huỷ: khối cuối luôn raise để rollback.
-- Chạy sau 180. Kết quả nằm trong thông báo lỗi "TEST181 {...}"; mọi khoá "ok_*" phải là true.
do $$
declare
  v_pharm uuid;
  v_other uuid;
  v_patient uuid;
  v_id uuid := gen_random_uuid();
  v_lines jsonb := '[
    {"classification":"ETC","packaging":"Hộp","rx":{"dose":1,"doseUnit":"viên","timesPerDay":3,"days":5},
     "rxReason":"Toa ghi 5 ngày, nhập nhầm 7"},
    {"classification":"NONE"}]';
  v_note text := 'Dòng 2 không đọc được, mang toa ra quầy.';
  r jsonb;
  v_out jsonb := '{}'::jsonb;
begin
  select p.user_id into v_pharm from public.pharmacist_profiles p
   where private.plan_pharmacist_ok(p.user_id, false) order by p.user_id limit 1;
  -- Dược sĩ thứ hai nếu có; không có thì một người dùng bất kỳ (bị chặn bằng "forbidden:").
  select p.user_id into v_other from public.pharmacist_profiles p
   where private.plan_pharmacist_ok(p.user_id, false) order by p.user_id offset 1 limit 1;
  if v_other is null then
    select id into v_other from public.users where deleted_at is null and id <> v_pharm limit 1;
  end if;
  select id into v_patient from public.users
   where role in ('USER','PATIENT','HOST','MEMBER') and deleted_at is null and id <> v_pharm limit 1;
  insert into private.prescription_purchase_requests (id, patient_id, pharmacist_id, status, drugs)
  values (v_id, v_patient, v_pharm, 'REVIEWING', '[
    {"name":"Amoxicillin 500mg","details":null,"rx":{"dose":1,"doseUnit":"viên","timesPerDay":3,"days":7}},
    {"name":"Thuốc mờ","details":null}]');

  -- 1. Người khác không chạm được.
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_other, 'role', 'authenticated')::text, true);
  begin
    perform public.prescription_purchase_quote_with_counter(v_id, v_lines, 0, v_note, '12 Nguyễn Trãi');
    v_out := v_out || '{"ok_other_pharmacist": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_other_pharmacist',
      sqlerrm like 'conflict: request not assigned%' or sqlerrm like 'forbidden:%');
  end;

  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_pharm, 'role', 'authenticated')::text, true);
  -- 2. Đổi liều không lý do.
  begin
    perform public.prescription_purchase_quote_with_counter(v_id, jsonb_set(v_lines, '{0,rxReason}', '""'),
      0, v_note, '12 Nguyễn Trãi');
    v_out := v_out || '{"ok_reason_required": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_reason_required', sqlerrm like 'invalid: dosage change%');
  end;
  -- 3. Liều sai.
  begin
    perform public.prescription_purchase_quote_with_counter(v_id, jsonb_set(v_lines, '{0,rx,days}', '0'),
      0, v_note, '12 Nguyễn Trãi');
    v_out := v_out || '{"ok_bad_value": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_bad_value', sqlerrm like 'invalid: dosage change%');
  end;
  -- 4. "Không bán" thiếu lời nhắn.
  begin
    perform public.prescription_purchase_quote_with_counter(v_id, v_lines, 0, '', '12 Nguyễn Trãi');
    v_out := v_out || '{"ok_none_needs_note": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_none_needs_note', sqlerrm like 'invalid: explain in the note%');
  end;

  -- 5. Hợp lệ.
  perform public.prescription_purchase_quote_with_counter(v_id, v_lines, 0, v_note, '12 Nguyễn Trãi');
  select drugs into r from private.prescription_purchase_requests where id = v_id;
  v_out := v_out || jsonb_build_object(
    'ok_new', r -> 0 -> 'rx' ->> 'days' = '5',
    'ok_original', r -> 0 -> 'rxOriginal' ->> 'days' = '7',
    'ok_who', r -> 0 -> 'rxChange' ->> 'by' = v_pharm::text,
    'ok_when', (r -> 0 -> 'rxChange' ->> 'at') is not null,
    'ok_reason', r -> 0 -> 'rxChange' ->> 'reason' = 'Toa ghi 5 ngày, nhập nhầm 7',
    'ok_none', r -> 1 ->> 'classification' = 'NONE' and not (r -> 1 ? 'packaging'));

  -- 6. Gửi lại y hệt = không lỗi (đã báo giá, cùng nội dung).
  perform public.prescription_purchase_quote_with_counter(v_id, v_lines, 0, v_note, '12 Nguyễn Trãi');
  v_out := v_out || '{"ok_retry": true}';
  -- 7. Đã báo giá thì không chỉnh liều được nữa.
  begin
    perform public.prescription_purchase_quote_with_counter(v_id, jsonb_set(v_lines, '{0,rx,days}', '4'),
      0, v_note, '12 Nguyễn Trãi');
    v_out := v_out || '{"ok_locked": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_locked', sqlerrm like 'conflict: prescription already quoted%');
  end;

  -- 8. Người dùng thấy NONE và thay đổi liều.
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_patient, 'role', 'authenticated')::text, true);
  r := private.prescription_purchase_rows(false, null, v_id);
  v_out := v_out || jsonb_build_object(
    'ok_dto_none', r -> 0 -> 'drugs' -> 1 ->> 'classification' = 'NONE',
    'ok_dto_rx_change', r -> 0 -> 'drugs' -> 0 -> 'rxChange' ->> 'reason' is not null);

  raise exception 'TEST181 %', v_out;
end $$;
