-- Kiểm 176 (DFOI-495) trên dữ liệu thật, trong một giao dịch rồi huỷ: khối cuối luôn raise để rollback.
-- Chạy: dán cả file (sau khi đã chạy 176), hoặc dán thân 176 (bỏ begin; / commit;) + file này cùng một lần
-- để thử trước khi chạy thật. Kết quả nằm trong thông báo lỗi "TEST176 {...}"; mọi khoá "ok_*" phải là true.
do $$
declare
  v_patient uuid; v_other uuid; v_pharm uuid;
  v_slot timestamptz;
  f1 uuid := gen_random_uuid(); f2 uuid := gen_random_uuid(); f3 uuid := gen_random_uuid();
  fx uuid := gen_random_uuid();  -- file of another user
  v_res jsonb; v_book uuid; v_n integer; v_list jsonb;
  v_out jsonb := '{}'::jsonb;
begin
  -- Bệnh nhân còn lượt nhóm, chưa có lịch chờ; dược sĩ còn khung trống.
  select u.id into v_patient from public.users u
   where u.role = 'PATIENT' and u.deleted_at is null
     and public.consultation_call_source(u.id) ->> 'source' = 'GROUP_QUOTA'
     and not exists (select 1 from public.consultation_bookings b
                      where b.patient_id = u.id and b.status in ('PENDING', 'CONFIRMED'))
   order by u.id limit 1;
  select u.id into v_other from public.users u
   where u.role = 'PATIENT' and u.deleted_at is null and u.id <> v_patient order by u.id limit 1;
  select p.user_id, f.starts_at into v_pharm, v_slot
    from public.pharmacist_profiles p
    cross join lateral dfoi_consultation.booking_free_slots(p.user_id, now()) f
   where not p.suspended and p.user_id <> v_patient
   order by p.user_id, f.starts_at limit 1;
  v_out := v_out || jsonb_build_object('patient', v_patient, 'pharmacist', v_pharm, 'slot', v_slot);

  insert into public.consultation_attachments (id, owner_id, storage_path, file_name, mime_type, size_bytes)
  select x.id, x.owner, x.owner || '/' || x.id || '/a.pdf', 'a.pdf', 'application/pdf', 10
    from (values (f1, v_patient), (f2, v_patient), (f3, v_patient), (fx, v_other)) x(id, owner);

  -- 1. Tệp của người khác: cả lịch hẹn bị huỷ, không tệp nào bị gắn.
  begin
    perform public.plan_booking_create(v_patient, jsonb_build_object('pharmacistId', v_pharm, 'startsAt', v_slot,
      'topic', 'TEST176', 'attachmentIds', jsonb_build_array(f1, fx)));
    v_out := v_out || '{"ok_foreign_rejected": false}';
  exception when others then
    v_out := v_out || jsonb_build_object('ok_foreign_rejected', sqlerrm like 'invalid:%', 'foreign_error', sqlerrm);
  end;
  v_out := v_out || jsonb_build_object('ok_foreign_no_booking', not exists (
    select 1 from public.consultation_bookings where patient_id = v_patient and topic = 'TEST176'));

  -- 2. Đặt lịch bằng lượt kèm hai tệp.
  v_res := public.plan_booking_create(v_patient, jsonb_build_object('pharmacistId', v_pharm, 'startsAt', v_slot,
    'topic', 'TEST176', 'attachmentIds', jsonb_build_array(f1, f2)));
  v_book := (v_res #>> '{data,booking,id}')::uuid;
  select count(*) into v_n from public.consultation_attachments where booking_id = v_book;
  v_out := v_out || jsonb_build_object('ok_created', v_res ->> 'code' = '0', 'ok_linked_2', v_n = 2);

  -- 3. Khung vừa bị đặt (4101): f3 không bị gắn.
  v_res := public.plan_booking_create(v_patient, jsonb_build_object('pharmacistId', v_pharm, 'startsAt', v_slot,
    'topic', 'TEST176b', 'attachmentIds', jsonb_build_array(f3)));
  v_out := v_out || jsonb_build_object('second_code', v_res ->> 'code',
    'ok_failed_not_linked', v_res ->> 'code' <> '0'
      and (select booking_id is null from public.consultation_attachments where id = f3));

  -- 4. Không gửi attachmentIds (app cũ) vẫn đặt được: khung khác.
  select f.starts_at into v_slot from dfoi_consultation.booking_free_slots(v_pharm, now()) f
   order by f.starts_at limit 1;
  v_res := public.plan_booking_create(v_patient, jsonb_build_object('pharmacistId', v_pharm, 'startsAt', v_slot,
    'topic', 'TEST176c'));
  v_out := v_out || jsonb_build_object('ok_without_ids', v_res ->> 'code' = '0');

  -- 5. Dược sĩ của lịch hẹn đọc được (p47 + storage), người ngoài không.
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_pharm, 'role', 'authenticated')::text, true);
  v_list := public.consultation_note_attachments(null, v_book);
  v_out := v_out || jsonb_build_object('ok_pharmacist_list', jsonb_array_length(v_list) = 2,
    'ok_pharmacist_storage', private.consultation_attachment_readable(v_patient || '/' || f1 || '/a.pdf'));
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_other, 'role', 'authenticated')::text, true);
  v_out := v_out || jsonb_build_object(
    'ok_outsider_list', jsonb_array_length(public.consultation_note_attachments(null, v_book)) = 0,
    'ok_outsider_storage', not private.consultation_attachment_readable(v_patient || '/' || f1 || '/a.pdf'));

  -- 6. Tệp đã gắn lịch hẹn không bị coi là mồ côi; tệp chưa gắn (f3) thì có.
  update public.consultation_attachments set created_at = now() - interval '3 days' where id in (f1, f2, f3);
  v_out := v_out || jsonb_build_object('ok_purge_keeps', not exists (
      select 1 from public.consultation_attachments where id in (f1, f2)
         and payment_id is null and message_id is null and plan_request_id is null and booking_id is null),
    'ok_purge_body', position('booking_id is null' in
      pg_get_functiondef('public.cleanup_orphan_consultation_attachments(interval)'::regprocedure)) > 0);

  raise exception 'TEST176 %', v_out;
end;
$$;
