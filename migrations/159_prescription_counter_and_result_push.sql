begin;

alter table private.prescription_purchase_requests
  add column counter_address text check (char_length(counter_address) <= 500);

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
       where l ->> 'classification' is null or l ->> 'classification' not in ('OTC','ETC')) then
    raise exception 'invalid: choose a purchase method for each line';
  end if;
  if exists (select 1 from jsonb_array_elements(p_lines) l
    where nullif(btrim(l ->> 'packaging'), '') is null
       or char_length(btrim(l ->> 'packaging')) > 250) then
    raise exception 'invalid: choose a unit for each line';
  end if;
  if exists (select 1 from jsonb_array_elements(p_lines) l where l ->> 'classification' = 'ETC') then
    if v_counter_address is null or char_length(v_counter_address) > 500 then
      raise exception 'invalid: pharmacy address required (up to 500 characters)';
    end if;
  else
    v_counter_address := null;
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
      and coalesce(l ->> 'unitPriceVnd', '') !~ '^[1-9][0-9]{0,8}$'
  ) then raise exception 'invalid: prescription quote requires packaging and prices'; end if;
  if exists (select 1 from jsonb_array_elements(p_lines) l
    where l ->> 'classification' = 'OTC' and (l ->> 'unitPriceVnd')::int > 100000000) then
    raise exception 'invalid: prescription quote requires packaging and prices';
  end if;
  select coalesce(jsonb_agg(
      (l.drug - 'unitPriceVnd') || case when q.line ->> 'classification' = 'OTC'
        then jsonb_build_object('classification', 'OTC', 'packaging', btrim(q.line ->> 'packaging'),
             'unitPriceVnd', (q.line ->> 'unitPriceVnd')::integer)
        else jsonb_build_object('classification', 'ETC', 'packaging', btrim(q.line ->> 'packaging')) end order by l.n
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
revoke all on function public.prescription_purchase_quote_with_counter(uuid,jsonb,integer,text,text) from public, anon;
grant execute on function public.prescription_purchase_quote_with_counter(uuid,jsonb,integer,text,text) to authenticated;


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
          'quoteDeliveryFeeVnd', r.quote_delivery_fee_vnd, 'counterAddress', r.counter_address,
          'pharmacy', case when r.status = 'REVIEWED' then (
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

-- Keep result pushes paired with the inbox entry, including for older clients.
create function private.prescription_purchase_enqueue_result()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into private.prescription_purchase_push_queue (notification_id, prescription_id)
  values (new.id, (new.data ->> 'prescriptionId')::uuid);
  return new;
end;
$$;
revoke all on function private.prescription_purchase_enqueue_result() from public, anon, authenticated;
create trigger prescription_purchase_enqueue_result after insert on public.notifications
  for each row when (new.type = 'PRESCRIPTION_PURCHASE_REVIEWED')
  execute function private.prescription_purchase_enqueue_result();

create or replace function public.prescription_purchase_claim_pushes()
returns jsonb language sql security definer set search_path = '' as $$
  with batch as (
    select q.notification_id
    from private.prescription_purchase_push_queue q
    where q.available_at <= now()
    order by q.available_at, q.notification_id
    limit 20
    for update skip locked
  ), leased as (
    update private.prescription_purchase_push_queue q
    set lease_id = gen_random_uuid(), available_at = now() + interval '10 minutes'
    from batch where q.notification_id = batch.notification_id
    returning q.*
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', n.id, 'leaseId', l.lease_id, 'recipientId', n.user_id,
    'prescriptionId', l.prescription_id, 'type', n.type, 'title', n.title, 'body', n.body,
    'tokens', case
      when n.type = 'PRESCRIPTION_PURCHASE_NEW' and r.status = 'WAITING' and r.pharmacist_id is null
        and private.plan_pharmacist_ok(n.user_id, true) then private.user_push_tokens(n.user_id)
      when n.type = 'PRESCRIPTION_PURCHASE_REVIEWED' and r.status = 'REVIEWED'
        and n.user_id = r.patient_id then private.user_push_tokens(n.user_id)
      else '[]'::jsonb end
  )), '[]'::jsonb)
  from leased l
  join public.notifications n on n.id = l.notification_id
  join private.prescription_purchase_requests r on r.id = l.prescription_id;
$$;

notify pgrst, 'reload schema';
commit;
