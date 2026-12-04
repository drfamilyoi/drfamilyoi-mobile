-- 181_prescription_review_dosage (DFOI-497): dược sĩ được giao toa chỉnh liều từng dòng khi báo giá, và có cách mua thứ ba
-- "Không bán" (classification NONE).
--  * Dòng có `rx` khác bản đang lưu: rx phải hợp lệ (private.prescription_rx_ok, 180) và có `rxReason` (≤ 300). Lưu
--    rx mới, `rxOriginal` (bản trước lần chỉnh đầu tiên) và `rxChange {reason, by, at}`.
--  * NONE: không quy cách, không giá, bắt buộc lời nhắn. Tạo đơn chỉ nhận dòng OTC (154, 153) nên NONE không bao giờ đặt online.
--  * Khoá sau khi gửi báo giá như cũ (`conflict: prescription already quoted`).
--  * Phí giao 0–100.000 (179).
-- prescription_purchase_quote_with_counter: thân 159_prescription_counter_and_result_push (live trùng md5 04/12), các chỗ đổi có
-- ghi DFOI-497/498. private.prescription_purchase_rows: thân live 04/12 (= 160), chỉ đổi một dòng: dòng NONE không bị ép thành ETC.
-- Chạy sau 179 + 180. Không cần deploy BE. App cũ không gửi NONE/rx: chạy như trước. Chạy lại được.
-- Đừng chạy lại 159_prescription_counter_and_result_push / 160_prescription_workspace_resume sau 181 (lỡ chạy thì chạy lại 181).
begin;

create or replace function public.prescription_purchase_quote_with_counter(
  p_id uuid, p_lines jsonb, p_delivery_fee_vnd integer, p_note text, p_counter_address text
)
returns void language plpgsql security definer set search_path = '' as $$
declare
  r private.prescription_purchase_requests%rowtype;
  v_drugs jsonb;
  v_counter_address text := nullif(btrim(p_counter_address), '');
begin
  if not private.plan_pharmacist_ok(auth.uid(), false) then
    raise exception 'forbidden: approved pharmacist required';
  end if;
  select * into r from private.prescription_purchase_requests
   where id = p_id and pharmacist_id = auth.uid()
     and status in ('REVIEWING', 'REVIEWED') for update;
  if not found then raise exception 'conflict: request not assigned'; end if;
  if jsonb_typeof(p_lines) is distinct from 'array' then
    raise exception 'invalid: choose a purchase method for each line';
  end if;
  if jsonb_array_length(p_lines) <> jsonb_array_length(r.drugs)
     or char_length(p_note) > 1000
     or (jsonb_array_length(p_lines) = 0 and nullif(btrim(p_note), '') is null)
     or exists (select 1 from jsonb_array_elements(p_lines) l
       where l ->> 'classification' is null or l ->> 'classification' not in ('OTC','ETC','NONE')) then  -- DFOI-497: NONE
    raise exception 'invalid: choose a purchase method for each line';
  end if;
  -- DFOI-497: "Không bán" phải kèm lời nhắn giải thích cho người dùng.
  if exists (select 1 from jsonb_array_elements(p_lines) l where l ->> 'classification' = 'NONE')
     and nullif(btrim(p_note), '') is null then
    raise exception 'invalid: explain in the note why a line is not sold';
  end if;
  -- DFOI-497: chỉ dòng có rx khác bản đang lưu mới là "chỉnh liều"; phải hợp lệ và có lý do.
  if exists (
    select 1 from jsonb_array_elements(r.drugs) with ordinality as l(drug, n)
    join jsonb_array_elements(p_lines) with ordinality as q(line, n) using (n)
    where q.line ? 'rx' and q.line -> 'rx' is distinct from coalesce(l.drug -> 'rx', '{}'::jsonb)
      and (not private.prescription_rx_ok(q.line -> 'rx')
           or nullif(btrim(q.line ->> 'rxReason'), '') is null
           or char_length(q.line ->> 'rxReason') > 300)
  ) then raise exception 'invalid: dosage change needs valid values and a reason'; end if;
  if exists (select 1 from jsonb_array_elements(p_lines) l
    where l ->> 'classification' <> 'NONE'  -- DFOI-497: NONE không có quy cách
      and (nullif(btrim(l ->> 'packaging'), '') is null
       or char_length(btrim(l ->> 'packaging')) > 250)) then
    raise exception 'invalid: choose a unit for each line';
  end if;
  if exists (select 1 from jsonb_array_elements(p_lines) l where l ->> 'classification' = 'ETC') then
    if v_counter_address is null or char_length(v_counter_address) > 500 then
      raise exception 'invalid: pharmacy address required (up to 500 characters)';
    end if;
  else
    v_counter_address := null;
  end if;
  if p_delivery_fee_vnd is null or p_delivery_fee_vnd not between 0 and 100000 then  -- DFOI-498
    raise exception 'invalid: delivery fee 0 to 100,000';
  end if;
  if exists (
    select 1 from jsonb_array_elements(r.drugs) with ordinality as l(drug,n)
    join jsonb_array_elements(p_lines) with ordinality as q(line,n) using (n)
    where q.line ->> 'classification' = 'OTC' and private.prescription_counter_only(l.drug)
  ) then raise exception 'invalid: only approved prescription lines can be ordered online'; end if;
  if exists (
    select 1 from jsonb_array_elements(p_lines) l
    where l ->> 'classification' = 'OTC'
      and coalesce(l ->> 'unitPriceVnd', '') !~ '^[1-9][0-9]{0,8}$'
  ) then raise exception 'invalid: prescription quote requires packaging and prices'; end if;
  if exists (select 1 from jsonb_array_elements(p_lines) l
    where l ->> 'classification' = 'OTC' and (l ->> 'unitPriceVnd')::int > 100000000) then
    raise exception 'invalid: prescription quote requires packaging and prices';
  end if;
  select coalesce(jsonb_agg(
      case q.line ->> 'classification'
        when 'OTC' then (l.drug - 'unitPriceVnd') || jsonb_build_object('classification', 'OTC',
             'packaging', btrim(q.line ->> 'packaging'), 'unitPriceVnd', (q.line ->> 'unitPriceVnd')::integer)
        when 'ETC' then (l.drug - 'unitPriceVnd') || jsonb_build_object('classification', 'ETC',
             'packaging', btrim(q.line ->> 'packaging'))
        else (l.drug - 'unitPriceVnd' - 'packaging') || jsonb_build_object('classification', 'NONE') end
      -- DFOI-497: chỉnh liều. rxOriginal giữ bản trước lần chỉnh đầu tiên.
      || case when q.line ? 'rx' and q.line -> 'rx' is distinct from coalesce(l.drug -> 'rx', '{}'::jsonb)
           then jsonb_build_object('rx', q.line -> 'rx',
             'rxOriginal', coalesce(l.drug -> 'rxOriginal', l.drug -> 'rx', '{}'::jsonb),
             'rxChange', jsonb_build_object('reason', btrim(q.line ->> 'rxReason'), 'by', auth.uid(), 'at', now()))
           else '{}'::jsonb end
      order by l.n
    ), '[]'::jsonb) into v_drugs
  from jsonb_array_elements(r.drugs) with ordinality as l(drug,n)
  join jsonb_array_elements(p_lines) with ordinality as q(line,n) using (n);
  if r.quote_delivery_fee_vnd is not null then
    if r.quote_delivery_fee_vnd = p_delivery_fee_vnd and r.drugs = v_drugs
       and r.review_note is not distinct from nullif(btrim(p_note), '')
       and r.counter_address is not distinct from v_counter_address then
      return;
    end if;
    raise exception 'conflict: prescription already quoted';
  end if;
  if r.status = 'REVIEWED' and not exists (
    select 1 from jsonb_array_elements(r.drugs) l
    where l ->> 'classification' is distinct from 'ETC'
  ) then raise exception 'conflict: prescription already reviewed'; end if;
  if exists (select 1 from public.orders o where o.prescription_id = r.id) then
    raise exception 'conflict: prescription already ordered';
  end if;
  update private.prescription_purchase_requests
   set status = 'REVIEWED', drugs = v_drugs, review_note = nullif(btrim(p_note), ''),
       quote_delivery_fee_vnd = p_delivery_fee_vnd, counter_address = v_counter_address
   where id = r.id;
  insert into public.notifications (user_id, category, type, title, body, data)
  values (r.patient_id, 'GENERAL', 'PRESCRIPTION_PURCHASE_REVIEWED', 'Đã có kết quả tư vấn toa',
    'Mở toa để xem cách mua và báo giá của nhà thuốc.',
    jsonb_build_object('type', 'PRESCRIPTION_PURCHASE_REVIEWED', 'prescriptionId', r.id, 'recipientId', r.patient_id));
end;
$$;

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
      case when r.patient_id = v_user or r.pharmacist_id = v_user then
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
        case
        when not p_queue then 0
        when q.pharmacist_id = v_user and q.status = 'REVIEWING' then 0
        when q.pharmacist_id is null then 1
        else 2 end as priority,
        case when p_queue and q.pharmacist_id is null then q.created_at end as queue_time
      from private.prescription_purchase_requests q
      join public.users u on u.id = q.patient_id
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

notify pgrst, 'reload schema';
commit;

-- Kiểm: scripts/payments/test181.sql (sau khi chạy 179, 180, 181).
