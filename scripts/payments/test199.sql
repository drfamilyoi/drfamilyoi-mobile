-- Synthetic fixture only. test199.mjs isolates and rolls back each case.
-- CASE Dose retries, undo, moved alarms and stale editor
do $$
declare
  plan uuid := gen_random_uuid();
  payload jsonb := jsonb_build_object('patient_id',auth.uid(),'custom_medicine_name','Test A','dosage','1',
    'stock_quantity',10,'start_date',current_date,'end_date',current_date+7);
  slots jsonb := '[{"time":"08:00"},{"time":"18:00"}]';
  morning uuid;
  evening uuid;
  original jsonb;
  log_id uuid;
  result jsonb;
begin
  result := save_medication_schedule(plan,payload,slots);
  morning := (result #>> '{slots,0,id}')::uuid;
  evening := (result #>> '{slots,1,id}')::uuid;
  original := jsonb_build_object(morning,'08:00:00',evening,'18:00:00');
  perform save_medication_schedule(plan,payload,slots);
  assert (select count(*) = 2 from medication_schedules where plan_id = plan);
  assert (select stock_quantity = 10 from medication_plans where id = plan);
  result := record_medication_dose(null,morning,current_date,'08:00','TAKEN',1,null);
  assert result @> '{"applied":true,"stock":9,"stockChanged":true}', result::text;
  select id into strict log_id from medication_logs where schedule_id = morning;
  result := record_medication_dose(null,morning,current_date,'08:00','TAKEN',1,null);
  assert result @> '{"applied":true,"stock":9,"stockChanged":false}', result::text;
  result := record_medication_dose(log_id,null,null,null,'PENDING',1,
    (select dose_action_at from medication_logs where id=log_id));
  assert result @> '{"applied":false,"reason":"STALE"}', result::text;
  result := record_medication_dose(log_id,null,null,null,'PENDING',1,null);
  assert result @> '{"applied":true,"stock":10}', result::text;
  assert (select stock_quantity = 10 from medication_plans where id = plan);

  perform record_medication_dose(log_id,null,null,null,'TAKEN',1,null);
  slots := jsonb_build_array(jsonb_build_object('id',morning,'time','09:00'),jsonb_build_object('id',evening,'time','18:00'));
  perform save_medication_schedule(plan,payload,slots,original,10);
  result := record_medication_dose(null,morning,current_date,'08:00','TAKEN',1,now()-interval '1 hour');
  assert result @> '{"applied":false,"reason":"STALE"}', result::text;
  result := record_medication_dose(null,morning,current_date,'08:00','TAKEN',1,null);
  assert result @> '{"applied":false,"reason":"STALE"}', result::text;
  assert (select count(*) = 1 from medication_logs);
  assert (select status = 'TAKEN' and scheduled_time = '09:00' from medication_logs where id = log_id);
  assert (select stock_quantity = 9 from medication_plans where id = plan);
  begin
    perform save_medication_schedule(plan,payload,jsonb_set(slots,'{0,time}','"10:00"'),original,10);
    raise exception 'A stale form overwrote the newer time';
  exception when check_violation then
    assert sqlerrm = 'MEDICATION_SCHEDULE_CHANGED';
  end;
  assert (select reminder_time = '09:00' from medication_schedules where id = morning);
  result := record_medication_dose(log_id,null,null,null,'PENDING',1,null);
  assert result @> '{"applied":true,"stock":10}', result::text;
  result := record_medication_dose(null,gen_random_uuid(),current_date,'08:00','TAKEN',1,null);
  assert result @> '{"applied":false,"reason":"UNAVAILABLE"}', result::text;
end $$;

-- CASE Order replay, changed cart, delivery retry and pending refund
do $$
declare
  admin_id uuid := (select id from users where role = 'ADMIN');
  cart jsonb := jsonb_build_object('requestId',gen_random_uuid(),'deliveryMethod','DELIVERY','deliveryAddress','Test',
    'items',jsonb_build_array(jsonb_build_object('drugId',(select id from commercial_drugs),'quantity',1)));
  oid uuid;
  result jsonb;
begin
  oid := (order_create(auth.uid(),cart)->>'id')::uuid;
  result := order_create(auth.uid(),cart);
  assert (result->>'id')::uuid = oid and result->'pushes' = '[]'::jsonb;
  begin
    perform order_create(auth.uid(),jsonb_set(cart,'{items,0,quantity}','2'));
    raise exception 'Changed cart was accepted';
  exception when raise_exception then
    assert sqlerrm = 'conflict: order submission data changed';
  end;
  assert (select count(*) = 1 from orders);
  assert (select quantity = 1 from order_items where order_id = oid);
  update orders set status = 'SHIPPING', paid_at = now() where id = oid;
  insert into payments (order_id,purpose,status,paid_at) values (oid,'ORDER','PAID',now());
  result := order_delivery_issue(auth.uid(),oid,'REPORT','Missing');
  assert result->>'status' = 'DELIVERY_FAILED';
  result := order_delivery_issue(admin_id,oid,'RETRY','Retry');
  assert result @> '{"status":"SHIPPING","deliveryResolution":"RETRY"}', result::text;
  perform order_delivery_issue(auth.uid(),oid,'REPORT','Missing again');
  result := order_delivery_issue(admin_id,oid,'REFUND','Refund');
  assert result @> '{"status":"CANCELLED","deliveryResolution":"REFUND","deliveryRefundStatus":"REFUND_PENDING"}', result::text;
  assert (select status = 'REFUND_PENDING' and refund_reason = 'DELIVERY_FAILED' from payments where order_id = oid);
end $$;

-- CASE Replaced proposal, working hours, chat activity and rating eligibility
do $$
declare
  pharm uuid := (select user_id from pharmacist_profiles);
  start_time timestamptz := current_date + 2 + time '08:00';
  bid uuid;
  sid uuid;
  a uuid;
  b uuid;
  result jsonb;
  decision boolean;
begin
  insert into consultation_bookings (patient_id,pharmacist_id,starts_at,ends_at,topic,status,expires_at)
  values (auth.uid(),pharm,start_time,start_time+interval '30 min','Test','CONFIRMED',now()) returning id into bid;
  result := consultation_booking_change('reschedule',pharm,jsonb_build_object('id',bid,'startsAt',start_time+interval '1 hour'));
  a := (result #>> '{data,booking,proposal,id}')::uuid;
  result := consultation_booking_change('withdraw',pharm,jsonb_build_object('id',bid,'proposalId',a));
  assert result->>'code' = '0';
  result := consultation_booking_change('reschedule',pharm,jsonb_build_object('id',bid,'startsAt',start_time+interval '2 hours'));
  b := (result #>> '{data,booking,proposal,id}')::uuid;
  assert b <> a;
  foreach decision in array array[true,false] loop
    result := consultation_booking_change('answer',auth.uid(),jsonb_build_object('id',bid,'proposalId',a,'accept',decision));
    assert result @> '{"code":4107,"httpStatus":409}';
  end loop;
  result := consultation_booking_change('answer',auth.uid(),jsonb_build_object('id',bid,'accept',true));
  assert result->>'code' = '4107';
  result := consultation_booking_change('withdraw',pharm,jsonb_build_object('id',bid,'proposalId',a));
  assert result->>'code' = '4107';
  assert (select status = 'OPEN' from consultation_booking_proposals where id = b);
  assert (select starts_at = start_time from consultation_bookings where id = bid);
  update availability_periods set ends_at = '10:00' where user_id = pharm;
  result := consultation_booking_change('answer',auth.uid(),jsonb_build_object('id',bid,'proposalId',b,'accept',true));
  assert result->>'code' = '4101';
  assert (select status = 'EXPIRED' from consultation_booking_proposals where id = b);
  assert (select starts_at = start_time from consultation_bookings where id = bid);

  insert into consultation_sessions (status,patient_id,pharmacist_id,consultation_mode,created_at,accepted_at)
  values ('ACTIVE',auth.uid(),pharm,'PAID',now()-interval '30 min',now()-interval '20 min') returning id into sid;
  insert into chat_messages values (sid,auth.uid(),now()-interval '2 min');
  insert into payments (session_id,purpose,status) values (sid,'CONSULTATION','PAID');
  perform claim_plan_call_timeouts(now());
  assert (select status = 'ACTIVE' and not private.can_rate_consultation(s) from consultation_sessions s where id = sid);
  perform claim_plan_call_timeouts(now()+interval '4 min');
  assert (select status = 'COMPLETED' and not private.can_rate_consultation(s) from consultation_sessions s where id = sid);
  begin
    perform consult_rate(auth.uid(),sid,5,null);
    raise exception 'Unsettled session accepted rating';
  exception when raise_exception then
    assert sqlerrm like 'conflict:%';
  end;
  update payments set status = 'SETTLED' where session_id = sid;
  update consultation_bookings set session_id = sid where id = bid;
  assert (select not private.can_rate_consultation(s) from consultation_sessions s where id = sid);
  insert into dfoi_consultation.room_receipts values (sid,pharm);
  assert (select private.can_rate_consultation(s) from consultation_sessions s where id = sid);
  result := consult_rate(auth.uid(),sid,5,null);
  assert result->>'rating' = '5';
  assert (select not private.can_rate_consultation(s) from consultation_sessions s where id = sid);
end $$;

-- CASE Suspended pharmacist, inbox recipients and simulated refund markers
do $$
declare
  pharm uuid := (select user_id from pharmacist_profiles);
  bid uuid;
  unpaid uuid;
  shipping uuid;
begin
  insert into consultation_bookings (patient_id,pharmacist_id,starts_at,ends_at,topic,status,expires_at)
  values (auth.uid(),pharm,now()+interval '2 days',now()+interval '2 days 30 minutes','Test','CONFIRMED',now()) returning id into bid;
  insert into orders (user_id,pharmacist_id,delivery_method,status)
    values (auth.uid(),pharm,'PICKUP','AWAITING_PAYMENT') returning id into unpaid;
  insert into orders (user_id,pharmacist_id,delivery_method,delivery_address,status)
    values (auth.uid(),pharm,'DELIVERY','Test','SHIPPING') returning id into shipping;
  update pharmacist_profiles set suspended = true where user_id = pharm;
  update pharmacist_profiles set suspended = true where user_id = pharm;
  assert (select status = 'CANCELLED' from consultation_bookings where id = bid);
  assert (select status = 'CANCELLED' from orders where id = unpaid);
  assert (select status = 'DELIVERY_FAILED' from orders where id = shipping);
  assert (select count(*) = 3 from notifications where user_id = auth.uid());
  assert exists (select 1 from notifications where user_id = auth.uid() and type='BOOKING_CANCELLED' and data->>'bookingId'=bid::text);
  assert exists (select 1 from notifications where user_id = auth.uid() and type='ORDER_CANCELLED' and data->>'orderId'=unpaid::text);
  assert exists (select 1 from notifications where user_id = auth.uid() and type='ORDER_DELIVERY_UPDATED' and data->>'orderId'=shipping::text);
  insert into payments (purpose,status,booking_id,refund_gateway_ref) values
    ('CONSULTATION','REFUNDED',bid,'SBRF-001'),('CONSULTATION','REFUNDED',null,'OTHER-001');
  insert into payment_events (payment_id,type) select id,'PAYMENT_REFUNDED' from payments;
  assert (select data->>'simulated' = 'true' from payment_events e join payments p on e.payment_id=p.id where p.booking_id=bid);
  assert (select data->>'simulated' = 'false' from payment_events e join payments p on e.payment_id=p.id where p.booking_id is null);
  assert (select dfoi_consultation.booking_dto(b,auth.uid(),now()) #>> '{payment,refundSimulated}' = 'true'
          from consultation_bookings b where id=bid);
end $$;

-- CASE Original invitation address and unique AI exchange
do $$
declare
  gid uuid := (select id from family_groups);
  invite uuid;
  sid uuid := gen_random_uuid();
  exchange uuid := gen_random_uuid();
begin
  invite := invite_family_member_by_email(' Member@example.test ',gid);
  update users set email = 'changed@example.test' where email = 'member@example.test';
  assert invite_family_member_by_email('changed@example.test',gid) = invite;
  assert sent_family_email_invites(gid) #>> '{0,email}' = 'Member@example.test';
  perform set_config('test.uid',(select id::text from users where role='ADMIN'),true);
  assert sent_family_email_invites(gid) = '[]'::jsonb;
  for attempt in 1..2 loop
    insert into ai_chat_messages (session_id,exchange_id,role,content)
    values (sid,exchange,'user','Q'),(sid,exchange,'assistant','A')
    on conflict (session_id,exchange_id,role) do nothing;
  end loop;
  assert (select count(*) = 2 and count(distinct role) = 2 from ai_chat_messages where session_id=sid);
end $$;

-- CASE Closed complaints reject clinical revisions
do $$
declare
  rid uuid;
  outcome text;
begin
  foreach outcome in array array['RESOLVED','DISMISSED'] loop
    insert into reports (status) values ('OPEN') returning id into rid;
    insert into report_assessments (report_id,reviewer_id,finding,rationale,status)
    select rid,user_id,'APPROPRIATE','Initial','COMPLETED' from pharmacist_profiles;
    update report_assessments set rationale='Final' where report_id=rid;
    update reports set status=outcome where id=rid;
    begin
      update report_assessments set finding='MINOR_ISSUE', rationale='Changed' where report_id=rid;
      raise exception 'Clinical revision accepted after %', outcome;
    exception when sqlstate 'PT409' then
      assert (select finding = 'APPROPRIATE' and rationale = 'Final' from report_assessments where report_id=rid);
    end;
  end loop;
end $$;
