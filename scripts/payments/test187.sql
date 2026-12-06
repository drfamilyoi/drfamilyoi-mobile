-- Kiểm 187 trên dữ liệu thật, trong một giao dịch rồi huỷ: khối cuối luôn raise để rollback.
-- Chạy sau 187. Kết quả nằm trong thông báo lỗi "TEST187 {...}"; mọi khoá "ok_*" phải là true.
do $$
declare
  v_host   uuid;
  v_member uuid;
  v_ids    uuid[];
  v_ro     uuid;
  v_other  uuid;
  v_pharm  uuid;
  v_drug   uuid;
  v_req    uuid := gen_random_uuid();  -- toa mua hộ, đi tới đơn
  v_wait   uuid := gen_random_uuid();  -- toa của mình, chờ, huỷ được
  v_rev    uuid := gen_random_uuid();  -- toa mua hộ đang xem có chat, huỷ đóng chat
  v_sess   uuid;
  v_osess  uuid;
  v_opharm uuid;
  o        jsonb;
  v_err    text;
  v_out    jsonb := '{}'::jsonb;
begin
  -- Live có rất ít nhóm gia đình: dựng một cặp chủ nhóm – thành viên ngay trong giao dịch (rollback xoá).
  select array_agg(u.id) into v_ids from (
    select u.id from public.users u
     where u.deleted_at is null and u.role not in ('PHARMACIST', 'ADMIN')
       and not exists (select 1 from public.family_relationships f where u.id in (f.caregiver_id, f.patient_id))
       and not exists (select 1 from public.consultation_sessions s where s.patient_id = u.id and s.status = 'ACTIVE')
     limit 3) u;
  v_host := v_ids[1];
  v_member := v_ids[2];
  v_ro := v_ids[3];  -- thành viên chủ nhóm không được sửa thuốc
  insert into public.family_groups (host_id, name) values (v_host, 'TEST187');
  insert into public.family_relationships (caregiver_id, patient_id, relationship) values (v_host, v_member, 'Mẹ');
  insert into public.family_relationships (caregiver_id, patient_id, relationship, can_edit) values (v_host, v_ro, 'Bố', false);
  select pp.user_id into v_pharm from public.pharmacist_profiles pp
   where private.plan_pharmacist_ok(pp.user_id, false) and pp.user_id not in (v_host, v_member) limit 1;
  select u.id into v_other from public.users u
   where u.deleted_at is null and u.id not in (v_host, v_member, v_pharm)
     and not exists (select 1 from public.family_relationships f where f.caregiver_id = v_host and f.patient_id = u.id)
   limit 1;
  select id into v_drug from public.commercial_drugs
   where id in (select commercial_drug_id from public.order_items) and private.order_drug_online_ok(id) limit 1;

  -- submit cần ảnh trong bucket; giao dịch rollback nên không để lại gì.
  insert into storage.objects (bucket_id, name, owner) values
    ('prescription-purchase', v_host || '/' || v_req, v_host),
    ('prescription-purchase', v_host || '/' || v_wait, v_host),
    ('prescription-purchase', v_host || '/' || v_rev, v_host);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_host, 'role', 'authenticated')::text, true);

  -- 1. Người ngoài nhóm: từ chối.
  begin
    perform public.prescription_purchase_submit(gen_random_uuid(), '[{"name":"x"}]'::jsonb, v_other);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  v_out := v_out || jsonb_build_object('ok_outsider_rejected', coalesce(v_err like 'forbidden: not your family member%', false));
  begin
    perform public.prescription_purchase_submit(gen_random_uuid(), '[{"name":"x"}]'::jsonb, v_ro);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  v_out := v_out || jsonb_build_object('ok_no_edit_rejected', coalesce(v_err like 'forbidden: not your family member%', false));

  -- 2. Gửi toa mua hộ; toa của mình bằng cách gọi cũ hai tham số.
  perform public.prescription_purchase_submit(v_req, '[{"name":"TEST187"}]'::jsonb, v_member);
  perform public.prescription_purchase_submit(v_wait, '[{"name":"TEST187 chờ"}]'::jsonb);
  perform public.prescription_purchase_submit(v_rev, '[{"name":"TEST187 xem"}]'::jsonb, v_member);
  v_out := v_out || jsonb_build_object(
    'ok_member_saved', (select for_member_id from private.prescription_purchase_requests where id = v_req) = v_member,
    'ok_old_call_self', (select for_member_id is null from private.prescription_purchase_requests where id = v_wait),
    'ok_list_member', exists (select 1 from jsonb_array_elements(public.prescription_purchase_list(false)) e
                              where e ->> 'id' = v_req::text and e ->> 'forMemberId' = v_member::text));

  -- 3. Chat của toa mua hộ: hồ sơ là của người được mua hộ (mở chat như prescription_purchase_claim).
  perform set_config('request.jwt.claims', '', true);
  insert into public.consultation_sessions
    (patient_id, pharmacist_id, status, created_at, accepted_at, topic, free, prescription_purchase_id)
  values (v_host, v_pharm, 'ACTIVE', now(), now(), 'Tư vấn toa thuốc', true, v_rev) returning id into v_sess;
  update private.prescription_purchase_requests
     set pharmacist_id = v_pharm, status = 'REVIEWING', session_id = v_sess where id = v_rev;
  v_out := v_out || jsonb_build_object(
    'ok_emr_member', public.consult_emr(v_pharm, v_sess) #>> '{patient,id}' = v_member::text);
  -- Câu riêng: cùng câu với consult_emr thì exists dùng snapshot trước khi hàm ghi nhật ký.
  v_out := v_out || jsonb_build_object(
    'ok_emr_logged', exists (select 1 from public.emr_access_logs where session_id = v_sess and patient_id = v_member));

  -- 4. Đơn từ toa mua hộ đi đúng người dù app không gửi forMemberId.
  update private.prescription_purchase_requests
     set pharmacist_id = v_pharm, status = 'REVIEWED',
         drugs = jsonb_build_array(jsonb_build_object('name', 'TEST187', 'details', '', 'drugId', v_drug,
                                                      'classification', 'OTC'))
   where id = v_req;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_host, 'role', 'authenticated')::text, true);
  o := public.order_create(v_host, jsonb_build_object('deliveryMethod', 'PICKUP', 'prescriptionId', v_req,
         'items', jsonb_build_array(jsonb_build_object('prescriptionLine', 0, 'quantity', 1))));
  v_out := v_out || jsonb_build_object('ok_order_member',
    (select for_member_id from public.orders where id = (o ->> 'id')::uuid) = v_member);
  select s.id, s.pharmacist_id into v_osess, v_opharm from public.consultation_sessions s
   where s.order_id = (o ->> 'id')::uuid and s.status = 'ACTIVE' limit 1;
  v_out := v_out || jsonb_build_object('ok_order_chat_emr', case when v_osess is null then 'no order chat (routing found nobody)'
    else (public.consult_emr(v_opharm, v_osess) #>> '{patient,id}' = v_member::text)::text end);
  -- Thành viên rời nhóm: dược sĩ không mở được hồ sơ của họ nữa.
  if v_osess is not null then
    delete from public.family_relationships where caregiver_id = v_host and patient_id = v_member;
    begin
      perform public.consult_emr(v_opharm, v_osess);
      v_err := null;
    exception when others then v_err := sqlerrm;
    end;
    v_out := v_out || jsonb_build_object('ok_emr_after_leaving', coalesce(v_err like 'forbidden: member left%', false));
    insert into public.family_relationships (caregiver_id, patient_id, relationship) values (v_host, v_member, 'Mẹ');
  end if;

  -- 5. Huỷ.
  perform public.prescription_purchase_cancel(v_wait);
  perform public.prescription_purchase_cancel(v_wait);  -- lần hai không lỗi
  perform public.prescription_purchase_cancel(v_rev);
  begin
    perform public.prescription_purchase_cancel(v_req);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  v_out := v_out || jsonb_build_object(
    'ok_cancel_waiting', (select status from private.prescription_purchase_requests where id = v_wait) = 'CANCELLED',
    'ok_cancel_drops_notices', not exists (select 1 from public.notifications
      where type = 'PRESCRIPTION_PURCHASE_NEW' and data ->> 'prescriptionId' = v_wait::text)
      and not exists (select 1 from private.prescription_purchase_push_queue where prescription_id = v_wait),
    'ok_cancel_closes_chat', (select status from public.consultation_sessions where id = v_sess) <> 'ACTIVE',
    'ok_cancel_blocked_by_order', coalesce(v_err like 'conflict: an order was placed%', false));
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_other, 'role', 'authenticated')::text, true);
  begin
    perform public.prescription_purchase_cancel(v_rev);
    v_err := null;
  exception when others then v_err := sqlerrm;
  end;
  v_out := v_out || jsonb_build_object('ok_cancel_not_owner', coalesce(v_err like 'not found:%', false));
  -- Huỷ xong dược sĩ không còn đọc ảnh hay nội dung toa; người gửi vẫn đọc.
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_pharm, 'role', 'authenticated')::text, true);
  v_out := v_out || jsonb_build_object(
    'ok_cancel_hides_photo', not private.prescription_purchase_can_read(v_host || '/' || v_rev),
    'ok_cancel_hides_lines', (private.prescription_purchase_rows(true, null, v_rev) -> 0 -> 'drugs') is null);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_host, 'role', 'authenticated')::text, true);
  v_out := v_out || jsonb_build_object('ok_owner_still_reads', private.prescription_purchase_can_read(v_host || '/' || v_rev));

  -- Nhận hàng sau khi chủ nhóm mất quyền sửa thuốc: đơn giao xong, không ghi thuốc vào lịch thành viên.
  perform set_config('request.jwt.claims', '', true);
  update public.orders set status = 'SHIPPING', pharmacist_id = coalesce(pharmacist_id, v_pharm)
   where id = (o ->> 'id')::uuid;
  delete from public.family_relationships where caregiver_id = v_host and patient_id = v_member;
  insert into public.family_relationships (caregiver_id, patient_id, relationship, can_edit) values (v_host, v_member, 'Mẹ', false);
  o := public.order_received(v_host, (o ->> 'id')::uuid);
  v_out := v_out || jsonb_build_object(
    'ok_received_without_permission', (o ->> 'skippedMember')::boolean is true and (o ->> 'addedPlans')::int = 0
      and not exists (select 1 from public.medication_plans where patient_id = v_member and custom_medicine_name = 'TEST187'));

  raise exception 'TEST187 %', v_out;
end $$;
