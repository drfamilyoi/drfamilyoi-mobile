-- 182_order_item_dosage (DFOI-497, phần đơn thuốc): liều trên từng dòng đơn.
--  * order_items.rx (+ rx_original, rx_reason, rx_changed_by, rx_changed_at); check private.prescription_rx_ok (180).
--  * private.order_item_rx: rx của dòng, không có thì rx của dòng toa (orders.prescription_id + prescription_line_index).
--  * order_price (thân 153, live trùng md5 04/12): items[].rx + rxReason. Lý do bắt buộc khi dòng đã có liều; liều đầu tiên
--    cho thuốc giỏ hàng thì lý do là ghi chú tuỳ chọn. Chỉ chạy ở ACCEPTED = trước khi thanh toán (AC6). Phí 0–100.000 (DFOI-498).
--  * order_dto: **thân live 04/12** (có `'pharmacyName', o.pharmacy_name` của nhánh fix/admin-pharmacy-management chưa merge —
--    đừng chép từ 153) + rx / rxOriginal / rxReason.
--  * order_received (thân 136, live trùng md5): thuốc thêm vào danh sách với liều, số lần/ngày, cách dùng và số ngày cuối;
--    không có liều thì như cũ ("1", không hạn).
-- BE không đổi: POST /api/v1/orders/{id}/price chuyển nguyên body cho order_price.
-- Chạy sau 179–181. Đừng chạy lại 136/153 sau 182 (lỡ chạy thì chạy lại 182). Chạy lại được.
begin;

alter table public.order_items
  add column if not exists rx jsonb,
  add column if not exists rx_original jsonb,
  add column if not exists rx_reason text,
  add column if not exists rx_changed_by uuid references public.users(id),
  add column if not exists rx_changed_at timestamptz;
alter table public.order_items drop constraint if exists order_items_rx_ok;
alter table public.order_items add constraint order_items_rx_ok
  check (private.prescription_rx_ok(rx) and private.prescription_rx_ok(rx_original) and char_length(rx_reason) <= 300);

create or replace function private.order_item_rx(p_order uuid, p_line integer, p_rx jsonb)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(p_rx, (
    select r.drugs -> p_line -> 'rx'
      from public.orders o
      join private.prescription_purchase_requests r on r.id = o.prescription_id
     where o.id = p_order and p_line is not null));
$$;
revoke all on function private.order_item_rx(uuid, integer, jsonb) from public, anon, authenticated;

create or replace function private.order_dto(o public.orders)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', o.id, 'code', private.order_code(o), 'status', o.status,
    'prescriptionId', o.prescription_id, 'userId', o.user_id, 'userName', (select u.full_name from public.users u where u.id = o.user_id),
    'forMemberId', o.for_member_id, 'forMemberName', (select u.full_name from public.users u where u.id = o.for_member_id),
    'pharmacistId', o.pharmacist_id, 'pharmacistName', (select u.full_name from public.users u where u.id = o.pharmacist_id),
    'pharmacyName', o.pharmacy_name,
    'sessionId', o.session_id, 'deliveryMethod', o.delivery_method, 'deliveryAddress', o.delivery_address,
    'deliveryFeeVnd', o.delivery_fee_vnd, 'subtotalVnd', o.subtotal_vnd, 'totalVnd', o.total_vnd, 'note', o.note,
    'cancelReason', o.cancel_reason, 'cancelledBy', o.cancelled_by,
    'createdAt', o.created_at, 'routedAt', o.routed_at, 'pricedAt', o.priced_at, 'paidAt', o.paid_at,
    'deliveredAt', o.delivered_at,
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'drugId', i.commercial_drug_id, 'name', i.drug_name,
               'quantity', i.quantity, 'packaging', i.packaging, 'prescriptionLine', i.prescription_line_index, 'unitPriceVnd', i.unit_price_vnd, 'available', i.available,
               'substitute', case when i.substitute_drug_id is null then null else jsonb_build_object(
                 'drugId', i.substitute_drug_id, 'name', i.substitute_name, 'quantity', i.substitute_quantity,
                 'note', i.substitute_note) end,
               -- DFOI-497 (182)
               'rx', private.order_item_rx(i.order_id, i.prescription_line_index, i.rx),
               'rxOriginal', i.rx_original, 'rxReason', i.rx_reason) order by i.drug_name, i.id)
               from public.order_items i where i.order_id = o.id), '[]'::jsonb),
    'history', coalesce((select jsonb_agg(jsonb_build_object('pharmacistId', h.pharmacist_id,
               'pharmacistName', (select u.full_name from public.users u where u.id = h.pharmacist_id),
               'routedAt', h.routed_at, 'closedAt', h.closed_at, 'outcome', h.outcome, 'reason', h.reason) order by h.routed_at)
               from public.order_pharmacy_history h where h.order_id = o.id), '[]'::jsonb));
$$;

create or replace function public.order_price(p_actor uuid, p_order uuid, p_args jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o     public.orders%rowtype := private.order_for_pharmacist(p_actor, p_order);
  v_now timestamptz := now();
  v_fee integer;
  v_n   integer;
  v_sub integer;
begin
  if o.status <> 'ACCEPTED' then raise exception 'conflict: order is %', o.status; end if;
  begin
    v_fee := coalesce((p_args ->> 'deliveryFeeVnd')::integer, 0);
    update public.order_items i
       set available = coalesce((x ->> 'available')::boolean, true),
           packaging = case when i.prescription_line_index is not null
                            then coalesce(nullif(btrim(x ->> 'packaging'), ''), i.packaging)
                            else i.packaging end,
           unit_price_vnd = case when coalesce((x ->> 'available')::boolean, true)
                                 then (x ->> 'unitPriceVnd')::integer end
      from jsonb_array_elements(coalesce(p_args -> 'items', '[]'::jsonb)) x
     where i.order_id = o.id and i.id = (x ->> 'id')::uuid;
    get diagnostics v_n = row_count;
  exception when invalid_text_representation or check_violation or numeric_value_out_of_range then
    raise exception 'invalid: prices must be whole đồng from 1 to 100,000,000';
  end;
  if v_fee < 0 or v_fee > 100000 then raise exception 'invalid: delivery fee 0 to 100,000'; end if;  -- DFOI-498
  if o.delivery_method = 'PICKUP' and v_fee <> 0 then raise exception 'invalid: pickup has no delivery fee'; end if;
  if v_n <> (select count(*) from public.order_items where order_id = o.id) then
    raise exception 'invalid: every line needs a decision';
  end if;
  if exists (select 1 from public.order_items where order_id = o.id and available and unit_price_vnd is null) then
    raise exception 'invalid: every available line needs a price';
  end if;
  if exists (select 1 from public.order_items where order_id = o.id and available
               and prescription_line_index is not null
               and (packaging is null or char_length(packaging) > 250)) then
    raise exception 'invalid: prescription packaging required';
  end if;
  -- DFOI-497: liều. Chỉ dòng có rx khác liều hiện tại; ids đã được kiểm ở khối trên.
  if exists (
    select 1 from jsonb_array_elements(coalesce(p_args -> 'items', '[]'::jsonb)) x
      join public.order_items i on i.order_id = o.id and i.id = (x ->> 'id')::uuid
     where x ? 'rx'
       and x -> 'rx' is distinct from coalesce(private.order_item_rx(i.order_id, i.prescription_line_index, i.rx), '{}'::jsonb)
       and (not private.prescription_rx_ok(x -> 'rx')
            or char_length(x ->> 'rxReason') > 300
            or (coalesce(private.order_item_rx(i.order_id, i.prescription_line_index, i.rx), '{}'::jsonb) <> '{}'::jsonb
                and nullif(btrim(x ->> 'rxReason'), '') is null))
  ) then raise exception 'invalid: dosage change needs valid values and a reason'; end if;
  -- ponytail: thuốc thay thế đã chọn giữ rx của dòng; thêm trường riêng khi đơn có thay thế + liều cần tách.
  update public.order_items i
     set rx_original = coalesce(i.rx_original, private.order_item_rx(i.order_id, i.prescription_line_index, i.rx), '{}'::jsonb),
         rx = x -> 'rx',
         rx_reason = nullif(btrim(x ->> 'rxReason'), ''),
         rx_changed_by = p_actor,
         rx_changed_at = v_now
    from jsonb_array_elements(coalesce(p_args -> 'items', '[]'::jsonb)) x
   where i.order_id = o.id and i.id = (x ->> 'id')::uuid and x ? 'rx'
     and x -> 'rx' is distinct from coalesce(private.order_item_rx(i.order_id, i.prescription_line_index, i.rx), '{}'::jsonb);
  select sum(quantity * unit_price_vnd) into v_sub from public.order_items where order_id = o.id and available;
  if v_sub is null then raise exception 'invalid: at least one line must be available'; end if;
  update public.orders set subtotal_vnd = v_sub, delivery_fee_vnd = v_fee, total_vnd = v_sub + v_fee,
         status = 'AWAITING_PAYMENT', priced_at = v_now, updated_at = v_now where id = o.id returning * into o;
  return private.order_dto(o) || jsonb_build_object('pushes', private.order_push(o.user_id, 'Đơn đã có giá',
    'Đơn ' || private.order_code(o) || ' tổng ' || private.vnd_text(o.total_vnd) || '. Thanh toán để nhà thuốc giao hàng.',
    'ORDER_PRICED', o.id));
end;
$$;

create or replace function public.order_received(p_actor uuid, p_order uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o       public.orders%rowtype;
  v_now   timestamptz := now();
  v_today date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
  v_n     integer;
begin
  select * into o from public.orders where id = p_order for update;
  if not found or o.user_id is distinct from p_actor then raise exception 'not found: order'; end if;
  if o.status <> 'SHIPPING' then raise exception 'conflict: order is %', o.status; end if;
  update public.order_pharmacy_history set closed_at = v_now, outcome = 'DELIVERED'
   where order_id = o.id and pharmacist_id = o.pharmacist_id and closed_at is null;
  perform private.end_order_chat(o.session_id, v_now);
  update public.orders set status = 'DELIVERED', delivered_at = v_now, updated_at = v_now where id = o.id returning * into o;
  -- DFOI-497: liều cuối (của dòng đơn, không có thì của dòng toa); không có liều thì như cũ.
  insert into public.medication_plans (patient_id, commercial_drug_id, custom_medicine_name, dosage, instructions,
                                       stock_quantity, start_date, end_date, status, schedule_mode)
  select coalesce(o.for_member_id, o.user_id), i.commercial_drug_id, i.drug_name,
         case when x.rx ? 'dose' then left(concat_ws(' ', x.rx ->> 'dose', x.rx ->> 'doseUnit'), 100) else '1' end,
         concat_ws(' ',
           case when x.rx ? 'timesPerDay' then 'Ngày ' || (x.rx ->> 'timesPerDay') || ' lần.' end,
           case when nullif(btrim(x.rx ->> 'instructions'), '') is not null
                then rtrim(btrim(x.rx ->> 'instructions'), '.') || '.' end,
           'Thêm tự động từ đơn ' || private.order_code(o) || '. Mở thuốc để đặt giờ uống.'),
         i.quantity, v_today,
         case when x.rx ? 'days' then v_today + (x.rx ->> 'days')::int - 1 else date '9999-12-31' end,
         'ACTIVE', 'CUSTOM'
    from public.order_items i
    cross join lateral (select private.order_item_rx(i.order_id, i.prescription_line_index, i.rx) as rx) x
   where i.order_id = o.id and i.available;
  get diagnostics v_n = row_count;
  return private.order_dto(o) || jsonb_build_object('addedPlans', v_n,
    'pushes', private.order_push(o.pharmacist_id, 'Khách đã nhận hàng',
                                 'Đơn ' || private.order_code(o) || ' đã giao xong.', 'ORDER_DELIVERED', o.id));
end;
$$;

notify pgrst, 'reload schema';
commit;

-- Kiểm: scripts/payments/test182.sql (sau khi chạy 179–182).
