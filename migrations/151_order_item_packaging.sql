-- Snapshot the catalog packaging used for the quantity and unit price.
begin;

alter table public.order_items add column if not exists packaging text;

create or replace function private.snapshot_order_item_packaging()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' or new.commercial_drug_id is distinct from old.commercial_drug_id then
    select nullif(btrim(d.dong_goi::text), '') into new.packaging
      from public.commercial_drugs d where d.id = new.commercial_drug_id;
  end if;
  return new;
end;
$$;

revoke all on function private.snapshot_order_item_packaging() from public, anon, authenticated;

drop trigger if exists order_item_packaging on public.order_items;
create trigger order_item_packaging
before insert or update of commercial_drug_id on public.order_items
for each row execute function private.snapshot_order_item_packaging();

update public.order_items i
   set packaging = nullif(btrim(d.dong_goi::text), '')
  from public.commercial_drugs d
 where d.id = i.commercial_drug_id and i.packaging is null
   and nullif(btrim(d.dong_goi::text), '') is not null;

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
               'quantity', i.quantity, 'packaging', i.packaging, 'unitPriceVnd', i.unit_price_vnd, 'available', i.available,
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
