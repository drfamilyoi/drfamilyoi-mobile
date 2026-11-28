-- Send pharmacy-reviewed prices with the prescription result. Checkout uses those prices.
begin;

alter table private.prescription_purchase_requests
  add column quote_delivery_fee_vnd integer check (quote_delivery_fee_vnd between 0 and 1000000);

create or replace function public.prescription_purchase_quote(
  p_id uuid, p_lines jsonb, p_delivery_fee_vnd integer, p_note text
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
       where l ->> 'classification' is null or l ->> 'classification' not in ('OTC','ETC')) then
    raise exception 'invalid: choose a purchase method for each line';
  end if;
  if p_delivery_fee_vnd is null or p_delivery_fee_vnd not between 0 and 1000000 then
    raise exception 'invalid: delivery fee 0 to 1,000,000';
  end if;
  if exists (
    select 1 from jsonb_array_elements(r.drugs) with ordinality as l(drug,n)
    join jsonb_array_elements(p_lines) with ordinality as q(line,n) using (n)
    where q.line ->> 'classification' = 'OTC' and private.prescription_counter_only(l.drug)
  ) then raise exception 'invalid: only approved prescription lines can be ordered online'; end if;
  if exists (
    select 1 from jsonb_array_elements(p_lines) l
    where l ->> 'classification' = 'OTC'
      and (coalesce(l ->> 'unitPriceVnd', '') !~ '^[1-9][0-9]{0,8}$'
        or nullif(btrim(l ->> 'packaging'), '') is null
        or char_length(btrim(l ->> 'packaging')) > 250)
  ) then raise exception 'invalid: prescription quote requires packaging and prices'; end if;
  if exists (select 1 from jsonb_array_elements(p_lines) l
    where l ->> 'classification' = 'OTC' and (l ->> 'unitPriceVnd')::int > 100000000) then
    raise exception 'invalid: prescription quote requires packaging and prices';
  end if;
  select coalesce(jsonb_agg(
      (l.drug - 'unitPriceVnd') || case when q.line ->> 'classification' = 'OTC'
        then jsonb_build_object('classification', 'OTC', 'packaging', btrim(q.line ->> 'packaging'),
             'unitPriceVnd', (q.line ->> 'unitPriceVnd')::integer)
        else jsonb_build_object('classification', 'ETC') end order by l.n
    ), '[]'::jsonb) into v_drugs
  from jsonb_array_elements(r.drugs) with ordinality as l(drug,n)
  join jsonb_array_elements(p_lines) with ordinality as q(line,n) using (n);
  if r.quote_delivery_fee_vnd is not null then
    if r.quote_delivery_fee_vnd = p_delivery_fee_vnd and r.drugs = v_drugs
       and r.review_note is not distinct from nullif(btrim(p_note), '') then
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
       quote_delivery_fee_vnd = p_delivery_fee_vnd
   where id = r.id;
  insert into public.notifications (user_id, category, type, title, body, data)
  values (r.patient_id, 'GENERAL', 'PRESCRIPTION_PURCHASE_REVIEWED', 'Đã có kết quả tư vấn toa',
    'Mở toa để xem cách mua và báo giá của nhà thuốc.',
    jsonb_build_object('prescriptionId', r.id, 'recipientId', r.patient_id));
end;
$$;
revoke all on function public.prescription_purchase_quote(uuid,jsonb,integer,text) from public, anon;
grant execute on function public.prescription_purchase_quote(uuid,jsonb,integer,text) to authenticated;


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
              then (l.drug - 'unitPriceVnd') || jsonb_build_object('classification', 'ETC')
              else l.drug end order by l.n)
            from jsonb_array_elements(r.drugs) with ordinality as l(drug, n)
          ), '[]'::jsonb), 'reviewNote', r.review_note, 'sessionId', r.session_id,
          'quoteDeliveryFeeVnd', r.quote_delivery_fee_vnd,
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

create or replace function private.snapshot_order_item_packaging()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' or new.commercial_drug_id is distinct from old.commercial_drug_id then
    if new.prescription_line_index is not null and nullif(btrim(new.packaging), '') is not null then
      return new;
    end if;
    select nullif(btrim(d.dong_goi::text), '') into new.packaging
      from public.commercial_drugs d where d.id = new.commercial_drug_id;
  end if;
  return new;
end;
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
    v_quoted := r.quote_delivery_fee_vnd is not null;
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

notify pgrst, 'reload schema';
commit;
