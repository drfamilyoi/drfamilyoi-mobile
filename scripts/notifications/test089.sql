-- DFOI-361 · kiểm 089. Chạy sau 089, tự rollback.
begin;
do $t$
declare
  v_admin uuid := (select id from public.users where role = 'ADMIN' and deleted_at is null limit 1);
  v_user uuid := (select id from public.users where role = 'PATIENT' and fcm_token is null and deleted_at is null limit 1);
  v_ph uuid := (select user_id from public.pharmacist_profiles limit 1);
  v_b uuid;
  v_n integer;
begin
  assert public.notification_category('PAYOUT_PAID') = 'TRANSACTION', 'payout → transaction';
  assert public.notification_category('FEE_CHANGE_REJECTED') = 'TRANSACTION', 'fee → transaction';
  assert public.notification_category('CONSULTATION_PAID') = 'TRANSACTION', 'consult payment → transaction';
  assert public.notification_category('BOOKING_REQUESTED') = 'GENERAL', 'booking → general';

  -- AC9: broadcast tới người không có token vẫn vào hộp thư
  insert into public.broadcasts (title, body, target_audience, created_by) values ('Bảo trì', 'Tối nay 23h', 'ALL', v_admin)
  returning id into v_b;
  insert into public.broadcast_deliveries (broadcast_id, user_id, status) values (v_b, v_user, 'SKIPPED');
  assert exists (select 1 from public.notifications where user_id = v_user and broadcast_id = v_b
                  and type = 'BROADCAST' and category = 'GENERAL'
                  and data->>'category' = 'SYSTEM_ANNOUNCEMENT'), 'broadcast row';
  -- gửi lại cùng broadcast không nhân đôi
  insert into public.broadcast_deliveries (broadcast_id, user_id, status) values (v_b, v_user, 'FAILED');
  assert (select count(*) from public.notifications where user_id = v_user and broadcast_id = v_b) = 1, 'no duplicate';

  -- record_notification: id cho sẵn; loại tạm thời bị bỏ
  perform public.record_notification(v_ph, 'PAYOUT_PAID', 'Đã chuyển', 'x', '{"type":"PAYOUT_PAID","payoutId":"p"}', null);
  assert exists (select 1 from public.notifications where user_id = v_ph and type = 'PAYOUT_PAID' and category = 'TRANSACTION'), 'payout row';
  assert public.record_notification(v_ph, 'INCOMING_CALL', 't', 'b', '{}', null) is null, 'ephemeral skipped';

  -- mark read chỉ đụng hàng của chính mình
  perform set_config('request.jwt.claims', json_build_object('sub', v_user, 'role', 'authenticated')::text, true);
  v_n := public.mark_notifications_read(null);
  assert v_n >= 1, 'marked';
  assert exists (select 1 from public.notifications where user_id = v_ph and read_at is null), 'other user untouched';

  -- mặc định mọi tuỳ chọn bật (AC15)
  assert public.push_allowed(v_user, 'promotions'), 'default on';
  insert into public.notification_preferences (user_id, promotions) values (v_user, false);
  assert not public.push_allowed(v_user, 'promotions'), 'off';
  raise notice 'test089 OK';
end
$t$;
rollback;
