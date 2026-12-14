begin;

-- Keep the existing suspension endpoint. Resolve affected commitments in the
-- same transaction as the profile change, and only on the transition to suspended.
create or replace function private.resolve_suspended_pharmacist_commitments() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  b record;
  v_payment uuid;
  o public.orders%rowtype;
  v_next uuid;
  v_now timestamptz := clock_timestamp();
  v_reason constant text := 'Dược sĩ tạm ngưng hoạt động';
  v_body text;
  v_type text;
begin
  for b in
    update public.consultation_bookings
      set status = 'CANCELLED', cancelled_by = new.user_id, cancelled_at = v_now,
          decided_at = coalesce(decided_at, v_now), reject_reason = v_reason
      where pharmacist_id = new.user_id and status in ('REQUESTED','CONFIRMED')
        and session_id is null and ends_at > v_now
      returning id, patient_id
  loop
    -- Existing booking triggers close proposals and return eligible payments/lượt.
    perform public.record_notification(b.patient_id, 'BOOKING_CANCELLED', 'Lịch tư vấn đã hủy',
      v_reason || '. Xem lịch để theo dõi khoản hoàn hoặc lượt tư vấn.',
      jsonb_build_object('type','BOOKING_CANCELLED','bookingId',b.id,'role','PATIENT'), null);
  end loop;

  -- A booked session that is already underway cannot continue after the
  -- pharmacist loses access. Cancel only active sessions and compensate the
  -- interrupted booking, leaving the completed-session settlement in place.
  for b in
    update public.consultation_sessions s
      set status = 'CANCELLED', cancelled_by = new.user_id, ended_at = v_now
      from public.consultation_bookings booked
      where booked.session_id = s.id and booked.pharmacist_id = new.user_id
        and booked.status = 'CONFIRMED' and s.status = 'ACTIVE'
      returning s.id as session_id, booked.id as booking_id, booked.patient_id
  loop
    update public.call_records set ended_at = greatest(v_now, started_at)
      where session_id = b.session_id and ended_at is null;
    update public.consultation_bookings set status = 'CANCELLED', cancelled_by = new.user_id,
      cancelled_at = v_now, reject_reason = v_reason where id = b.booking_id;
    select id into v_payment from public.payments where session_id = b.session_id and purpose = 'CONSULTATION';
    if found then
      perform private.request_refund(v_payment, 'PHARMACIST_UNAVAILABLE', null);
    end if;
    insert into public.call_quota_ledger (owner_id, source, entry_type, amount, grant_id, session_id, member_id, unit, reason)
      select d.owner_id, d.source, 'RETURN', 1, d.grant_id, d.session_id, d.member_id, d.unit, 'PHARMACIST_UNAVAILABLE'
      from public.call_quota_ledger d where d.session_id = b.session_id and d.entry_type = 'DEDUCT'
      on conflict do nothing;
    perform public.record_notification(b.patient_id, 'BOOKING_CANCELLED', 'Phiên tư vấn đã dừng',
      v_reason || '. Xem lịch để theo dõi khoản hoàn hoặc lượt tư vấn.',
      jsonb_build_object('type','BOOKING_CANCELLED','bookingId',b.booking_id,'role','PATIENT'), null);
  end loop;

  for o in select * from public.orders
    where pharmacist_id = new.user_id and status in ('PENDING','ACCEPTED','AWAITING_PAYMENT','SHIPPING','DELIVERY_FAILED')
    order by id for update
  loop
    v_type := 'ORDER_DELIVERY_UPDATED';
    if o.status = 'PENDING' and o.prescription_id is null then
      v_next := private.order_route_next(o.id, 'TRANSFERRED', v_reason, v_now);
      if v_next is not null then
        perform public.record_notification(v_next, 'ORDER_NEW', 'Đơn thuốc mới',
          'Đơn ' || private.order_code(o) || ' đang chờ tiếp nhận.',
          jsonb_build_object('type','ORDER_NEW','orderId',o.id,'role','PHARMACIST'), null);
        v_body := 'Đơn ' || private.order_code(o) || ' đã chuyển sang nhà thuốc khác.';
      else
        v_type := 'ORDER_UNASSIGNED';
        v_body := 'Chưa có nhà thuốc khác tiếp nhận đơn ' || private.order_code(o) || '.';
      end if;
    elsif o.status in ('SHIPPING','DELIVERY_FAILED') then
      perform private.end_order_chat(o.session_id, v_now);
      update public.orders set status = 'DELIVERY_FAILED', delivery_issue_at = coalesce(delivery_issue_at, v_now),
        delivery_issue_reason = coalesce(delivery_issue_reason, v_reason),
        delivery_resolution = null, delivery_resolution_note = null, delivery_resolved_by = null, updated_at = v_now
        where id = o.id;
      v_body := 'Bộ phận hỗ trợ tiếp nhận đơn ' || private.order_code(o) || ' để sắp xếp giao nhận hoặc hoàn tiền.';
    else
      perform private.end_order_chat(o.session_id, v_now);
      update public.order_pharmacy_history set closed_at = v_now, outcome = 'CANCELLED', reason = v_reason
        where order_id = o.id and closed_at is null;
      update public.orders set status = 'CANCELLED', cancelled_by = new.user_id,
        cancel_reason = v_reason, routed_at = null, updated_at = v_now where id = o.id;
      v_type := 'ORDER_CANCELLED';
      v_body := 'Đơn ' || private.order_code(o) || ' đã hủy do dược sĩ tạm ngưng hoạt động.';
    end if;
    perform public.record_notification(o.user_id, v_type, 'Cập nhật đơn thuốc', v_body,
      jsonb_build_object('type',v_type,'orderId',o.id,'role','PATIENT'), null);
  end loop;
  return new;
end;
$$;
revoke all on function private.resolve_suspended_pharmacist_commitments() from public, anon, authenticated;
-- Ledger: a plan session ended here also fires zz_plan_session_settle (099). Both write RETURN rows keyed on
-- (session_id, unit) (call_quota_one_return), and CANCELLED never earns PLAN_CALL, so a unit is returned once.
drop trigger if exists resolve_suspended_pharmacist_commitments on public.pharmacist_profiles;
create trigger resolve_suspended_pharmacist_commitments
  after update of suspended on public.pharmacist_profiles for each row
  when (new.suspended and old.suspended is distinct from new.suspended)
  execute function private.resolve_suspended_pharmacist_commitments();
commit;

-- Kiểm (rollback): tạm ngưng một dược sĩ có lịch CONFIRMED chưa vào phiên → lịch CANCELLED, khách có dòng hộp thư.
--   begin; update public.pharmacist_profiles set suspended = true where user_id = '<pharmacist>';
--   select status from public.consultation_bookings where pharmacist_id = '<pharmacist>' and starts_at > now();
--   rollback;
