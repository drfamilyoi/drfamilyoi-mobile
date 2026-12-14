-- Kiểm 188 trên dữ liệu thật, trong một giao dịch rồi huỷ: khối cuối luôn raise để rollback.
-- Chạy sau 188. Kết quả nằm trong thông báo lỗi "TEST188 {...}"; mọi khoá "ok_*" phải là true, và ok_all = true.
do $$
declare
  v_pharm   uuid;
  v_patient uuid;
  v_stranger uuid;
  v_s       timestamptz[];
  v_e       timestamptz[];
  v_req     uuid;  -- REQUESTED: bệnh nhân dời giờ, rồi rút
  v_conf    uuid;  -- CONFIRMED: dược sĩ đề nghị, bệnh nhân đồng ý; sau đó dược sĩ huỷ
  v_race    uuid;  -- CONFIRMED: khung đề nghị bị lấy trước khi đồng ý; từ chối; rút; hết hạn
  v_past    uuid;  -- CONFIRMED đã qua giờ, không ai vào
  v_payment uuid;
  v_proposal uuid;
  v_far     timestamptz := date_trunc('minute', now()) - interval '400 days 7 minutes';
  r         jsonb;
  v_out     jsonb := '{}'::jsonb;
begin
  select p.user_id into v_pharm from public.pharmacist_profiles p
   where (select count(*) from dfoi_consultation.booking_free_slots(p.user_id, now()) f
           where f.starts_at > now() + interval '3 hours') >= 6
   limit 1;
  if v_pharm is null then raise exception 'TEST188 needs a pharmacist with 6 free slots 3h+ ahead'; end if;
  select array_agg(f.starts_at order by f.starts_at), array_agg(f.ends_at order by f.starts_at) into v_s, v_e
    from (select * from dfoi_consultation.booking_free_slots(v_pharm, now()) f
           where f.starts_at > now() + interval '3 hours' order by f.starts_at limit 6) f;
  select u.id into v_patient from public.users u
   where u.deleted_at is null and u.role not in ('PHARMACIST', 'ADMIN') and u.id <> v_pharm limit 1;
  select u.id into v_stranger from public.users u
   where u.deleted_at is null and u.id not in (v_pharm, v_patient) limit 1;

  insert into public.consultation_bookings (patient_id, pharmacist_id, starts_at, ends_at, topic, status, expires_at)
  values (v_patient, v_pharm, v_s[1], v_e[1], 'TEST188 req', 'REQUESTED', now() + interval '1 hour') returning id into v_req;
  insert into public.consultation_bookings (patient_id, pharmacist_id, starts_at, ends_at, topic, status, expires_at)
  values (v_patient, v_pharm, v_s[2], v_e[2], 'TEST188 conf', 'CONFIRMED', now()) returning id into v_conf;
  insert into public.consultation_bookings (patient_id, pharmacist_id, starts_at, ends_at, topic, status, expires_at)
  values (v_patient, v_pharm, v_s[3], v_e[3], 'TEST188 race', 'CONFIRMED', now()) returning id into v_race;
  insert into public.consultation_bookings (patient_id, pharmacist_id, starts_at, ends_at, topic, status, expires_at)
  values (v_patient, v_pharm, v_far, v_far + interval '30 minutes', 'TEST188 past', 'CONFIRMED', v_far - interval '1 hour')
  returning id into v_past;

  -- 1 · D5: bệnh nhân dời yêu cầu chưa trả lời — dời thẳng, hạn mới, báo dược sĩ, khung cũ trống lại.
  r := public.consultation_booking_change('reschedule', v_patient, jsonb_build_object('id', v_req, 'startsAt', v_s[4]));
  v_out := v_out || jsonb_build_object(
    'ok_move', r->>'code' = '0' and (select starts_at from public.consultation_bookings where id = v_req) = v_s[4],
    'ok_move_deadline', (select expires_at <= v_s[4] - interval '1 hour' from public.consultation_bookings where id = v_req),
    'ok_move_push', r #>> '{data,notify,type}' = 'BOOKING_REQUESTED' and r #>> '{data,notify,role}' = 'PHARMACIST',
    'ok_move_frees_old', exists (select 1 from dfoi_consultation.booking_free_slots(v_pharm, now()) f where f.starts_at = v_s[1]));
  r := public.consultation_booking_change('reschedule', v_patient, jsonb_build_object('id', v_req, 'startsAt', v_s[4]));
  v_out := v_out || jsonb_build_object('ok_move_repeat', r->>'code' = '0' and r #> '{data,notify}' is null);

  -- 2 · D3: dược sĩ không huỷ yêu cầu (đó là từ chối); bệnh nhân rút được, bấm lặp vô hại.
  r := public.consultation_booking_change('cancel', v_pharm, jsonb_build_object('id', v_req, 'reason', 'x'));
  v_out := v_out || jsonb_build_object('ok_ph_cancel_requested_refused', r->>'code' = '4105');
  r := public.consultation_booking_change('cancel', v_patient, jsonb_build_object('id', v_req));
  v_out := v_out || jsonb_build_object(
    'ok_withdraw', r->>'code' = '0' and r #>> '{data,booking,status}' = 'CANCELLED'
                   and r #>> '{data,booking,cancelledBy}' = 'PATIENT'
                   and r #>> '{data,notify,type}' = 'BOOKING_CANCELLED' and r #>> '{data,notify,role}' = 'PHARMACIST');
  r := public.consultation_booking_change('cancel', v_patient, jsonb_build_object('id', v_req));
  v_out := v_out || jsonb_build_object('ok_withdraw_repeat', r->>'code' = '0' and r #> '{data,notify}' is null);

  -- 3 · Đề nghị giữ khung; một đề nghị mỗi lịch; không tự trả lời; đồng ý thì dời, khung cũ trống.
  r := public.consultation_booking_change('reschedule', v_pharm, jsonb_build_object('id', v_conf, 'startsAt', v_s[5]));
  v_proposal := (r #>> '{data,booking,proposal,id}')::uuid;
  v_out := v_out || jsonb_build_object(
    'ok_propose', r->>'code' = '0' and r #>> '{data,notify,type}' = 'BOOKING_CHANGE_PROPOSED'
                  and r #>> '{data,notify,role}' = 'PATIENT'
                  and r #>> '{data,booking,proposal,proposedBy}' = 'PHARMACIST',
    'ok_proposal_holds_slot', not exists (select 1 from dfoi_consultation.booking_free_slots(v_pharm, now()) f where f.starts_at = v_s[5]),
    'ok_still_old_time', (select starts_at from public.consultation_bookings where id = v_conf) = v_s[2]);
  -- Checkout đã đọc khung trước khi đề nghị được ghi vẫn phải bị chặn lúc tạo giữ chỗ.
  begin
    insert into public.payments (patient_id, pharmacist_id, purpose, amount, list_price_vnd, tier, multiplier,
                                 gateway, payment_method, status, request)
    values (v_stranger, v_pharm, 'CONSULTATION', 60000, 60000, 1, 1,
            'VNPAY', 'VNPAY', 'PENDING', jsonb_build_object('topic', 'TEST188', 'startsAt', v_s[5]))
    returning id into v_payment;
    insert into public.consultation_slot_holds (payment_id, patient_id, pharmacist_id, starts_at, ends_at, expires_at)
    values (v_payment, v_stranger, v_pharm, v_s[5], v_e[5], now() + interval '5 minutes');
    v_out := v_out || jsonb_build_object('ok_stale_checkout_refused', false);
  exception when exclusion_violation then
    v_out := v_out || jsonb_build_object('ok_stale_checkout_refused', true);
  end;
  r := public.consultation_booking_change('reschedule', v_patient, jsonb_build_object('id', v_conf, 'startsAt', v_s[6]));
  v_out := v_out || jsonb_build_object('ok_second_pending_refused', r->>'code' = '4106');
  r := public.consultation_booking_change('answer', v_pharm, jsonb_build_object('id', v_conf, 'proposalId', v_proposal, 'accept', true));
  v_out := v_out || jsonb_build_object('ok_own_answer_refused', r->>'code' = '4001');
  r := public.consultation_booking_change('answer', v_patient, jsonb_build_object('id', v_conf, 'proposalId', v_proposal, 'accept', true));
  v_out := v_out || jsonb_build_object(
    'ok_accept', r->>'code' = '0' and (select starts_at from public.consultation_bookings where id = v_conf) = v_s[5]
                 and r #>> '{data,booking,status}' = 'CONFIRMED' and r #>> '{data,notify,type}' = 'BOOKING_CHANGE_ACCEPTED',
    'ok_accept_frees_old', exists (select 1 from dfoi_consultation.booking_free_slots(v_pharm, now()) f where f.starts_at = v_s[2]));
  r := public.consultation_booking_change('answer', v_patient, jsonb_build_object('id', v_conf, 'proposalId', v_proposal, 'accept', true));
  v_out := v_out || jsonb_build_object('ok_accept_repeat', r->>'code' = '0' and r #> '{data,notify}' is null);

  -- 4 · Đua: khung đề nghị bị một lịch khác lấy (như checkout trả xong) — 4101, giờ cũ giữ nguyên, đề nghị nhả.
  r := public.consultation_booking_change('reschedule', v_pharm, jsonb_build_object('id', v_race, 'startsAt', v_s[6]));
  v_proposal := (r #>> '{data,booking,proposal,id}')::uuid;
  insert into public.consultation_bookings (patient_id, pharmacist_id, starts_at, ends_at, topic, status, expires_at)
  values (v_stranger, v_pharm, v_s[6], v_e[6], 'TEST188 squat', 'REQUESTED', now() + interval '1 hour');
  r := public.consultation_booking_change('answer', v_patient, jsonb_build_object('id', v_race, 'proposalId', v_proposal, 'accept', true));
  v_out := v_out || jsonb_build_object(
    'ok_race_lost', r->>'code' = '4101' and (select starts_at from public.consultation_bookings where id = v_race) = v_s[3]
                    and not exists (select 1 from public.consultation_booking_proposals where booking_id = v_race and status = 'OPEN'));

  -- 5 · Từ chối giữ giờ cũ; bệnh nhân đề nghị trên lịch đã xác nhận (không dời thẳng); rút; rút lặp.
  r := public.consultation_booking_change('reschedule', v_pharm, jsonb_build_object('id', v_race, 'startsAt', v_s[2]));
  v_proposal := (r #>> '{data,booking,proposal,id}')::uuid;
  r := public.consultation_booking_change('answer', v_patient, jsonb_build_object('id', v_race, 'proposalId', v_proposal, 'accept', false));
  v_out := v_out || jsonb_build_object(
    'ok_decline', r->>'code' = '0' and r #>> '{data,notify,type}' = 'BOOKING_CHANGE_DECLINED'
                  and (select starts_at from public.consultation_bookings where id = v_race) = v_s[3]
                  and exists (select 1 from dfoi_consultation.booking_free_slots(v_pharm, now()) f where f.starts_at = v_s[2]));
  r := public.consultation_booking_change('reschedule', v_patient, jsonb_build_object('id', v_race, 'startsAt', v_s[2]));
  v_proposal := (r #>> '{data,booking,proposal,id}')::uuid;
  v_out := v_out || jsonb_build_object(
    'ok_patient_proposes', r->>'code' = '0' and r #>> '{data,booking,proposal,proposedBy}' = 'PATIENT'
                           and (select starts_at from public.consultation_bookings where id = v_race) = v_s[3]);
  r := public.consultation_booking_change('withdraw', v_patient, jsonb_build_object('id', v_race, 'proposalId', v_proposal));
  v_out := v_out || jsonb_build_object(
    'ok_withdraw_proposal', r->>'code' = '0' and r #> '{data,notify}' is null
                            and not exists (select 1 from public.consultation_booking_proposals where booking_id = v_race and status = 'OPEN'));
  r := public.consultation_booking_change('withdraw', v_patient, jsonb_build_object('id', v_race, 'proposalId', v_proposal));
  v_out := v_out || jsonb_build_object('ok_withdraw_repeat2', r->>'code' = '0');

  -- 6 · Hết hạn: trả lời đề nghị đã quá hạn → 4107, khung trống lại.
  r := public.consultation_booking_change('reschedule', v_pharm, jsonb_build_object('id', v_race, 'startsAt', v_s[2]));
  v_proposal := (r #>> '{data,booking,proposal,id}')::uuid;
  update public.consultation_booking_proposals set expires_at = now() - interval '1 second'
   where booking_id = v_race and status = 'OPEN';
  r := public.consultation_booking_change('answer', v_patient, jsonb_build_object('id', v_race, 'proposalId', v_proposal, 'accept', true));
  v_out := v_out || jsonb_build_object(
    'ok_expired', r->>'code' = '4107'
                  and exists (select 1 from dfoi_consultation.booking_free_slots(v_pharm, now()) f where f.starts_at = v_s[2]));

  -- 7 · Dược sĩ huỷ lịch đã xác nhận: phải có lý do; huỷ đóng luôn đề nghị đang mở (trigger).
  r := public.consultation_booking_change('reschedule', v_patient, jsonb_build_object('id', v_conf, 'startsAt', v_s[2]));
  r := public.consultation_booking_change('cancel', v_pharm, jsonb_build_object('id', v_conf));
  v_out := v_out || jsonb_build_object('ok_reason_required', r->>'code' = '4001');
  r := public.consultation_booking_change('cancel', v_pharm, jsonb_build_object('id', v_conf, 'reason', ' Ốm '));
  v_out := v_out || jsonb_build_object(
    'ok_ph_cancel', r->>'code' = '0' and r #>> '{data,booking,cancelledBy}' = 'PHARMACIST'
                    and r #>> '{data,notify,role}' = 'PATIENT' and r #>> '{data,notify,reason}' = 'Ốm'
                    and r #>> '{data,booking,rejectReason}' = 'Ốm',
    'ok_proposal_superseded', exists (select 1 from public.consultation_booking_proposals
                                       where booking_id = v_conf and status = 'SUPERSEDED'));

  -- 8 · Quá giờ: không huỷ, không đổi; bỏ lỡ hiện ở tab "Đã đóng" của dược sĩ.
  r := public.consultation_booking_change('cancel', v_patient, jsonb_build_object('id', v_past));
  v_out := v_out || jsonb_build_object('ok_past_cancel_refused', r->>'code' = '4105');
  r := public.consultation_booking_change('reschedule', v_patient, jsonb_build_object('id', v_past, 'startsAt', v_s[2]));
  v_out := v_out || jsonb_build_object(
    'ok_past_move_refused', r->>'code' = '4105',
    'ok_missed', (r #>> '{data,booking,missed}')::boolean and (r #>> '{data,booking,closed}')::boolean,
    'ok_closed_page', exists (select 1 from jsonb_array_elements(
        public.consultation_closed_booking_page(v_pharm, 'createdAt', null, 50) #> '{data,items}') i
        where i->>'id' = v_past::text));

  -- 9 · Người ngoài không thấy lịch; DTO đọc được lượt đã giữ của một lịch thật.
  r := public.consultation_booking_change('cancel', v_stranger, jsonb_build_object('id', v_past));
  v_out := v_out || jsonb_build_object(
    'ok_stranger', r->>'code' = '4005',
    'ok_credit', (select dfoi_consultation.booking_dto(b, b.patient_id, now()) ->> 'credit' from public.consultation_bookings b
                   where exists (select 1 from public.call_quota_ledger l where l.booking_id = b.id) limit 1)
                 in ('HELD', 'RETURNED', 'USED'));

  v_out := v_out || jsonb_build_object('ok_all',
    not exists (select 1 from jsonb_each(v_out) e where e.key like 'ok\_%' and e.value <> 'true'::jsonb));
  raise exception 'TEST188 %', v_out;
end $$;
