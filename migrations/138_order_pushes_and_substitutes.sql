-- 138_order_pushes_and_substitutes (DFOI-460, DFOI-464). Chạy sau 136. Chạy lại được. Không cần bản app mới để an toàn.
-- (1) Mỗi push của đơn mang recipientId + role (PATIENT | PHARMACIST) của người NHẬN: BE ghi đúng một hàng hộp thư
--     mỗi người (cả khi không có token, cả khi nhiều máy), app biết mở S66 hay p59.
-- (2) Thuốc thay thế (A1–A6): dược sĩ đề nghị thay một dòng khi đơn ACCEPTED; khách chọn hoặc không. Còn đề nghị
--     chờ khách thì chưa lên đơn được (trigger). Đơn rời ACCEPTED thì đề nghị chưa trả lời bị xoá.
-- Deploy: chạy 138 → deploy BE có /items/{itemId}/substitute → cài app.

-- ============================================================== (1) push
create or replace function private.order_push(p_user uuid, p_title text, p_body text, p_type text, p_order uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when p_user is null then '[]'::jsonb else jsonb_build_array(jsonb_build_object(
    'tokens', private.user_push_tokens(p_user), 'title', p_title, 'body', p_body, 'type', p_type, 'orderId', p_order,
    'recipientId', p_user,
    'role', case when exists (select 1 from public.orders o where o.id = p_order and o.user_id = p_user)
                 then 'PATIENT' else 'PHARMACIST' end)) end;
$$;

-- ============================================================== (2) thay thế
alter table public.order_items
  add column if not exists substitute_drug_id  uuid references public.commercial_drugs(id),
  add column if not exists substitute_name     text,
  add column if not exists substitute_quantity integer check (substitute_quantity between 1 and 1000),
  add column if not exists substitute_note     text check (char_length(substitute_note) <= 300);

-- Thân lấy từ 136, thêm 'substitute' cho mỗi dòng.
create or replace function private.order_dto(o public.orders)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', o.id, 'code', private.order_code(o), 'status', o.status,
    'userId', o.user_id, 'userName', (select u.full_name from public.users u where u.id = o.user_id),
    'forMemberId', o.for_member_id, 'forMemberName', (select u.full_name from public.users u where u.id = o.for_member_id),
    'pharmacistId', o.pharmacist_id, 'pharmacistName', (select u.full_name from public.users u where u.id = o.pharmacist_id),
    'pharmacyName', (select p.workplace from public.pharmacist_profiles p where p.user_id = o.pharmacist_id),
    'sessionId', o.session_id, 'deliveryMethod', o.delivery_method, 'deliveryAddress', o.delivery_address,
    'deliveryFeeVnd', o.delivery_fee_vnd, 'subtotalVnd', o.subtotal_vnd, 'totalVnd', o.total_vnd, 'note', o.note,
    'cancelReason', o.cancel_reason, 'cancelledBy', o.cancelled_by,
    'createdAt', o.created_at, 'routedAt', o.routed_at, 'pricedAt', o.priced_at, 'paidAt', o.paid_at,
    'deliveredAt', o.delivered_at,
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'drugId', i.commercial_drug_id, 'name', i.drug_name,
               'quantity', i.quantity, 'unitPriceVnd', i.unit_price_vnd, 'available', i.available,
               'substitute', case when i.substitute_drug_id is null then null else jsonb_build_object(
                 'drugId', i.substitute_drug_id, 'name', i.substitute_name, 'quantity', i.substitute_quantity,
                 'note', i.substitute_note) end) order by i.drug_name, i.id)
               from public.order_items i where i.order_id = o.id), '[]'::jsonb),
    'history', coalesce((select jsonb_agg(jsonb_build_object('pharmacistId', h.pharmacist_id,
               'pharmacistName', (select u.full_name from public.users u where u.id = h.pharmacist_id),
               'routedAt', h.routed_at, 'closedAt', h.closed_at, 'outcome', h.outcome, 'reason', h.reason) order by h.routed_at)
               from public.order_pharmacy_history h where h.order_id = o.id), '[]'::jsonb));
$$;

-- Một dòng chữ vào chat của đơn (nếu chat còn mở), để người kia thấy ngay trong p19 / chat của khách.
create or replace function private.order_chat_note(o public.orders, p_sender uuid, p_text text)
returns void language sql security definer set search_path = '' as $$
  insert into public.chat_messages (id, session_id, sender_id, message_type, content)
  select gen_random_uuid(), o.session_id, p_sender, 'TEXT', left(p_text, 4000)
   where o.session_id is not null
     and exists (select 1 from public.consultation_sessions s where s.id = o.session_id and s.status = 'ACTIVE');
$$;

-- A1/A2. p_args = {itemId, drugId, quantity?, note?}. quantity mặc định = số lượng của dòng.
create or replace function public.order_substitute_propose(p_actor uuid, p_order uuid, p_args jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o      public.orders%rowtype := private.order_for_pharmacist(p_actor, p_order);
  v_item public.order_items%rowtype;
  v_drug public.commercial_drugs%rowtype;
  v_qty  integer;
  v_note text := nullif(btrim(coalesce(p_args ->> 'note', '')), '');
begin
  if o.status <> 'ACCEPTED' then raise exception 'conflict: order is %', o.status; end if;
  begin
    select * into v_item from public.order_items
     where id = (p_args ->> 'itemId')::uuid and order_id = o.id for update;
    select * into v_drug from public.commercial_drugs
     where id = (p_args ->> 'drugId')::uuid and coalesce(is_active, true);
    v_qty := coalesce((p_args ->> 'quantity')::integer, v_item.quantity);
  exception when invalid_text_representation or numeric_value_out_of_range then
    raise exception 'invalid: itemId, drugId and quantity';
  end;
  if v_item.id is null then raise exception 'not found: order line'; end if;
  if v_drug.id is null then raise exception 'invalid: unknown drug'; end if;
  if v_qty not between 1 and 1000 then raise exception 'invalid: quantity 1 to 1000'; end if;
  if char_length(v_note) > 300 then raise exception 'invalid: note at most 300 characters'; end if;
  if v_drug.id = v_item.commercial_drug_id or exists (select 1 from public.order_items
       where order_id = o.id and id <> v_item.id and commercial_drug_id = v_drug.id) then
    raise exception 'conflict: drug already on the order';
  end if;
  update public.order_items set substitute_drug_id = v_drug.id, substitute_name = v_drug.ten_thuoc,
         substitute_quantity = v_qty, substitute_note = v_note
   where id = v_item.id;
  update public.orders set updated_at = now() where id = o.id returning * into o;
  perform private.order_chat_note(o, p_actor, 'Đề nghị thay ' || v_item.drug_name || ' bằng ' || v_drug.ten_thuoc
    || ' × ' || v_qty || coalesce(' (' || v_note || ')', '') || '. Mở đơn ' || private.order_code(o) || ' để chọn.');
  return private.order_dto(o) || jsonb_build_object('pushes', private.order_push(o.user_id,
    'Nhà thuốc đề nghị thuốc thay thế',
    v_item.drug_name || ' → ' || v_drug.ten_thuoc || '. Mở đơn ' || private.order_code(o) || ' để chọn.',
    'ORDER_SUBSTITUTE', o.id));
end;
$$;

-- A3. Chọn → dòng được thay (giá xoá, dược sĩ lên đơn lại); không chọn → dòng giữ nguyên.
create or replace function public.order_substitute_answer(p_actor uuid, p_order uuid, p_item uuid, p_accept boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o      public.orders%rowtype;
  v_item public.order_items%rowtype;
begin
  if p_accept is null then raise exception 'invalid: accept required'; end if;
  select * into o from public.orders where id = p_order for update;
  if not found then raise exception 'not found: order'; end if;
  if o.user_id is distinct from p_actor then raise exception 'forbidden: not your order'; end if;
  if o.status <> 'ACCEPTED' then raise exception 'conflict: order is %', o.status; end if;
  select * into v_item from public.order_items where id = p_item and order_id = o.id for update;
  if not found or v_item.substitute_drug_id is null then raise exception 'conflict: no substitute to answer'; end if;
  if p_accept then
    update public.order_items set commercial_drug_id = v_item.substitute_drug_id, drug_name = v_item.substitute_name,
           quantity = v_item.substitute_quantity, unit_price_vnd = null, available = true,
           substitute_drug_id = null, substitute_name = null, substitute_quantity = null, substitute_note = null
     where id = v_item.id;
  else
    update public.order_items set substitute_drug_id = null, substitute_name = null, substitute_quantity = null,
           substitute_note = null
     where id = v_item.id;
  end if;
  update public.orders set updated_at = now() where id = o.id returning * into o;
  perform private.order_chat_note(o, p_actor,
    case when p_accept then 'Đồng ý thay ' else 'Không đồng ý thay ' end
    || v_item.drug_name || ' bằng ' || v_item.substitute_name || '.');
  return private.order_dto(o) || jsonb_build_object('pushes', private.order_push(o.pharmacist_id,
    case when p_accept then 'Khách đồng ý thuốc thay thế' else 'Khách không đồng ý thuốc thay thế' end,
    v_item.substitute_name || ' · đơn ' || private.order_code(o) || '.', 'ORDER_SUBSTITUTE_ANSWERED', o.id));
end;
$$;

-- Còn đề nghị chờ khách thì ACCEPTED → AWAITING_PAYMENT bị chặn; đơn đổi trạng thái thì xoá đề nghị chưa trả lời.
create or replace function private.order_substitute_guard()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status is distinct from old.status then
    if old.status = 'ACCEPTED' and new.status = 'AWAITING_PAYMENT'
       and exists (select 1 from public.order_items where order_id = new.id and substitute_drug_id is not null) then
      raise exception 'conflict: a substitute is waiting for the customer';
    end if;
    update public.order_items set substitute_drug_id = null, substitute_name = null, substitute_quantity = null,
           substitute_note = null
     where order_id = new.id and substitute_drug_id is not null;
  end if;
  return new;
end;
$$;
drop trigger if exists orders_substitute_guard on public.orders;
create trigger orders_substitute_guard before update of status on public.orders
  for each row execute function private.order_substitute_guard();

revoke all on function private.order_chat_note(public.orders, uuid, text) from public, anon, authenticated;
revoke all on function private.order_substitute_guard() from public, anon, authenticated;
revoke all on function public.order_substitute_propose(uuid, uuid, jsonb) from public, anon, authenticated;
revoke all on function public.order_substitute_answer(uuid, uuid, uuid, boolean) from public, anon, authenticated;
grant execute on function public.order_substitute_propose(uuid, uuid, jsonb) to service_role;
grant execute on function public.order_substitute_answer(uuid, uuid, uuid, boolean) to service_role;

-- Kiểm sau khi chạy (SQL editor):
--   select count(*) from information_schema.columns where table_name = 'order_items' and column_name like 'substitute%';  → 4
--   select tgname from pg_trigger where tgname = 'orders_substitute_guard';                                               → 1 dòng
--   select pg_get_functiondef('private.order_push(uuid,text,text,text,uuid)'::regprocedure) ~ 'recipientId';           → true
-- Gỡ: drop trigger orders_substitute_guard on public.orders; drop function public.order_substitute_propose(uuid,uuid,jsonb);
--     drop function public.order_substitute_answer(uuid,uuid,uuid,boolean); rồi chạy lại 136 (order_push, order_dto cũ).
