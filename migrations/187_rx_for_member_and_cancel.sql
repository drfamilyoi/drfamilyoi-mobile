-- 187 · Toa mua hộ người thân + huỷ toa (Khoa 06/12/2026). Chạy sau 186.
--
-- 1. Mua hộ theo toa: chủ nhóm chọn "Toa của ai?" ở màn Gửi toa → prescription_purchase_requests.for_member_id.
--    Chỉ thành viên nhóm mình làm chủ, còn hiệu lực (member_active) và chủ nhóm được sửa thuốc của họ (can_edit) —
--    cùng luật với can_edit_patient, vì "Đã nhận hàng" ghi thuốc vào lịch của họ. order_create (cả đơn giỏ mua hộ)
--    dùng chung luật này.
--    - Đơn tạo từ toa luôn mua hộ đúng người của toa (order_create bỏ qua forMemberId app gửi), nên order_received
--      (186, coalesce(for_member_id, user_id)) đưa thuốc + liều vào lịch của người được mua hộ.
--    - consult_emr: chat của toa / của đơn mua hộ → hồ sơ của người được mua hộ (cả emr_access_logs), chỉ khi
--      người đó còn trong nhóm của người gửi lúc mở hồ sơ (rời nhóm thì `forbidden: member left the family group`).
--    - prescription_purchase_rows trả forMemberId + forMemberName cho chủ toa và dược sĩ đang giữ toa.
-- 2. Huỷ toa: prescription_purchase_cancel(p_id) — chủ toa, mọi trạng thái trừ khi toa đã có đơn chưa huỷ.
--    Toa đang xem thì chat tự đóng (trigger prescription_purchase_close_chat sẵn có). Mọi hàm khác liệt kê trạng
--    thái cụ thể nên tự bỏ qua CANCELLED. Huỷ xong dược sĩ không còn đọc ảnh toa (prescription_purchase_can_read)
--    hay nội dung toa (prescription_purchase_rows chỉ trả id/trạng thái); người gửi vẫn xem lại được.
-- prescription_purchase_submit: bỏ bản 2 tham số, thêm p_for_member default null (app cũ gọi 2 tham số vẫn chạy).
-- Thân rows / order_create / consult_emr chép từ live 06/12, đổi ở chỗ "-- 187". Không cần deploy BE.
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
