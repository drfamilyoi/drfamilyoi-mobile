-- Pharmacy-approved OTC lines can be ordered by reference to a reviewed prescription.
begin;

alter table public.orders add column prescription_id uuid references private.prescription_purchase_requests(id);
alter table public.order_items
  alter column commercial_drug_id drop not null,
  add column prescription_line_index integer check (prescription_line_index >= 0),
  add constraint order_item_requires_source
    check (commercial_drug_id is not null or prescription_line_index is not null);

create unique index order_items_prescription_line
  on public.order_items(order_id, prescription_line_index)
  where prescription_line_index is not null;

create index if not exists commercial_drugs_purchase_exact_name
  on public.commercial_drugs (lower(btrim(ten_thuoc)))
  where coalesce(is_active, true) and not coalesce(is_da_rut_so_dang_ky, false)
    and not coalesce(is_het_han, false);

create or replace function private.prescription_counter_only(p_line jsonb)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(p_line ->> 'classification' = 'ETC', false)
    or case when p_line ->> 'drugId' is not null then
      not private.order_drug_online_ok((p_line ->> 'drugId')::uuid)
    else coalesce((
      select bool_and(coalesce(d.phan_loai_thuoc_enum = 1, false))
      from public.commercial_drugs d
      where lower(btrim(d.ten_thuoc)) = lower(btrim(p_line ->> 'name'))
        and coalesce(d.is_active, true)
        and not coalesce(d.is_da_rut_so_dang_ky, false)
        and not coalesce(d.is_het_han, false)
    ), false) end;
$$;
revoke all on function private.prescription_counter_only(jsonb) from public, anon, authenticated;

create or replace function private.order_line_online_ok(
  p_order uuid, p_drug uuid, p_line integer
)
returns boolean language sql stable security definer set search_path = '' as $$
  select case when p_line is null then private.order_drug_online_ok(p_drug)
    else exists (
      select 1 from public.orders o
      join private.prescription_purchase_requests r on r.id = o.prescription_id
      where o.id = p_order and r.patient_id = o.user_id and r.status = 'REVIEWED'
        and r.drugs -> p_line ->> 'classification' = 'OTC'
        and (r.drugs -> p_line ->> 'drugId')::uuid is not distinct from p_drug
        and not private.prescription_counter_only(r.drugs -> p_line)
    ) end;
$$;
revoke all on function private.order_line_online_ok(uuid,uuid,integer) from public, anon, authenticated;

create or replace function private.order_item_otc_only()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not private.order_line_online_ok(new.order_id, new.commercial_drug_id, new.prescription_line_index) then
    raise exception 'invalid: only active OTC drugs can be ordered online';
  end if;
  if new.substitute_drug_id is not null and
     (new.prescription_line_index is not null or not private.order_drug_online_ok(new.substitute_drug_id)) then
    raise exception 'invalid: only active OTC drugs can be substituted';
  end if;
  return new;
end;
$$;
drop trigger order_item_otc_only on public.order_items;
create trigger order_item_otc_only
  before insert or update of commercial_drug_id, substitute_drug_id, prescription_line_index on public.order_items
  for each row execute function private.order_item_otc_only();

create or replace function private.order_otc_payment_only()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.order_items i where i.order_id = new.order_id and i.available
    and not private.order_line_online_ok(i.order_id, i.commercial_drug_id, i.prescription_line_index)) then
    raise exception 'invalid: only active OTC drugs can be paid online';
  end if;
  return new;
end;
$$;


create or replace function public.prescription_purchase_classify(
  p_id uuid, p_decisions text[], p_note text
)
returns void language plpgsql security definer set search_path = '' as $$
declare
  r private.prescription_purchase_requests%rowtype;
  v_drugs jsonb;
begin
  if not private.plan_pharmacist_ok(auth.uid(), false) then
    raise exception 'forbidden: approved pharmacist required';
  end if;
  select * into r from private.prescription_purchase_requests
    where id = p_id and pharmacist_id = auth.uid() and (status = 'REVIEWING' or (status = 'REVIEWED' and exists (
      select 1 from jsonb_array_elements(drugs) l
        where l ->> 'classification' is null
    ))) for update;
  if not found then raise exception 'conflict: request not assigned'; end if;
  if exists (select 1 from public.orders o where o.prescription_id = r.id) then
    raise exception 'conflict: prescription already ordered';
  end if;
  if p_decisions is null or cardinality(p_decisions) <> jsonb_array_length(r.drugs)
     or char_length(p_note) > 1000 or exists (
       select 1 from unnest(p_decisions) as d(value)
       where d.value is null or d.value not in ('OTC','ETC')
     ) or (cardinality(p_decisions) = 0 and nullif(btrim(p_note), '') is null) then
    raise exception 'invalid: choose a purchase method for each line';
  end if;
  if exists (
    select 1 from jsonb_array_elements(r.drugs) with ordinality as l(drug, n)
    where p_decisions[l.n::int] = 'OTC'
      and private.prescription_counter_only(l.drug)
  ) then raise exception 'invalid: only approved prescription lines can be ordered online'; end if;
  select coalesce(jsonb_agg(l.drug || jsonb_build_object(
    'classification', p_decisions[l.n::int]) order by l.n), '[]'::jsonb)
    into v_drugs from jsonb_array_elements(r.drugs) with ordinality as l(drug, n);
  update private.prescription_purchase_requests
     set status = 'REVIEWED', drugs = v_drugs, review_note = nullif(btrim(p_note), '')
   where id = r.id;
end;
$$;
revoke all on function public.prescription_purchase_classify(uuid,text[],text) from public, anon;
grant execute on function public.prescription_purchase_classify(uuid,text[],text) to authenticated;


create or replace function private.order_dto(o public.orders)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', o.id, 'code', private.order_code(o), 'status', o.status,
    'prescriptionId', o.prescription_id, 'userId', o.user_id, 'userName', (select u.full_name from public.users u where u.id = o.user_id),
    'forMemberId', o.for_member_id, 'forMemberName', (select u.full_name from public.users u where u.id = o.for_member_id),
    'pharmacistId', o.pharmacist_id, 'pharmacistName', (select u.full_name from public.users u where u.id = o.pharmacist_id),
    'pharmacyName', (select p.workplace from public.pharmacist_profiles p where p.user_id = o.pharmacist_id),
    'sessionId', o.session_id, 'deliveryMethod', o.delivery_method, 'deliveryAddress', o.delivery_address,
    'deliveryFeeVnd', o.delivery_fee_vnd, 'subtotalVnd', o.subtotal_vnd, 'totalVnd', o.total_vnd, 'note', o.note,
    'cancelReason', o.cancel_reason, 'cancelledBy', o.cancelled_by,
    'createdAt', o.created_at, 'routedAt', o.routed_at, 'pricedAt', o.priced_at, 'paidAt', o.paid_at,
    'deliveredAt', o.delivered_at,
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'drugId', i.commercial_drug_id, 'name', i.drug_name,
               'quantity', i.quantity, 'packaging', i.packaging, 'prescriptionLine', i.prescription_line_index, 'unitPriceVnd', i.unit_price_vnd, 'available', i.available,
               'substitute', case when i.substitute_drug_id is null then null else jsonb_build_object(
                 'drugId', i.substitute_drug_id, 'name', i.substitute_name, 'quantity', i.substitute_quantity,
                 'note', i.substitute_note) end) order by i.drug_name, i.id)
               from public.order_items i where i.order_id = o.id), '[]'::jsonb),
    'history', coalesce((select jsonb_agg(jsonb_build_object('pharmacistId', h.pharmacist_id,
               'pharmacistName', (select u.full_name from public.users u where u.id = h.pharmacist_id),
               'routedAt', h.routed_at, 'closedAt', h.closed_at, 'outcome', h.outcome, 'reason', h.reason) order by h.routed_at)
               from public.order_pharmacy_history h where h.order_id = o.id), '[]'::jsonb));
$$;

create or replace function private.order_route_next(p_order uuid, p_outcome text, p_reason text, p_now timestamptz)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  o         public.orders%rowtype;
  v_next    uuid;
  v_session uuid;
begin
  select * into o from public.orders where id = p_order for update;
  if o.pharmacist_id is not null then
    update public.order_pharmacy_history set closed_at = p_now, outcome = coalesce(p_outcome, 'TRANSFERRED'),
           reason = coalesce(p_reason, reason)
     where order_id = o.id and pharmacist_id = o.pharmacist_id and closed_at is null;
    perform private.end_order_chat(o.session_id, p_now);
  end if;
  if o.prescription_id is null then
    v_next := private.order_next_pharmacist(o.id, o.user_id);
  elsif o.pharmacist_id is null and o.status = 'PENDING' then
    select r.pharmacist_id into v_next from private.prescription_purchase_requests r
    where r.id = o.prescription_id and private.plan_pharmacist_ok(r.pharmacist_id, false);
    if not found then raise exception 'conflict: prescription pharmacist unavailable'; end if;
  end if;
  if v_next is null then
    update public.orders set status = 'CANNOT_FULFIL', pharmacist_id = null, session_id = null, routed_at = null,
           cancel_reason = 'NO_PHARMACY', updated_at = p_now where id = o.id;
    return null;
  end if;
  insert into public.consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at, topic, free, order_id)
  values (o.user_id, v_next, 'ACTIVE', p_now, p_now, 'Đơn thuốc ' || private.order_code(o), true, o.id)
  returning id into v_session;
  insert into public.order_pharmacy_history (order_id, pharmacist_id, session_id, routed_at)
  values (o.id, v_next, v_session, p_now);
  update public.orders set status = 'PENDING', pharmacist_id = v_next, session_id = v_session, routed_at = p_now,
         cancel_reason = null, updated_at = p_now where id = o.id;
  return v_next;
end;
$$;

create or replace function private.order_new_push(o public.orders)
returns jsonb language sql stable security definer set search_path = '' as $$
  select private.order_push(o.pharmacist_id, 'Đơn thuốc mới',
    case when o.prescription_id is not null then
      'Đơn ' || private.order_code(o) || ' từ toa bạn đã tư vấn đang chờ nhận.'
    else 'Đơn ' || private.order_code(o) || ' đang chờ bạn nhận trong '
      || (select coalesce(s.order_accept_minutes, 5) from public.platform_settings s) || ' phút.' end,
    'ORDER_NEW', o.id);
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
  if v_member = p_actor then v_member := null; end if;
  if v_member is not null and not exists (select 1 from public.family_relationships family
                                           where family.caregiver_id = p_actor and family.patient_id = v_member) then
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
  if v_rx_id is not null then
    select * into r from private.prescription_purchase_requests
     where id = v_rx_id and patient_id = p_actor and status = 'REVIEWED' for share;
    if not found then raise exception 'invalid: only approved prescription lines can be ordered online'; end if;
    if not private.plan_pharmacist_ok(r.pharmacist_id, false) then
      raise exception 'conflict: prescription pharmacist unavailable';
    end if;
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
      insert into public.order_items (order_id, commercial_drug_id, drug_name, quantity, prescription_line_index)
      select o.id, (l.drug ->> 'drugId')::uuid,
             coalesce(nullif(l.drug ->> 'productName', ''), l.drug ->> 'name'),
             (x.item ->> 'quantity')::int, (l.n - 1)::int
        from jsonb_array_elements(v_items) as x(item)
        join lateral jsonb_array_elements(r.drugs) with ordinality as l(drug, n)
          on l.n - 1 = (x.item ->> 'prescriptionLine')::int
       where l.drug ->> 'classification' = 'OTC';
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
  select * into o from public.orders where id = o.id;
  return private.order_dto(o) || jsonb_build_object('pushes', private.order_new_push(o));
end;
$$;

create or replace function public.order_transfer(p_actor uuid, p_order uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o     public.orders%rowtype;
  v_now timestamptz := now();
begin
  select * into o from public.orders where id = p_order for update;
  if not found or o.user_id is distinct from p_actor then raise exception 'not found: order'; end if;
  if o.status <> 'CANNOT_FULFIL' then raise exception 'conflict: order is %', o.status; end if;
  if o.prescription_id is not null then raise exception 'conflict: prescription order cannot transfer'; end if;
  perform private.order_route_next(o.id, 'TRANSFERRED', null, v_now);
  select * into o from public.orders where id = o.id;
  return private.order_dto(o) || jsonb_build_object('pushes', private.order_new_push(o));
end;
$$;

create or replace function public.order_refuse(p_actor uuid, p_order uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o        public.orders%rowtype := private.order_for_pharmacist(p_actor, p_order);
  v_now    timestamptz := now();
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if o.status not in ('PENDING', 'ACCEPTED') then raise exception 'conflict: order is %', o.status; end if;
  if v_reason is null then raise exception 'invalid: reason required'; end if;
  if char_length(v_reason) > 500 then raise exception 'invalid: reason at most 500 characters'; end if;
  update public.order_pharmacy_history set closed_at = v_now, outcome = 'REFUSED', reason = v_reason
   where order_id = o.id and pharmacist_id = p_actor and closed_at is null;
  update public.orders set status = 'CANNOT_FULFIL', cancel_reason = v_reason, routed_at = null, updated_at = v_now
   where id = o.id returning * into o;
  return private.order_dto(o) || jsonb_build_object('pushes', private.order_push(o.user_id, 'Nhà thuốc không xử lý được đơn',
    case when o.prescription_id is not null then v_reason
    else v_reason || '. Bạn có thể chuyển đơn ' || private.order_code(o) || ' cho nhà thuốc khác hoặc huỷ.' end,
    'ORDER_CANNOT_FULFIL', o.id));
end;
$$;

create or replace function public.order_substitute_propose(p_actor uuid, p_order uuid, p_args jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o      public.orders%rowtype := private.order_for_pharmacist(p_actor, p_order);
  v_item public.order_items%rowtype;
  v_drug public.commercial_drugs%rowtype;
  v_qty  integer;
  v_note text := nullif(btrim(coalesce(p_args ->> 'note', '')), '');
begin
  if o.prescription_id is not null then raise exception 'conflict: prescription order cannot substitute'; end if;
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
  if v_fee < 0 or v_fee > 1000000 then raise exception 'invalid: delivery fee 0 to 1,000,000'; end if;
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
  select sum(quantity * unit_price_vnd) into v_sub from public.order_items where order_id = o.id and available;
  if v_sub is null then raise exception 'invalid: at least one line must be available'; end if;
  update public.orders set subtotal_vnd = v_sub, delivery_fee_vnd = v_fee, total_vnd = v_sub + v_fee,
         status = 'AWAITING_PAYMENT', priced_at = v_now, updated_at = v_now where id = o.id returning * into o;
  return private.order_dto(o) || jsonb_build_object('pushes', private.order_push(o.user_id, 'Đơn đã có giá',
    'Đơn ' || private.order_code(o) || ' tổng ' || private.vnd_text(o.total_vnd) || '. Thanh toán để nhà thuốc giao hàng.',
    'ORDER_PRICED', o.id));
end;
$$;

create or replace function public.claim_order_timeouts(p_now timestamptz default now())
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r        record;
  o        public.orders%rowtype;
  v_min    integer := (select coalesce(s.order_accept_minutes, 5) from public.platform_settings s);
  v_next   uuid;
  v_pushes jsonb := '[]'::jsonb;
  v_n      integer := 0;
begin
  for r in select id from public.orders
            where prescription_id is null
              and status = 'PENDING' and routed_at <= p_now - make_interval(mins => v_min)
            order by routed_at for update skip locked loop
    v_next := private.order_route_next(r.id, 'TIMEOUT', 'Quá ' || v_min || ' phút chưa nhận', p_now);
    select * into o from public.orders where id = r.id;
    v_pushes := v_pushes || case when v_next is not null then private.order_new_push(o)
      else private.order_push(o.user_id, 'Chưa có nhà thuốc nhận đơn',
             'Chưa có nhà thuốc nhận đơn ' || private.order_code(o) || '. Bạn có thể sửa giỏ thuốc hoặc huỷ đơn.',
             'ORDER_UNASSIGNED', o.id) end;
    v_n := v_n + 1;
  end loop;
  return jsonb_build_object('forwarded', v_n, 'pushes', v_pushes);
end;
$$;

create or replace function public.prescription_purchase_list(p_queue boolean default false)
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
            select jsonb_agg(case when private.prescription_counter_only(l.drug)
              then l.drug || jsonb_build_object('classification', 'ETC')
              else l.drug end order by l.n)
            from jsonb_array_elements(r.drugs) with ordinality as l(drug, n)
          ), '[]'::jsonb), 'reviewNote', r.review_note, 'sessionId', r.session_id,
          'pharmacy', case when r.status = 'REVIEWED' then (
            select jsonb_build_object('name', p.name, 'address', p.address)
            from public.pharmacies p where p.pharmacist_id = r.pharmacist_id
              and nullif(btrim(p.address), '') is not null
            order by p.name, p.address limit 1
          ) end)
      else '{}'::jsonb end order by r.priority, r.queue_time, r.created_at desc), '[]'::jsonb)
    from (
      select q.*,
        case when not p_queue then null
             when q.pharmacist_id = v_user then nullif(btrim(u.full_name), '')
             else nullif(regexp_replace(btrim(u.full_name), '^.*[[:space:]]+', ''), '')
        end as patient_name,
        case
        when not p_queue then 0
        when q.pharmacist_id = v_user and q.status = 'REVIEWING' then 0
        when q.pharmacist_id is null then 1
        else 2 end as priority,
        case when p_queue and q.pharmacist_id is null then q.created_at end as queue_time
      from private.prescription_purchase_requests q
      join public.users u on u.id = q.patient_id
      where case when p_queue then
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
