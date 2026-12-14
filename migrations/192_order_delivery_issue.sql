begin;

alter table public.orders
  drop constraint if exists orders_status_check,
  add constraint orders_status_check check (status in
    ('PENDING','ACCEPTED','AWAITING_PAYMENT','SHIPPING','DELIVERY_FAILED','DELIVERED','CANNOT_FULFIL','CANCELLED')),
  add column if not exists delivery_issue_reason text,
  add column if not exists delivery_issue_at timestamptz,
  add column if not exists delivery_resolution text check (delivery_resolution in ('RETRY','REFUND')),
  add column if not exists delivery_resolution_note text,
  add column if not exists delivery_resolved_by uuid references public.users(id) on delete set null,
  add column if not exists delivery_refund_payment_id uuid references public.payments(id) on delete set null;

alter table public.payments
  drop constraint if exists payments_refund_reason_check,
  add constraint payments_refund_reason_check check (refund_reason in
    ('REJECTED','EXPIRED','CANCELLED_BY_PATIENT','BOOKING_CANCELLED','NO_SHOW',
     'PHARMACIST_UNAVAILABLE','SLOT_TAKEN','LATE_PAYMENT','REQUEST_FAILED','COMPLAINT','DELIVERY_FAILED'));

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
    'deliveryIssueReason', o.delivery_issue_reason, 'deliveryResolution', o.delivery_resolution,
    'deliveryResolutionNote', o.delivery_resolution_note,
    'deliveryRefundStatus', (select p.status from public.payments p where p.id = o.delivery_refund_payment_id),
    'deliveryRefundSimulated', (select p.refund_gateway_ref like 'SBRF-%' from public.payments p where p.id = o.delivery_refund_payment_id),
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

create or replace function public.order_delivery_issue(p_actor uuid, p_order uuid, p_action text, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o public.orders%rowtype;
  v_now timestamptz := clock_timestamp();
  v_reason text := nullif(btrim(p_reason), '');
  v_payment uuid;
  v_push jsonb := '[]'::jsonb;
begin
  if p_action is null or p_action not in ('REPORT','RETRY','REFUND') then
    raise exception 'invalid: thao tác giao hàng không hợp lệ';
  end if;
  if p_action <> 'REPORT' then perform private.require_admin(p_actor); end if;
  select * into o from public.orders where id = p_order for update;
  if not found or (p_action = 'REPORT' and o.user_id is distinct from p_actor) then
    raise exception 'not found: order';
  end if;
  if v_reason is null or char_length(v_reason) > 500 then
    raise exception 'invalid: nhập lý do giao nhận (1–500 ký tự)';
  end if;
  if (p_action = 'REPORT' and o.status = 'DELIVERY_FAILED')
     or (o.delivery_resolution = p_action and
        ((p_action = 'RETRY' and o.status = 'SHIPPING') or (p_action = 'REFUND' and o.status = 'CANCELLED'))) then
    return private.order_dto(o) || jsonb_build_object('pushes', v_push);
  end if;

  if p_action = 'REPORT' then
    if o.status <> 'SHIPPING' then raise exception 'conflict: đơn đã đổi trạng thái'; end if;
    update public.orders set status = 'DELIVERY_FAILED', delivery_issue_reason = v_reason,
      delivery_issue_at = v_now, delivery_resolution = null, delivery_resolution_note = null,
      delivery_resolved_by = null, updated_at = v_now
      where id = o.id returning * into o;
  else
    -- Admin can act on a customer report or a delivery failure verified outside the app.
    if o.status not in ('SHIPPING','DELIVERY_FAILED') then raise exception 'conflict: đơn đã đổi trạng thái'; end if;
    select id into v_payment from public.payments
      where order_id = o.id and purpose = 'ORDER' and status in ('PAID','REFUND_PENDING','REFUNDED')
      order by paid_at desc nulls last, id limit 1 for update;
    if v_payment is null then raise exception 'conflict: không tìm thấy thanh toán của đơn'; end if;
    if p_action = 'REFUND' then
      if not private.request_refund(v_payment, 'DELIVERY_FAILED', null) and not exists (
        select 1 from public.payments where id = v_payment and status in ('REFUND_PENDING','REFUNDED')
      ) then raise exception 'conflict: không thể hoàn khoản thanh toán'; end if;
      update public.order_pharmacy_history set closed_at = v_now, outcome = 'CANCELLED'
        where order_id = o.id and closed_at is null;
      perform private.end_order_chat(o.session_id, v_now);
    elsif not exists (select 1 from public.payments where id = v_payment and status = 'PAID') then
      raise exception 'conflict: đơn đang được hoàn tiền';
    end if;
    update public.orders set status = case p_action when 'REFUND' then 'CANCELLED' else 'SHIPPING' end,
      delivery_issue_at = coalesce(delivery_issue_at, v_now),
      delivery_issue_reason = coalesce(delivery_issue_reason, v_reason),
      delivery_resolution = p_action, delivery_resolution_note = v_reason, delivery_resolved_by = p_actor,
      delivery_refund_payment_id = case when p_action = 'REFUND' then v_payment end,
      cancelled_by = case when p_action = 'REFUND' then p_actor else cancelled_by end,
      cancel_reason = case when p_action = 'REFUND' then 'Không giao được đơn' else cancel_reason end,
      updated_at = v_now where id = o.id returning * into o;
    v_push := private.order_push(o.user_id, 'Cập nhật giao nhận',
      private.order_code(o) || case p_action when 'REFUND' then ' đã đóng và chuyển sang hoàn tiền.'
        else ' đã được sắp xếp giao lại hoặc nhận lại tại nhà thuốc.' end,
      'ORDER_DELIVERY_UPDATED', o.id);
  end if;
  return private.order_dto(o) || jsonb_build_object('pushes', v_push);
end;
$$;
revoke all on function public.order_delivery_issue(uuid,uuid,text,text) from public, anon, authenticated;
grant execute on function public.order_delivery_issue(uuid,uuid,text,text) to service_role;

-- A refund from the existing complaint flow can also close a reported delivery
-- issue. The existing payout-reversal trigger continues to own the ledger.
create or replace function private.close_delivery_issue_after_complaint_refund() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_session uuid;
  v_now timestamptz := clock_timestamp();
begin
  update public.orders set status = 'CANCELLED', delivery_resolution = 'REFUND',
    delivery_refund_payment_id = new.id, cancel_reason = 'Đã hoàn tiền theo khiếu nại', updated_at = v_now
    where id = new.order_id and status = 'DELIVERY_FAILED' returning session_id into v_session;
  if found then
    update public.order_pharmacy_history set closed_at = v_now, outcome = 'CANCELLED'
      where order_id = new.order_id and closed_at is null;
    perform private.end_order_chat(v_session, v_now);
  end if;
  return new;
end;
$$;
revoke all on function private.close_delivery_issue_after_complaint_refund() from public, anon, authenticated;
drop trigger if exists close_delivery_issue_after_complaint_refund on public.payments;
create trigger close_delivery_issue_after_complaint_refund after update of status on public.payments
  for each row when (new.purpose = 'ORDER' and new.refund_reason = 'COMPLAINT'
    and new.status = 'REFUNDED' and new.status is distinct from old.status)
  execute function private.close_delivery_issue_after_complaint_refund();

-- A reported issue never locks the customer out: the parcel can still arrive. "Đã nhận hàng" also
-- closes a DELIVERY_FAILED order (the report stays on the order as history). Patched in place, so the
-- live body of order_received (187) is kept; an unknown body stops the migration instead of guessing.
do $$
declare
  v_def text := pg_get_functiondef('public.order_received(uuid,uuid)'::regprocedure);
  v_old constant text := $q$if o.status <> 'SHIPPING' then raise exception$q$;
  v_new constant text := $q$if o.status not in ('SHIPPING', 'DELIVERY_FAILED') then raise exception$q$;
begin
  if position(v_new in v_def) > 0 then return; end if;
  if position(v_old in v_def) = 0 then
    raise exception '192: order_received has an unexpected body; patch it by hand';
  end if;
  execute replace(v_def, v_old, v_new);
end $$;

notify pgrst, 'reload schema';
commit;

-- Kiểm (rollback): báo sự cố rồi vẫn "Đã nhận hàng" được.
--   begin;
--   select id, user_id from public.orders where status = 'SHIPPING' limit 1;          -- lấy <order>, <user>
--   select public.order_delivery_issue('<user>', '<order>', 'REPORT', 'Chưa nhận được');  -- status DELIVERY_FAILED
--   select public.order_received('<user>', '<order>')->>'status';                     -- DELIVERED
--   rollback;
