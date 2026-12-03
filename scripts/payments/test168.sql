-- Kiểm 168 (DFOI-492) trên dữ liệu thật, trong một giao dịch rồi huỷ: khối cuối luôn raise để rollback.
-- Chạy: dán cả file (sau khi đã chạy 168, hoặc dán 168 + file này cùng một lần để thử trước khi chạy thật).
-- Kết quả nằm trong thông báo lỗi "TEST168 {...}"; mọi khoá "ok_*" phải là true.
do $$
declare
  v_patient uuid;
  a uuid; b uuid; c uuid; d uuid;   -- a, b: miễn phí; c, d: 50.000₫
  v_order uuid[];
  v_quote jsonb;
  v_req jsonb;
  v_id uuid;
  r public.plan_call_requests%rowtype;
  v_push jsonb;
  v_out jsonb := '{}'::jsonb;
begin
  select u.id into v_patient from public.users u
   where u.role in ('USER','PATIENT','HOST','MEMBER') and u.deleted_at is null
     and not exists (select 1 from public.plan_call_requests x where x.patient_id = u.id and x.status = 'OPEN')
     and not exists (select 1 from public.consultation_sessions s where s.patient_id = u.id and s.status = 'ACTIVE')
   limit 1;
  select array_agg(user_id order by user_id) into v_order from (
    select p.user_id from public.pharmacist_profiles p
     where private.plan_pharmacist_ok(p.user_id, false) and p.user_id <> v_patient
     order by p.user_id limit 4) x;
  a := v_order[1]; b := v_order[2]; c := v_order[3]; d := v_order[4];

  -- Sân chơi: chỉ a..d trực; a, b 0₫ (b điểm cao hơn), c, d 50.000₫ (c điểm cao hơn). Không ai có phiên gần đây.
  update public.pharmacist_profiles set on_duty = false where on_duty and user_id <> all(v_order);
  update public.pharmacist_profiles set on_duty = true, accepts_free_sessions = false where user_id = any(v_order);
  update public.pharmacist_profiles set consultation_fee_vnd = 0 where user_id in (a, b);
  update public.pharmacist_profiles set consultation_fee_vnd = 50000 where user_id in (c, d);
  update public.users set rating_avg = 4.0, rating_count = 10 where id = a;
  update public.users set rating_avg = 4.9, rating_count = 10 where id = b;
  update public.users set rating_avg = 4.8, rating_count = 10 where id = c;
  update public.users set rating_avg = 3.0, rating_count = 10 where id = d;

  -- 1. Thứ tự: miễn phí → giá → điểm.
  select array_agg(pharmacist_id) into v_order from private.quick_candidates(v_patient, null, null, null);
  v_out := v_out || jsonb_build_object('ok_order', v_order = array[b, a, c, d]);
  v_quote := public.consultation_price_quote(v_patient, null);
  v_out := v_out || jsonb_build_object('ok_quote', (v_quote #>> '{data,pharmacistId}')::uuid = b
                                                    and (v_quote #>> '{data,feeVnd}')::int = 0);

  -- 2. Yêu cầu nhanh miễn phí tới b; b từ chối → chuyển sang a (miễn phí), không đóng.
  v_req := public.quoted_plan_call_create(v_patient, b, (v_quote #>> '{data,priceVersion}')::bigint, false,
                                          'Kiểm 168', null, '{}'::uuid[], true);
  v_id := (v_req ->> 'id')::uuid;
  v_out := v_out || jsonb_build_object('ok_created_quick', (v_req ->> 'quick')::boolean and (v_req ->> 'free')::boolean);
  v_out := v_out || jsonb_build_object('ok_no_push_before_move', not (public.claim_quick_offer_push(v_id) ? 'requestId'));
  perform public.plan_call_reject(b, v_id);
  select * into r from public.plan_call_requests where id = v_id;
  v_out := v_out || jsonb_build_object('ok_reject_moves', r.status = 'OPEN' and r.pharmacist_id = a and r.handoffs = 1);
  v_push := public.claim_quick_offer_push(v_id);
  v_out := v_out || jsonb_build_object('ok_push_once', v_push ? 'requestId'
                                         and not (public.claim_quick_offer_push(v_id) ? 'requestId'));

  -- 3. "Gửi lại" yêu cầu nhanh khi nó đã chuyển người: trả đúng yêu cầu đó, không 409.
  v_req := public.quoted_plan_call_create(v_patient, b, (v_quote #>> '{data,priceVersion}')::bigint, false,
                                          'Kiểm 168', null, '{}'::uuid[], true);
  v_out := v_out || jsonb_build_object('ok_resend_existing', (v_req ->> 'id')::uuid = v_id and (v_req ->> 'existing')::boolean);

  -- 4. a để quá 60 giây → không còn ai miễn phí → EXPIRED / NO_PHARMACIST (không lên giá).
  update public.plan_call_requests set offered_at = now() - interval '61 seconds' where id = v_id;
  v_req := public.plan_call_detail(v_patient, v_id);
  select * into r from public.plan_call_requests where id = v_id;
  v_out := v_out || jsonb_build_object('ok_timeout_no_upsell', r.status = 'EXPIRED' and r.close_reason = 'NO_PHARMACIST'
                                         and v_req ->> 'status' = 'EXPIRED');

  -- 5. Bấm lại: a, b vừa bỏ qua bệnh nhân này nên xếp cuối → báo giá c (50.000₫), bệnh nhân thấy giá mới.
  v_quote := public.consultation_price_quote(v_patient, null);
  v_out := v_out || jsonb_build_object('ok_requote_next', (v_quote #>> '{data,pharmacistId}')::uuid = c
                                         and (v_quote #>> '{data,feeVnd}')::int = 50000);

  -- 6. Trả tiền 50.000₫: chỉ người giá ≤ 50.000₫, gần số đã trả trước (c, d rồi mới tới 0₫).
  select array_agg(pharmacist_id) into v_order from private.quick_candidates(v_patient, null, 50000, null);
  v_out := v_out || jsonb_build_object('ok_paid_order', v_order[1] = c and v_order[2] = d);
  select array_agg(pharmacist_id) into v_order from private.quick_candidates(v_patient, null, 20000, null);
  v_out := v_out || jsonb_build_object('ok_paid_cap', not (c = any(v_order)) and not (d = any(v_order)));

  -- 7. Cùng giá, cùng điểm: người rảnh lâu hơn trước.
  update public.users set rating_avg = 4.8, rating_count = 10 where id = d;
  insert into public.consultation_sessions (patient_id, pharmacist_id, status, created_at, topic)
  values (v_patient, c, 'COMPLETED', now() - interval '1 minute', 'Kiểm 168');
  select array_agg(pharmacist_id) into v_order from private.quick_candidates(gen_random_uuid(), 'X', 50000, null);
  v_out := v_out || jsonb_build_object('ok_idle_first', v_order[1] = d);

  -- 8. Yêu cầu gửi thẳng (không nhanh): từ chối vẫn đóng như cũ.
  v_quote := public.consultation_price_quote(v_patient, b);
  v_req := public.quoted_plan_call_create(v_patient, b, (v_quote #>> '{data,priceVersion}')::bigint, false,
                                          'Kiểm 168 thẳng', null, '{}'::uuid[], false);
  v_id := (v_req ->> 'id')::uuid;
  perform public.plan_call_reject(b, v_id);
  select * into r from public.plan_call_requests where id = v_id;
  v_out := v_out || jsonb_build_object('ok_direct_unchanged', r.status = 'CANCELLED' and r.close_reason = 'REJECTED'
                                         and not r.quick);

  raise exception 'TEST168 %', v_out;
end $$;
