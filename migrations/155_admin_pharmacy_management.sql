-- Keep the pharmacist-facing pharmacies relationship from 131. A location
-- owns the editable details and can be shared by several pharmacist profiles.
begin;

create table public.pharmacy_locations (
  id uuid primary key default gen_random_uuid(),
  name text,
  address text,
  phone text,
  gpp_number text,
  logo_path text,
  is_active boolean not null default true,
  needs_admin_details boolean generated always as (
    nullif(btrim(name), '') is null or nullif(btrim(address), '') is null
    or nullif(btrim(phone), '') is null or nullif(btrim(gpp_number), '') is null
    or nullif(btrim(logo_path), '') is null
  ) stored
);
alter table public.pharmacy_locations enable row level security;
revoke all on public.pharmacy_locations from public, anon, authenticated;
grant select, update on public.pharmacy_locations to service_role;

insert into public.pharmacy_locations (id, name, address, phone, gpp_number, logo_path)
select id, name, address, phone, gpp_number, logo_path from public.pharmacies;

alter table public.pharmacies add column location_id uuid references public.pharmacy_locations(id);
update public.pharmacies set location_id = id;
alter table public.pharmacies alter column location_id set not null;
create index pharmacies_location_idx on public.pharmacies (location_id);

create or replace function private.attach_pharmacist_pharmacy() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  location public.pharmacy_locations%rowtype;
begin
  insert into public.pharmacy_locations (name, address, phone, gpp_number, logo_path)
  select coalesce(a.pharmacy_name, nullif(btrim(new.workplace), '')),
         a.pharmacy_address, a.pharmacy_phone, a.pharmacy_gpp_number, a.pharmacy_logo_path
    from (select 1) as profile
    left join public.pharmacist_applications a on a.id = new.application_id and a.user_id = new.user_id
  returning * into location;
  insert into public.pharmacies (id, pharmacist_id, location_id, name, address, phone, gpp_number, logo_path)
  values (location.id, new.user_id, location.id, location.name, location.address,
          location.phone, location.gpp_number, location.logo_path);
  return new;
end;
$$;

create function private.sync_pharmacy_location() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.pharmacies set name = new.name, address = new.address, phone = new.phone,
    gpp_number = new.gpp_number, logo_path = new.logo_path where location_id = new.id;
  if new.name is distinct from old.name then
    update public.pharmacist_profiles p set workplace = new.name
    from public.pharmacies a where a.location_id = new.id and p.user_id = a.pharmacist_id;
  end if;
  return new;
end;
$$;
revoke all on function private.sync_pharmacy_location() from public, anon, authenticated;
create trigger pharmacy_sync_details after update of name, address, phone, gpp_number, logo_path
  on public.pharmacy_locations for each row execute function private.sync_pharmacy_location();

create function public.admin_move_pharmacist_pharmacy(p_pharmacist uuid, p_location uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  location public.pharmacy_locations%rowtype;
begin
  select * into location from public.pharmacy_locations where id = p_location for share;
  if not found then raise sqlstate 'PT404' using message = 'Không tìm thấy nhà thuốc'; end if;
  if not location.is_active then
    raise sqlstate 'PT409' using message = 'Nhà thuốc đích đã ngừng hoạt động';
  end if;

  update public.pharmacies set location_id = location.id, name = location.name,
    address = location.address, phone = location.phone, gpp_number = location.gpp_number,
    logo_path = location.logo_path where pharmacist_id = p_pharmacist;
  if not found then raise sqlstate 'PT404' using message = 'Không tìm thấy hồ sơ dược sĩ'; end if;
  update public.pharmacist_profiles set workplace = location.name where user_id = p_pharmacist;
end;
$$;
revoke all on function public.admin_move_pharmacist_pharmacy(uuid, uuid) from public, anon, authenticated;
grant execute on function public.admin_move_pharmacist_pharmacy(uuid, uuid) to service_role;

-- An assigned pharmacist can read the shared logo, without gaining access to
-- the other applicants' documents stored in the same private bucket.
create policy pharmacy_assigned_logo_read on storage.objects for select to authenticated
  using (bucket_id = 'pharmacist-docs' and exists (
    select 1 from public.pharmacies a
    where a.pharmacist_id = (select auth.uid()) and a.logo_path = storage.objects.name
  ));

-- Preserve the location at each routing attempt. For routes that predate
-- this migration, the existing pharmacist's location is the available baseline.
alter table public.order_pharmacy_history
  add column pharmacy_id uuid references public.pharmacy_locations(id),
  add column pharmacy_name text,
  add column pharmacy_address text;
alter table public.orders
  add column pharmacy_id uuid references public.pharmacy_locations(id),
  add column pharmacy_name text,
  add column pharmacy_address text;
update public.order_pharmacy_history h
set pharmacy_id = a.location_id, pharmacy_name = a.name, pharmacy_address = a.address
from public.pharmacies a where a.pharmacist_id = h.pharmacist_id;
update public.orders o
set pharmacy_id = a.location_id, pharmacy_name = a.name, pharmacy_address = a.address
from public.pharmacies a
where a.pharmacist_id = coalesce(o.pharmacist_id, (
  select h.pharmacist_id from public.order_pharmacy_history h where h.order_id = o.id
  order by h.routed_at desc, h.id desc limit 1
));
create index admin_orders_created_idx on public.orders (created_at desc, id desc);
create index admin_orders_pharmacy_created_idx on public.orders (pharmacy_id, created_at desc, id desc);

create function private.pharmacist_pharmacy_active(p_pharmacist uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.pharmacies a join public.pharmacy_locations f on f.id = a.location_id
    where a.pharmacist_id = p_pharmacist and f.is_active
  );
$$;
revoke all on function private.pharmacist_pharmacy_active(uuid) from public, anon, authenticated;

create function private.snapshot_order_route_pharmacy() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  select f.id, f.name, f.address into new.pharmacy_id, new.pharmacy_name, new.pharmacy_address
    from public.pharmacies a join public.pharmacy_locations f on f.id = a.location_id
    where a.pharmacist_id = new.pharmacist_id and f.is_active for share of f;
  if not found then raise exception 'conflict: order pharmacy unavailable'; end if;

  -- Lock in the same order as an Admin update (location, then assignment).
  perform 1 from public.pharmacies
    where pharmacist_id = new.pharmacist_id and location_id = new.pharmacy_id for share;
  if not found then raise exception 'conflict: order pharmacy changed'; end if;
  return new;
end;
$$;
revoke all on function private.snapshot_order_route_pharmacy() from public, anon, authenticated;
create trigger order_route_pharmacy_snapshot before insert on public.order_pharmacy_history
  for each row execute function private.snapshot_order_route_pharmacy();

create function private.snapshot_current_order_pharmacy() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  select h.pharmacy_id, h.pharmacy_name, h.pharmacy_address
    into new.pharmacy_id, new.pharmacy_name, new.pharmacy_address
    from public.order_pharmacy_history h
    where h.order_id = new.id and h.pharmacist_id = new.pharmacist_id;
  return new;
end;
$$;
revoke all on function private.snapshot_current_order_pharmacy() from public, anon, authenticated;
create trigger order_current_pharmacy_snapshot before update of pharmacist_id on public.orders
  for each row when (new.pharmacist_id is not null and old.pharmacist_id is distinct from new.pharmacist_id)
  execute function private.snapshot_current_order_pharmacy();

grant select on public.orders, public.order_items, public.order_pharmacy_history, public.order_payouts
  to service_role;

create or replace function private.order_next_pharmacist(p_order uuid, p_user uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select x.id from (
    (select s.pharmacist_id as id, 0 as rank, null::numeric as rating
       from public.consultation_sessions s
      where s.patient_id = p_user and s.accepted_at is not null and s.order_id is null
      order by s.accepted_at desc limit 1)
    union all
    select p.user_id, 1, u.rating_avg from public.pharmacist_profiles p join public.users u on u.id = p.user_id
     where p.on_duty is true
  ) x
  where x.id is not null and x.id <> p_user and private.plan_pharmacist_ok(x.id, true)
    and private.pharmacist_pharmacy_active(x.id)
    and not exists (select 1 from public.order_pharmacy_history h where h.order_id = p_order and h.pharmacist_id = x.id)
  order by x.rank, x.rating desc nulls last, x.id
  limit 1;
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
    where r.id = o.prescription_id and private.plan_pharmacist_ok(r.pharmacist_id, false)
      and private.pharmacist_pharmacy_active(r.pharmacist_id);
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

create or replace function public.prescription_purchase_pharmacies()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'address', x.address)
    order by x.name, x.address), '[]'::jsonb)
  from (select distinct p.name, p.address from public.pharmacies p
    where auth.uid() is not null and nullif(btrim(p.address), '') is not null
      and private.plan_pharmacist_ok(p.pharmacist_id, false)
      and private.pharmacist_pharmacy_active(p.pharmacist_id)
    order by p.name, p.address limit 100) x;
$$;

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
                 'note', i.substitute_note) end) order by i.drug_name, i.id)
               from public.order_items i where i.order_id = o.id), '[]'::jsonb),
    'history', coalesce((select jsonb_agg(jsonb_build_object('pharmacistId', h.pharmacist_id,
               'pharmacistName', (select u.full_name from public.users u where u.id = h.pharmacist_id),
               'routedAt', h.routed_at, 'closedAt', h.closed_at, 'outcome', h.outcome, 'reason', h.reason) order by h.routed_at)
               from public.order_pharmacy_history h where h.order_id = o.id), '[]'::jsonb));
$$;

notify pgrst, 'reload schema';
commit;
