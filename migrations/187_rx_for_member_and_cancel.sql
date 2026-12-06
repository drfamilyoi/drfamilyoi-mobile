-- 187 · Toa mua hộ người thân + huỷ toa (Khoa 06/12/2026). Chạy sau 186.
--
-- 1. Mua hộ theo toa: chủ nhóm chọn "Toa của ai?" ở màn Gửi toa → prescription_purchase_requests.for_member_id.
--    Chỉ thành viên nhóm mình làm chủ, còn hiệu lực (member_active) và chủ nhóm được sửa thuốc của họ (can_edit) —
--    cùng luật với can_edit_patient, vì "Đã nhận hàng" ghi thuốc vào lịch của họ. order_create (cả đơn giỏ mua hộ)
--    dùng chung luật này.
--    - Đơn tạo từ toa luôn mua hộ đúng người của toa (order_create bỏ qua forMemberId app gửi), nên order_received
--      (186, coalesce(for_member_id, user_id)) đưa thuốc + liều vào lịch của người được mua hộ.
--    - order_received (thân 186): kiểm lại quyền đó lúc "Đã nhận hàng"; mất quyền thì đơn vẫn DELIVERED nhưng không ghi thuốc.
--    - consult_emr: chat của toa / của đơn mua hộ → hồ sơ của người được mua hộ (cả emr_access_logs), chỉ khi
--      người đó còn trong nhóm của người gửi lúc mở hồ sơ (rời nhóm thì `forbidden: member left the family group`).
--    - prescription_purchase_rows trả forMemberId + forMemberName cho chủ toa và dược sĩ đang giữ toa.
-- 2. Huỷ toa: prescription_purchase_cancel(p_id) — chủ toa, mọi trạng thái trừ khi toa đã có đơn chưa huỷ.
--    Toa đang xem thì chat tự đóng (trigger prescription_purchase_close_chat sẵn có). Mọi hàm khác liệt kê trạng
--    thái cụ thể nên tự bỏ qua CANCELLED. Huỷ xong dược sĩ không còn đọc ảnh toa (prescription_purchase_can_read)
--    hay nội dung toa (prescription_purchase_rows chỉ trả id/trạng thái); người gửi vẫn xem lại được.
-- prescription_purchase_submit: bỏ bản 2 tham số, thêm p_for_member default null (app cũ gọi 2 tham số vẫn chạy).
-- Thân rows / order_create / consult_emr / can_read / order_received chép từ live 06/12, đổi ở chỗ "-- 187". Không cần deploy BE.
-- Kiểm: scripts/payments/test187.sql
begin;

alter table private.prescription_purchase_requests
  add column if not exists for_member_id uuid references public.users(id) on delete set null,
  add column if not exists cancelled_at timestamptz;

alter table private.prescription_purchase_requests
  drop constraint if exists prescription_purchase_requests_status_check;
alter table private.prescription_purchase_requests
  add constraint prescription_purchase_requests_status_check
  check (status in ('WAITING', 'REVIEWING', 'REVIEWED', 'CANCELLED'));

drop function if exists public.prescription_purchase_submit(uuid, jsonb);

create or replace function public.prescription_purchase_submit(p_id uuid, p_drugs jsonb, p_for_member uuid default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_patient uuid := auth.uid();
begin
  if not exists (select 1 from public.users where id = v_patient and deleted_at is null) then
    raise exception 'forbidden: patient required';
  end if;
  -- 187: toa của mình = null; người khác phải là thành viên nhóm mình làm chủ.
  if p_for_member = v_patient then p_for_member := null; end if;
  if p_for_member is not null and not exists (select 1 from public.family_relationships f
                                               where f.caregiver_id = v_patient and f.patient_id = p_for_member
                                                 and f.can_edit is true and private.member_active(f.caregiver_id, f.patient_id)) then
    raise exception 'forbidden: not your family member';
  end if;
  if exists (select 1 from private.prescription_purchase_requests where id = p_id and patient_id = v_patient) then
    return;
  end if;
  if p_id is null or jsonb_typeof(p_drugs) is distinct from 'array' then
    raise exception 'invalid: prescription';
  end if;
  if jsonb_array_length(p_drugs) > 50 or exists (
    select 1 from jsonb_array_elements(p_drugs) d
    where jsonb_typeof(d) <> 'object'
      or nullif(btrim(d ->> 'name'), '') is null or char_length(d ->> 'name') > 250
      or char_length(d ->> 'details') > 500
      or not private.prescription_rx_ok(d -> 'rx')  -- DFOI-496
  ) then
    raise exception 'invalid: prescription lines';
  end if;
  if not exists (select 1 from storage.objects
    where bucket_id = 'prescription-purchase' and name = v_patient::text || '/' || p_id::text) then
    raise exception 'invalid: prescription image required';
  end if;

  insert into private.prescription_purchase_requests (id, patient_id, for_member_id, drugs)  -- 187
  values (p_id, v_patient, p_for_member, (
    select coalesce(jsonb_agg(jsonb_build_object('name', btrim(d ->> 'name'),
      'details', btrim(d ->> 'details'))
      -- DFOI-496: giữ rx khi có (dòng không có rx giữ đúng dạng cũ).
      || case when coalesce(d -> 'rx', '{}'::jsonb) <> '{}'::jsonb
              then jsonb_build_object('rx', d -> 'rx') else '{}'::jsonb end
      order by n), '[]'::jsonb)
    from jsonb_array_elements(p_drugs) with ordinality x(d, n)
  ))
  on conflict (id) do nothing;
  if not exists (select 1 from private.prescription_purchase_requests where id = p_id and patient_id = v_patient) then
    raise exception 'conflict: prescription request';
  end if;
end;
$$;
revoke all on function public.prescription_purchase_submit(uuid, jsonb, uuid) from public, anon;
grant execute on function public.prescription_purchase_submit(uuid, jsonb, uuid) to authenticated, service_role;

create or replace function public.prescription_purchase_cancel(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  r private.prescription_purchase_requests%rowtype;
begin
  select * into r from private.prescription_purchase_requests
   where id = p_id and patient_id = auth.uid() for update;
  if not found then raise exception 'not found: prescription request'; end if;
  if r.status = 'CANCELLED' then return; end if;  -- bấm lại vô hại
  if exists (select 1 from public.orders o where o.prescription_id = p_id
              and o.status not in ('CANCELLED', 'CANNOT_FULFIL')) then
    raise exception 'conflict: an order was placed from this prescription';
  end if;
  update private.prescription_purchase_requests
     set status = 'CANCELLED', cancelled_at = now()
   where id = p_id;
  -- Thu lời mời đã phát cho các dược sĩ: push chưa gửi và thông báo "Có toa thuốc cần tư vấn".
  delete from private.prescription_purchase_push_queue where prescription_id = p_id;
  delete from public.notifications
   where type = 'PRESCRIPTION_PURCHASE_NEW' and data ->> 'prescriptionId' = p_id::text;
end;
$$;
revoke all on function public.prescription_purchase_cancel(uuid) from public, anon;
grant execute on function public.prescription_purchase_cancel(uuid) to authenticated, service_role;

create or replace function private.prescription_purchase_rows(p_queue boolean, p_session uuid, p_request uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_user uuid := auth.uid();
begin
  if p_queue and not private.plan_pharmacist_ok(v_user, false) then
    raise exception 'forbidden: approved pharmacist required';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'status', r.status, 'createdAt', r.created_at) ||
      case when p_queue then jsonb_build_object('patientName', r.patient_name,
        'drugCount', jsonb_array_length(r.drugs)) else '{}'::jsonb end ||
      -- 187: toa đã huỷ không còn mở cho dược sĩ.
      case when r.patient_id = v_user or (r.pharmacist_id = v_user and r.status <> 'CANCELLED') then
        jsonb_build_object('imagePath', r.patient_id::text || '/' || r.id::text,
          'drugs', coalesce((
            -- DFOI-497: dòng "Không bán" giữ NONE, không bị ép thành ETC.
            select jsonb_agg(case when l.drug ->> 'classification' is distinct from 'NONE'
                                   and private.prescription_counter_only(l.drug)
              then (l.drug - 'unitPriceVnd') || jsonb_build_object('classification', 'ETC')
              else l.drug end order by l.n)
            from jsonb_array_elements(r.drugs) with ordinality as l(drug, n)
          ), '[]'::jsonb), 'reviewNote', r.review_note, 'sessionId', r.session_id,
          'quoteDeliveryFeeVnd', r.quote_delivery_fee_vnd, 'counterAddress', r.counter_address,
          'forMemberId', r.for_member_id, 'forMemberName', r.for_member_name,  -- 187
          'pharmacy', case when r.status = 'REVIEWED' or (p_queue and r.pharmacist_id = v_user) then (
            select jsonb_build_object('name', p.name, 'address', p.address)
            from public.pharmacies p where p.pharmacist_id = r.pharmacist_id
              and nullif(btrim(p.address), '') is not null
            order by p.name, p.address limit 1
          ) end)
      else '{}'::jsonb end order by r.priority, r.queue_time, r.created_at desc), '[]'::jsonb)
    from (
      select q.*,
        case when p_queue then nullif(btrim(u.full_name), '') end as patient_name,
        nullif(btrim(fm.full_name), '') as for_member_name,  -- 187
        case
        when not p_queue then 0
        when q.pharmacist_id = v_user and q.status = 'REVIEWING' then 0
        when q.pharmacist_id is null then 1
        else 2 end as priority,
        case when p_queue and q.pharmacist_id is null then q.created_at end as queue_time
      from private.prescription_purchase_requests q
      join public.users u on u.id = q.patient_id
      left join public.users fm on fm.id = q.for_member_id  -- 187
      where (p_request is null or q.id = p_request)
        and (p_session is null or (q.session_id = p_session and q.pharmacist_id = v_user))
        and case when p_queue then
        q.pharmacist_id = v_user or
        (q.patient_id <> v_user and q.pharmacist_id is null and q.status in ('WAITING', 'REVIEWING')
          and private.plan_pharmacist_ok(v_user, true))
      else q.patient_id = v_user end
      order by priority, queue_time, q.created_at desc
      limit 100
    ) r
  );
end;
$$;

-- 187: thân live (144), thêm điều kiện chưa huỷ cho dược sĩ.
create or replace function private.prescription_purchase_can_read(p_name text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from private.prescription_purchase_requests r
    where r.patient_id::text || '/' || r.id::text = p_name
      and (r.patient_id = auth.uid() or
        (r.pharmacist_id = auth.uid() and r.status <> 'CANCELLED'
         and private.plan_pharmacist_ok(auth.uid(), false)))
  );
$$;

create or replace function public.order_create(p_actor uuid, p_args jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_now     timestamptz := now();
  o         public.orders%rowtype;
  v_member  uuid;
  v_rx_id   uuid;
  r         private.prescription_purchase_requests%rowtype;
  v_method  text := upper(coalesce(p_args ->> 'deliveryMethod', ''));
  v_address text := nullif(btrim(coalesce(p_args ->> 'deliveryAddress', '')), '');
  v_note    text := nullif(btrim(coalesce(p_args ->> 'note', '')), '');
  v_items   jsonb := coalesce(p_args -> 'items', '[]'::jsonb);
  v_n       integer;
  v_quoted  boolean := false;
  v_sub     bigint;
  v_fee     integer;
begin
  if p_actor is null then raise exception 'forbidden: not signed in'; end if;
  perform 1 from public.users where id = p_actor and deleted_at is null for update;
  if not found then raise exception 'forbidden: not signed in'; end if;
  begin
    v_member := nullif(p_args ->> 'forMemberId', '')::uuid;
    v_rx_id := nullif(p_args ->> 'prescriptionId', '')::uuid;
  exception when invalid_text_representation then
    raise exception 'invalid: order reference';
  end;
  if v_rx_id is not null then
    select * into r from private.prescription_purchase_requests
     where id = v_rx_id and patient_id = p_actor and status = 'REVIEWED' for share;
    if not found then raise exception 'invalid: only approved prescription lines can be ordered online'; end if;
    v_quoted := r.quote_delivery_fee_vnd is not null;
    if not private.plan_pharmacist_ok(r.pharmacist_id, false) then
      raise exception 'conflict: prescription pharmacist unavailable';
    end if;
    -- 187: đơn từ toa mua hộ đúng người của toa, bỏ qua forMemberId app gửi.
    v_member := r.for_member_id;
  end if;
  if v_member = p_actor then v_member := null; end if;
  -- 187: như can_edit_patient — thành viên còn hiệu lực và chủ nhóm được sửa thuốc của họ.
  if v_member is not null and not exists (select 1 from public.family_relationships family
                                           where family.caregiver_id = p_actor and family.patient_id = v_member
                                             and family.can_edit is true
                                             and private.member_active(family.caregiver_id, family.patient_id)) then
    raise exception 'forbidden: not your family member';
  end if;
  if v_method not in ('DELIVERY', 'PICKUP') then raise exception 'invalid: deliveryMethod must be DELIVERY or PICKUP'; end if;
  if v_method = 'DELIVERY' then
    v_address := coalesce(v_address, nullif(btrim((select u.address from public.users u where u.id = p_actor)), ''));
    if v_address is null then raise exception 'invalid: delivery address required'; end if;
    if char_length(v_address) > 500 then raise exception 'invalid: address at most 500 characters'; end if;
  else
    v_address := null;
  end if;
  if char_length(v_note) > 1000 then raise exception 'invalid: note at most 1000 characters'; end if;
  if jsonb_typeof(v_items) <> 'array' or jsonb_array_length(v_items) not between 1 and 30 then
    raise exception 'invalid: 1 to 30 items';
  end if;
  insert into public.orders (user_id, for_member_id, delivery_method, delivery_address, note, created_at, updated_at, prescription_id)
  values (p_actor, v_member, v_method, v_address, v_note, v_now, v_now, v_rx_id) returning * into o;
  begin
    if v_rx_id is null then
      insert into public.order_items (order_id, commercial_drug_id, drug_name, quantity)
      select o.id, d.id, d.ten_thuoc, (i ->> 'quantity')::integer
        from jsonb_array_elements(v_items) i
        join public.commercial_drugs d on d.id = (i ->> 'drugId')::uuid and coalesce(d.is_active, true);
    else
      insert into public.order_items (order_id, commercial_drug_id, drug_name, quantity,
                                      prescription_line_index, unit_price_vnd, packaging)
      select o.id, (l.drug ->> 'drugId')::uuid,
             coalesce(nullif(l.drug ->> 'productName', ''), l.drug ->> 'name'),
             (x.item ->> 'quantity')::int, (l.n - 1)::int,
             case when v_quoted then (l.drug ->> 'unitPriceVnd')::integer end,
             case when v_quoted then l.drug ->> 'packaging' end
        from jsonb_array_elements(v_items) as x(item)
        join lateral jsonb_array_elements(r.drugs) with ordinality as l(drug, n)
          on l.n - 1 = (x.item ->> 'prescriptionLine')::int
       where l.drug ->> 'classification' = 'OTC'
         and (not v_quoted or (l.drug ->> 'unitPriceVnd' is not null
             and nullif(btrim(l.drug ->> 'packaging'), '') is not null));
    end if;
    get diagnostics v_n = row_count;
  exception when invalid_text_representation or check_violation or unique_violation or not_null_violation
                 or numeric_value_out_of_range then
    raise exception 'invalid: items must be distinct drugs with quantity 1 to 1000';
  end;
  if v_n <> jsonb_array_length(v_items) then
    if v_rx_id is not null then raise exception 'invalid: only approved prescription lines can be ordered online'; end if;
    raise exception 'invalid: unknown drug';
  end if;
  perform private.order_route_next(o.id, null, null, v_now);
  if v_quoted then
    select sum(i.quantity::bigint * i.unit_price_vnd) into v_sub
      from public.order_items i where i.order_id = o.id;
    v_fee := case when v_method = 'DELIVERY' then r.quote_delivery_fee_vnd else 0 end;
    if v_sub is null or v_sub + v_fee > 2147483647 then
      raise exception 'invalid: quoted order total too large';
    end if;
    update public.orders set status = 'AWAITING_PAYMENT', subtotal_vnd = v_sub,
      delivery_fee_vnd = v_fee, total_vnd = v_sub + v_fee, priced_at = v_now, routed_at = null
     where id = o.id returning * into o;
    update public.order_pharmacy_history set outcome = 'ACCEPTED'
     where order_id = o.id and pharmacist_id = o.pharmacist_id and closed_at is null;
    return private.order_dto(o) || jsonb_build_object('pushes', '[]'::jsonb);
  end if;
  select * into o from public.orders where id = o.id;
  return private.order_dto(o) || jsonb_build_object('pushes', private.order_new_push(o));
end;
$$;

create or replace function public.consult_emr(p_actor uuid, p_session uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.consultation_sessions%rowtype;
  v_patient uuid;
  result jsonb;
begin
  select * into s from public.consultation_sessions where id = p_session;
  if not found then raise exception 'not found: session'; end if;
  if s.pharmacist_id is distinct from p_actor then raise exception 'forbidden: not the session pharmacist'; end if;
  if s.status is distinct from 'ACTIVE' then raise exception 'forbidden: session is not active'; end if;

  -- 187: chat của toa / đơn mua hộ → hồ sơ của người dùng thuốc, không phải người gửi.
  v_patient := coalesce(
    (select q.for_member_id from private.prescription_purchase_requests q where q.id = s.prescription_purchase_id),
    (select o.for_member_id from public.orders o where o.id = s.order_id),
    s.patient_id);
  -- Quyền mua hộ kiểm lại lúc mở hồ sơ: thành viên đã rời nhóm thì không lộ hồ sơ của họ.
  if v_patient <> s.patient_id and not private.member_active(s.patient_id, v_patient) then
    raise exception 'forbidden: member left the family group';
  end if;

  insert into public.emr_access_logs (pharmacist_id, patient_id, session_id)
  values (p_actor, v_patient, s.id);

  select jsonb_build_object(
    'patient', jsonb_build_object(
      'id', u.id, 'full_name', u.full_name,
      'avatar_url', case when u.deleted_at is null then u.avatar_url end, 'date_of_birth', hp.date_of_birth, 'gender', hp.gender,
      'blood_type', hp.blood_type, 'height_cm', hp.height_cm, 'weight_kg', hp.weight_kg),
    'allergies', case when jsonb_typeof(hp.medical_data -> 'allergies') = 'array' then hp.medical_data -> 'allergies' else '[]'::jsonb end,
    -- S10 writes medical_data.chronic, the health-record screen writes chronic_conditions: return both.
    'chronic_conditions',
      (case when jsonb_typeof(hp.medical_data -> 'chronic_conditions') = 'array' then hp.medical_data -> 'chronic_conditions' else '[]'::jsonb end)
      || (case when jsonb_typeof(hp.medical_data -> 'chronic') = 'array' then hp.medical_data -> 'chronic' else '[]'::jsonb end),
    'vitals', coalesce((
      select jsonb_agg(jsonb_build_object(
        'metric_type', v.metric_type, 'systolic', v.systolic, 'diastolic', v.diastolic,
        'heart_rate', v.heart_rate, 'glucose_value', v.glucose_value, 'glucose_context', v.glucose_context,
        'insulin_units', v.insulin_units, 'measured_at', v.measured_at) order by v.metric_type)
      from (select distinct on (metric_type) * from public.vital_readings
            where user_id = v_patient order by metric_type, measured_at desc) v), '[]'::jsonb),
    'medications', coalesce((
      select jsonb_agg(jsonb_build_object(
        'name', m.name, 'dosage', m.dosage, 'instructions', m.instructions, 'times', m.times) order by m.name)
      from (select coalesce(p.custom_medicine_name, d.ten_thuoc) as name, p.dosage, p.instructions,
                   coalesce((select jsonb_agg(to_char(ms.reminder_time, 'HH24:MI') order by ms.reminder_time)
                             from public.medication_schedules ms where ms.plan_id = p.id), '[]'::jsonb) as times
            from public.medication_plans p
            left join public.commercial_drugs d on d.id = p.commercial_drug_id
            where p.patient_id = v_patient and p.status = 'ACTIVE'
              and (now() at time zone 'Asia/Ho_Chi_Minh')::date between p.start_date and p.end_date) m), '[]'::jsonb)
  ) into result
  from public.users u
  left join public.health_profiles hp on hp.user_id = u.id
  where u.id = v_patient;

  if result is null then raise exception 'not found: patient'; end if;
  return result;
end $$;

-- 187: thân 186 (live trùng md5 06/12), một chỗ đổi: kiểm lại quyền mua hộ lúc nhận hàng.
create or replace function public.order_received(p_actor uuid, p_order uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o         public.orders%rowtype;
  r         record;
  v_now     timestamptz := now();
  v_today   date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
  v_patient uuid;
  v_b       time;
  v_l       time;
  v_d       time;
  v_text    text;
  v_timing  text;
  v_offset  integer;
  v_stock   numeric;
  v_plan    uuid;
  v_old     public.medication_plans%rowtype;
  v_lock    boolean;
  v_n       integer := 0;
  v_s       integer := 0;
begin
  select * into o from public.orders where id = p_order for update;
  if not found or o.user_id is distinct from p_actor then raise exception 'not found: order'; end if;
  if o.status <> 'SHIPPING' then raise exception 'conflict: order is %', o.status; end if;
  update public.order_pharmacy_history set closed_at = v_now, outcome = 'DELIVERED'
   where order_id = o.id and pharmacist_id = o.pharmacist_id and closed_at is null;
  perform private.end_order_chat(o.session_id, v_now);
  update public.orders set status = 'DELIVERED', delivered_at = v_now, updated_at = v_now where id = o.id returning * into o;
  v_patient := coalesce(o.for_member_id, o.user_id);
  -- 187: quyền mua hộ kiểm lại lúc nhận hàng (thành viên đã rời nhóm / chủ nhóm mất quyền sửa thuốc):
  -- đơn vẫn DELIVERED, nhưng không ghi thuốc vào lịch của người kia.
  if o.for_member_id is not null and not exists (
       select 1 from public.family_relationships f
        where f.caregiver_id = o.user_id and f.patient_id = o.for_member_id
          and f.can_edit is true and private.member_active(f.caregiver_id, f.patient_id)) then
    return private.order_dto(o) || jsonb_build_object('addedPlans', 0, 'scheduledPlans', 0, 'skippedMember', true,
      'pushes', private.order_push(o.pharmacist_id, 'Khách đã nhận hàng',
                                   'Đơn ' || private.order_code(o) || ' đã giao xong.', 'ORDER_DELIVERED', o.id));
  end if;
  select h.breakfast_time, h.lunch_time, h.dinner_time into v_b, v_l, v_d
    from public.health_profiles h where h.user_id = v_patient;
  v_b := coalesce(v_b, time '07:00');
  v_l := coalesce(v_l, time '11:30');
  v_d := coalesce(v_d, time '18:30');
  for r in
    select i.commercial_drug_id, i.drug_name, i.quantity, i.packaging, i.prescription_line_index, x.rx,
           (x.rx ->> 'timesPerDay')::int as times
      from public.order_items i
      cross join lateral (select private.order_item_rx(i.order_id, i.prescription_line_index, i.rx) as rx) x
     where i.order_id = o.id and i.available
  loop
    -- Cùng thứ tự với mealTimingOf (app): "ngủ" trước, rồi sau / trước / trong khi ăn.
    v_text := lower(coalesce(r.rx ->> 'instructions', ''));
    v_timing := case
      when not coalesce(r.rx ? 'dose', false) or r.times is null or r.times > 3 then null
      when v_text ~ 'trước (khi )?ngủ|truoc (khi )?ngu' then null
      when v_text ~ 'sau (khi )?ăn|sau (khi )?an\M' then 'Sau ăn'
      when v_text ~ 'trước (khi )?ăn|truoc (khi )?an\M' then 'Trước ăn'
      when v_text ~ 'trong (khi )?ăn|trong bữa' then 'Trong khi ăn'
      else 'Sau ăn' end;
    v_offset := case v_timing when 'Trước ăn' then -30 when 'Trong khi ăn' then 0 else 30 end;
    -- 186: tồn theo đơn vị liều — trùng đơn vị → số mua; quy cách đếm được (Hộp 10 vỉ x 10 viên) → số mua × số viên;
    -- toa có liều + số lần → đủ liệu trình như S22; còn lại số mua.
    -- ponytail: Chai/Tuýp không ghi dung tích nên lấy liệu trình thay cho số mua; đủ cho nhắc sắp hết.
    v_stock := case
      when lower(btrim(coalesce(r.packaging, ''))) = lower(btrim(coalesce(r.rx ->> 'doseUnit', 'viên'))) then r.quantity
      when private.pack_count(r.packaging) is not null then r.quantity * private.pack_count(r.packaging)
      when coalesce(r.rx ? 'dose', false) and r.times is not null
        then (r.rx ->> 'dose')::numeric * r.times * coalesce((r.rx ->> 'days')::int, 30)
      else r.quantity end;
    -- Mua lại thuốc đang dùng: cùng liều + số lần → nạp thêm, giữ giờ; liều khác → ngưng thuốc cũ như "Ngưng"
    -- của app (161), tạo thuốc mới theo toa với tồn còn lại + số vừa mua, giữ lựa chọn chuông.
    -- 184: dòng theo toa có liều (dược sĩ đã xác nhận) → thuốc khoá liều, người dùng chỉ đổi giờ / chuông.
    -- 185: chỉ khoá khi thuốc có giờ uống (khoá mà chưa có giờ thì người dùng không bao giờ đặt được giờ).
    v_lock := r.prescription_line_index is not null and coalesce(r.rx ? 'dose', false);
    v_old := null;
    select * into v_old from public.medication_plans m
     where m.patient_id = v_patient and m.status = 'ACTIVE' and m.end_date >= v_today
       and private.medication_name_key(m.custom_medicine_name) = private.medication_name_key(r.drug_name)
     order by m.created_at limit 1;
    if v_old.id is not null and (not coalesce(r.rx ? 'dose', false) or (
         -- ponytail: so số đầu của chuỗi liều cũ ("1 viên", "1 (Viên)" của S19), không so đơn vị.
         replace(substring(v_old.dosage from '^\s*([0-9]+(?:[.,][0-9]+)?)'), ',', '.')::numeric
           is not distinct from (r.rx ->> 'dose')::numeric
         and (select count(*) from public.medication_schedules s where s.plan_id = v_old.id) = r.times)) then
      update public.medication_plans
         set stock_quantity = coalesce(stock_quantity, 0) + v_stock,
             end_date = case when r.rx ? 'days' and end_date <> date '9999-12-31'
                             then greatest(end_date, v_today + (r.rx ->> 'days')::int - 1) else end_date end,
             dose_locked = dose_locked or (v_lock and exists (
               select 1 from public.medication_schedules s where s.plan_id = v_old.id))
       where id = v_old.id;
      v_n := v_n + 1;
      if exists (select 1 from public.medication_schedules s where s.plan_id = v_old.id) then v_s := v_s + 1; end if;
      continue;
    end if;
    if v_old.id is not null then
      update public.medication_plans
         set status = 'COMPLETED', tracking_ended_at = v_now, alarm_enabled = false, remind_before = false
       where id = v_old.id;
      delete from public.medication_logs l using public.medication_schedules s
       where l.schedule_id = s.id and s.plan_id = v_old.id and l.status = 'PENDING' and l.taken_at is null
         and l.scheduled_date + l.scheduled_time >= (v_now at time zone 'Asia/Ho_Chi_Minh');
      v_stock := v_stock + greatest(coalesce(v_old.stock_quantity, 0), 0);
    end if;
    insert into public.medication_plans (patient_id, commercial_drug_id, custom_medicine_name, dosage, instructions,
                                         stock_quantity, start_date, end_date, status, schedule_mode, meal_offset_minutes,
                                         alarm_enabled, remind_before, dose_locked)
    values (v_patient, r.commercial_drug_id, r.drug_name,
      case when r.rx ? 'dose' then left(concat_ws(' ', r.rx ->> 'dose', r.rx ->> 'doseUnit'), 100) else '1' end,
      case when v_timing is not null then 'Bữa ăn: ' || v_timing
           else concat_ws(' ',
             case when r.rx ? 'timesPerDay' then 'Ngày ' || (r.rx ->> 'timesPerDay') || ' lần.' end,
             case when nullif(btrim(r.rx ->> 'instructions'), '') is not null
                  then rtrim(btrim(r.rx ->> 'instructions'), '.') || '.' end,
             'Thêm tự động từ đơn ' || private.order_code(o) || '. Mở thuốc để đặt giờ uống.') end,
      v_stock, v_today,
      case when r.rx ? 'days' then v_today + (r.rx ->> 'days')::int - 1 else date '9999-12-31' end,
      'ACTIVE',
      case when v_timing is null then 'CUSTOM' else 'MEAL' end,
      case when v_timing is not null then v_offset end,
      coalesce(v_old.alarm_enabled, true), coalesce(v_old.remind_before, false), v_lock and v_timing is not null)
    returning id into v_plan;
    v_n := v_n + 1;
    if v_timing is not null then
      insert into public.medication_schedules (plan_id, reminder_time, meal)
      select v_plan, m.t + make_interval(mins => v_offset), m.meal
        from (values (1, 'BREAKFAST', v_b), (2, 'LUNCH', v_l), (3, 'DINNER', v_d)) m(k, meal, t)
       where m.k = any (case r.times when 1 then array[1] when 2 then array[1, 3] else array[1, 2, 3] end);
      v_s := v_s + 1;
    end if;
  end loop;
  return private.order_dto(o) || jsonb_build_object('addedPlans', v_n, 'scheduledPlans', v_s,
    'pushes', private.order_push(o.pharmacist_id, 'Khách đã nhận hàng',
                                 'Đơn ' || private.order_code(o) || ' đã giao xong.', 'ORDER_DELIVERED', o.id));
end;
$$;

notify pgrst, 'reload schema';
commit;

-- Kiểm sau khi chạy:
--   select pg_get_constraintdef(oid) from pg_constraint
--    where conname = 'prescription_purchase_requests_status_check';                 → có 'CANCELLED'
--   select p.oid::regprocedure from pg_proc p where p.proname in ('prescription_purchase_submit', 'prescription_purchase_cancel');
--     → prescription_purchase_submit(uuid,jsonb,uuid) và prescription_purchase_cancel(uuid), không còn bản (uuid,jsonb)
--   Rồi chạy scripts/payments/test187.sql: mọi ok_* là true.
-- Gỡ: chạy lại thân live cũ của 4 hàm (md5 ở plan 2026-12-06-rx-buy-for-member-and-cancel), drop
--   prescription_purchase_cancel(uuid) và prescription_purchase_submit(uuid,jsonb,uuid), tạo lại bản (uuid,jsonb) từ 180;
--   cột mới để nguyên (vô hại).
