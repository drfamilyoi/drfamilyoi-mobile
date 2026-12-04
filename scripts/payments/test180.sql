-- Kiểm 180 (DFOI-496) trên dữ liệu thật, trong một giao dịch rồi huỷ: khối cuối luôn raise để rollback.
-- Kết quả nằm trong thông báo lỗi "TEST180 {...}"; mọi khoá "ok_*" phải là true.
do $$
declare
  v_patient uuid;
  v_id uuid := gen_random_uuid();
  v_drugs jsonb;
  v_bad jsonb;
  v_n int := 0;
  v_out jsonb := '{}'::jsonb;
begin
  select id into v_patient from public.users
   where role in ('USER','PATIENT','HOST','MEMBER') and deleted_at is null limit 1;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_patient, 'role', 'authenticated')::text, true);
  insert into storage.objects (bucket_id, name) values ('prescription-purchase', v_patient::text || '/' || v_id::text);

  perform public.prescription_purchase_submit(v_id, '[
    {"name":"Amoxicillin 500mg","details":"Liều mỗi lần: 1 viên",
     "rx":{"strength":"500mg","dose":1,"doseUnit":"viên","timesPerDay":3,"days":7,"uncertain":true}},
    {"name":"Vitamin C","details":null}]'::jsonb);
  select drugs into v_drugs from private.prescription_purchase_requests where id = v_id;
  v_out := v_out || jsonb_build_object(
    'ok_rx_kept', v_drugs -> 0 -> 'rx' =
      '{"strength":"500mg","dose":1,"doseUnit":"viên","timesPerDay":3,"days":7,"uncertain":true}'::jsonb,
    'ok_old_shape', not (v_drugs -> 1 ? 'rx') and v_drugs -> 1 ->> 'name' = 'Vitamin C');

  -- Mỗi dạng sai phải bị từ chối.
  foreach v_bad in array array[
    '{"dose":0}', '{"dose":101}', '{"dose":"1"}', '{"timesPerDay":2.5}', '{"timesPerDay":13}',
    '{"days":0}', '{"days":366}', '{"quantity":1001}', '{"strength":""}', '{"guess":1}', '[]', '"x"'
  ]::jsonb[] loop
    begin
      perform public.prescription_purchase_submit(gen_random_uuid(),
        jsonb_build_array(jsonb_build_object('name', 'X', 'rx', v_bad)));
    exception when others then
      if sqlerrm like 'invalid: prescription lines%' then v_n := v_n + 1; end if;
    end;
  end loop;
  v_out := v_out || jsonb_build_object('ok_rejects_12_bad_shapes', v_n = 12);

  raise exception 'TEST180 %', v_out;
end $$;
