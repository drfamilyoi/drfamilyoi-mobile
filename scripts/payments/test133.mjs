// Kiểm 133 trên PGlite: chuỗi của test132 + 132, rồi 133 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test133.mjs
import { db, mig, svc, asUser, pg, pg1, fails, section, check, seedUser, seedPharmacist, done } from './harness.mjs';
import assert from 'node:assert/strict';

// ---- Prelude: copy test132.mjs from "await db.exec(mig('082_consultation_payments.sql'));"
// ---- through "await db.exec(mig('130_paid_quick_match.sql'));" here, unchanged.
await db.exec(mig('082_consultation_payments.sql'));
await db.exec(mig('083_pharmacist_payouts.sql'));
await db.exec(mig('084_consultation_history.sql'));
await db.exec(mig('096_subscription_plans.sql'));
const m097 = mig('097_call_log.sql');
await db.exec(`alter table public.call_records add column if not exists ended_by uuid;`);
await db.exec(m097.slice(m097.indexOf('create or replace function private.call_outcome'),
                         m097.indexOf('create or replace function public.consultation_calls')));
await db.exec(`create or replace function private.user_push_tokens(p_user uuid) returns jsonb language sql stable as $$
  select coalesce(jsonb_agg(u.fcm_token), '[]'::jsonb) from public.users u where u.id = p_user and u.fcm_token is not null $$;`);
await db.exec(mig('098_call_quota_ledger.sql'));
await db.exec(mig('099_plan_call_rules.sql'));
await db.exec(mig('102_ai_chat_quota.sql'));
await db.exec(mig('103_plan_quick_match.sql'));
await db.exec(mig('104_family_feature_switches.sql'));
await db.exec(`alter table public.pharmacist_applications
  add column if not exists proposed_fee_vnd integer, add column if not exists rejection_reason text,
  add column if not exists reviewed_by uuid, add column if not exists reviewed_at timestamptz;
  alter table public.pharmacist_applications drop constraint if exists pharmacist_applications_status_check;
  alter table public.pharmacist_applications add constraint pharmacist_applications_status_check
    check (status in ('PENDING','APPROVED','REJECTED','CHANGES_REQUESTED'));`);
await db.exec(mig('106_free_calls_fixed_price.sql'));
await db.exec(`create schema if not exists storage;
  create table storage.buckets (id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
  create table storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text, name text);
  alter table storage.objects enable row level security;
  create function storage.foldername(name text) returns text[] language sql immutable as
    $$ select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1) - 1] $$;
  grant usage on schema storage to authenticated;
  grant select on storage.objects to authenticated;`);
const m085 = mig('085_consultation_attachments.sql');
await db.exec(m085.slice(0, m085.indexOf('-- ---- Chat: tin ATTACHMENT')) + '\ncommit;');
await db.exec(mig('110_quota_rules_and_plan_request_note.sql'));
await db.exec(mig('112_plan_wait_keepalive_one_session.sql'));
await db.exec(mig('113_pharmacist_multiple_sessions.sql'));
await db.exec(mig('130_paid_quick_match.sql'));

await db.exec(`set check_function_bodies = off;
  alter table public.pharmacist_profiles add column if not exists consultation_fee_vnd integer not null default 50000;
  alter table public.commercial_drugs add column if not exists is_active boolean;
  alter table public.medication_plans add column if not exists instructions text,
    add column if not exists stock_quantity numeric, add column if not exists start_date date,
    add column if not exists end_date date, add column if not exists schedule_mode text;`);
await db.exec(mig('132_free_consultation.sql'));
for (const run of [1, 2]) {
  try { await db.exec(mig('133_orders.sql')); }
  catch (e) { console.log(`133 lần chạy ${run} lỗi: ${e.message}`); process.exit(1); }
}
console.log('133 chạy hai lần: ok');

const rpc = (sql, params) => svc(`select ${sql} as r`, params).then(r => r.r);
const order = id => pg1(`select * from orders where id = $1`, [id]);
const tokens = r => r.pushes.flatMap(p => p.tokens);

const P = await seedUser('Chủ nhóm', 'PATIENT', 'tok-p');
await pg(`update users set address = '12 Lê Lợi, Q.1' where id = $1`, [P]);
const M = await seedUser('Mẹ', 'PATIENT', 'tok-m');
await pg(`insert into family_relationships (caregiver_id, patient_id, relationship) values ($1, $2, 'Mẹ')`, [P, M]);
const STRANGER = await seedUser('Người lạ');
const A = await seedPharmacist({ name: 'NT An', onDuty: true, token: 'tok-a' });
const B = await seedPharmacist({ name: 'NT Bình', onDuty: true, token: 'tok-b' });
const C = await seedPharmacist({ name: 'NT Cúc', onDuty: false, token: 'tok-c' });
await pg(`update users set rating_avg = 4.9 where id = $1`, [A]);
await pg(`update users set rating_avg = 4.1 where id = $1`, [B]);
const [para, vitc] = (await pg(`insert into commercial_drugs (ten_thuoc, is_active) values ('Paracetamol 500mg', true),
  ('Vitamin C 500mg', true) returning id`)).map(r => r.id);
// Hôm qua P tư vấn với B (đầu hàng đợi), và đang có một phiên ACTIVE với A lúc đặt đơn.
await pg(`insert into consultation_sessions (patient_id, pharmacist_id, status, accepted_at, ended_at)
  values ($1, $2, 'COMPLETED', now() - interval '1 day', now() - interval '1 day')`, [P, B]);
const live = (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, status, accepted_at)
  values ($1, $2, 'ACTIVE', now() - interval '2 days') returning id`, [P, A])).id; // nhận trước phiên với B: B mới là "gần nhất"
const items = [{ drugId: para, quantity: 2 }, { drugId: vitc, quantity: 1 }];
const create = (actor, args) => rpc(`public.order_create($1, $2::jsonb)`, [actor, JSON.stringify(args)]);

section('455/463: tạo đơn và đầu hàng đợi');
await check('mua hộ người không phải thành viên → forbidden', async () => {
  await fails(create(P, { forMemberId: STRANGER, deliveryMethod: 'DELIVERY', items }), /not your family member/);
});
await check('trùng thuốc → invalid', async () => {
  await fails(create(P, { deliveryMethod: 'PICKUP', items: [items[0], items[0]] }), /distinct drugs/);
});
let o1;
await check('AC1: đơn đi tới nhà thuốc của dược sĩ tư vấn gần nhất (B), mở chat đơn dù P đang có phiên khác', async () => {
  const r = await create(P, { forMemberId: M, deliveryMethod: 'DELIVERY', items });
  o1 = r.id;
  assert.equal(r.status, 'PENDING');
  assert.equal(r.pharmacistId, B);
  assert.equal(r.deliveryAddress, '12 Lê Lợi, Q.1');
  assert.match(r.code, /^DH\d{6}$/);
  assert.deepEqual(tokens(r), ['tok-b']);
  assert.equal(r.pushes[0].type, 'ORDER_NEW');
  const s = await pg1(`select status, free, order_id, pharmacist_id from consultation_sessions where id = $1`, [r.sessionId]);
  assert.deepEqual([s.status, s.free, s.order_id, s.pharmacist_id], ['ACTIVE', true, o1, B]);
  assert.equal((await pg1(`select status from consultation_sessions where id = $1`, [live])).status, 'ACTIVE');
  assert.equal(r.history.length, 1);
});

section('463: tự chuyển sau N phút');
await check('AC2: B không nhận trong 5 phút → sang A; lịch sử B "TIMEOUT"', async () => {
  await pg(`update orders set routed_at = now() - interval '6 minutes' where id = $1`, [o1]);
  const r = await rpc(`public.claim_order_timeouts(now())`);
  assert.equal(r.forwarded, 1);
  assert.deepEqual(tokens(r), ['tok-a']);
  const o = await order(o1);
  assert.equal(o.pharmacist_id, A);
  const h = await pg(`select pharmacist_id, outcome from order_pharmacy_history where order_id = $1 order by routed_at`, [o1]);
  assert.deepEqual(h.map(x => [x.pharmacist_id, x.outcome]), [[B, 'TIMEOUT'], [A, null]]);
  const old = await pg1(`select count(*) n from consultation_sessions where order_id = $1 and status = 'ACTIVE'`, [o1]);
  assert.equal(Number(old.n), 1); // chat cũ với B đã đóng, chỉ còn chat với A
});

section('457 (phía máy chủ): nhận, lên đơn');
await check('B (không còn giữ đơn) bấm Nhận → forbidden', async () => {
  await fails(rpc(`public.order_accept($1, $2)`, [B, o1]), /not your order/);
});
await check('A nhận → ACCEPTED, bệnh nhân được báo', async () => {
  const r = await rpc(`public.order_accept($1, $2)`, [A, o1]);
  assert.equal(r.status, 'ACCEPTED');
  assert.deepEqual(tokens(r), ['tok-p']);
});
await check('lên đơn thiếu giá một dòng → invalid', async () => {
  const its = await pg(`select id from order_items where order_id = $1 order by drug_name`, [o1]);
  await fails(rpc(`public.order_price($1, $2, $3::jsonb)`, [A, o1, JSON.stringify({ items: [{ id: its[0].id, unitPriceVnd: 50000 }, { id: its[1].id }], deliveryFeeVnd: 10000 })]), /needs a price/);
});
await check('lên đơn: 2 × 50.000 + 1 × 90.000 + phí 10.000 = 200.000 → AWAITING_PAYMENT', async () => {
  const its = await pg(`select id, drug_name from order_items where order_id = $1 order by drug_name`, [o1]);
  // drug_name: 'Paracetamol 500mg' < 'Vitamin C 500mg'
  const r = await rpc(`public.order_price($1, $2, $3::jsonb)`, [A, o1, JSON.stringify({
    items: [{ id: its[0].id, unitPriceVnd: 50000 }, { id: its[1].id, unitPriceVnd: 90000 }], deliveryFeeVnd: 10000 })]);
  assert.deepEqual([r.status, r.subtotalVnd, r.totalVnd], ['AWAITING_PAYMENT', 190000, 200000]);
  assert.match(r.pushes[0].body, /200\.000₫/);
});

section('458: thanh toán, 5%, chi trả từng đơn');
await pg(`insert into payout_accounts (user_id, bank_name, bank_bin, account_number, account_holder_name, status, verified_at)
  values ($1, 'Vietcombank', '970436', '0123456789', 'NGUYEN A', 'VERIFIED', now())`, [A]);
let pay1, pay2;
await check('người khác không mở được thanh toán', async () => {
  await fails(rpc(`public.create_order_payment($1, $2, 'VNPAY')`, [STRANGER, o1]), /not your order/);
});
await check('mở hai trang thanh toán (hai máy) → hai dòng PENDING 200.000₫', async () => {
  pay1 = await rpc(`public.create_order_payment($1, $2, 'VNPAY')`, [P, o1]);
  pay2 = await rpc(`public.create_order_payment($1, $2, 'PAYOS')`, [P, o1]);
  assert.equal(pay1.amount, 200000);
  const p = await pg1(`select purpose, status, order_id from payments where id = $1`, [pay1.paymentId]);
  assert.deepEqual([p.purpose, p.status, p.order_id], ['ORDER', 'PENDING', o1]);
});
await check('AC1/AC2: trả → SHIPPING, hoa hồng 10.000₫, chi trả 190.000₫ vào TK của A', async () => {
  const r = await rpc(`public.confirm_payment($1, 200000, 'txn-1')`, [pay1.reference]);
  assert.deepEqual([r.outcome, r.purpose, r.orderId], ['CONFIRMED', 'ORDER', o1]);
  assert.deepEqual(r.pharmacistTokens, ['tok-a']);
  assert.equal((await order(o1)).status, 'SHIPPING');
  const x = await pg1(`select gross_vnd, commission_vnd, net_vnd, status, account_last4 from order_payouts where order_id = $1`, [o1]);
  assert.deepEqual([x.gross_vnd, x.commission_vnd, x.net_vnd, x.status, x.account_last4].map(String),
    ['200000', '10000', '190000', 'PAID', '6789']);
});
await check('AC3: callback lặp → ALREADY_CONFIRMED, vẫn một chi trả', async () => {
  const r = await rpc(`public.confirm_payment($1, 200000, 'txn-1')`, [pay1.reference]);
  assert.equal(r.outcome, 'ALREADY_CONFIRMED');
  assert.equal(Number((await pg1(`select count(*) n from order_payouts where order_id = $1`, [o1])).n), 1);
});
await check('trang thứ hai trả muộn → hoàn tiền LATE_PAYMENT, không chi trả thêm', async () => {
  const r = await rpc(`public.confirm_payment($1, 200000, 'txn-2')`, [pay2.reference]);
  assert.equal(r.refundReason, 'LATE_PAYMENT');
  assert.equal((await pg1(`select status from payments where id = $1`, [pay2.paymentId])).status, 'REFUND_PENDING');
  assert.equal(Number((await pg1(`select count(*) n from order_payouts where order_id = $1`, [o1])).n), 1);
});
await check('AC4: tiền đơn không vào bảng lương', async () => {
  assert.equal(Number((await pg1(`select count(*) n from pharmacist_earnings where pharmacist_id = $1`, [A])).n), 0);
});
await check('thanh toán gói vẫn đi đường cũ (dispatcher)', async () => {
  await fails(rpc(`public.confirm_payment('DFOI999999999', 1, 'x')`), /payment not found/);
});

section('459: không huỷ sau khi trả, khiếu nại có order_id, đã nhận hàng');
await check('AC3: huỷ đơn đã trả → conflict', async () => {
  await fails(rpc(`public.order_cancel($1, $2, null)`, [P, o1]), /paid order cannot be cancelled/);
});
await check('AC3: khiếu nại từ chat của đơn → reports.order_id', async () => {
  const s = (await order(o1)).session_id;
  await svc(`select public.submit_report(p_actor => $1, p_topic => 'PAYMENT', p_reason => $2, p_session => $3,
    p_message_ids => null) as r`, [P, 'Thuốc giao tới bị vỡ hộp, cần được đổi lại', s]);
  assert.equal((await pg1(`select order_id from reports where session_id = $1`, [s])).order_id, o1);
});
await check('AC2: Đã nhận hàng → DELIVERED, thuốc vào danh sách của Mẹ, chat đóng', async () => {
  const r = await rpc(`public.order_received($1, $2)`, [P, o1]);
  assert.equal(r.status, 'DELIVERED');
  assert.equal(r.addedPlans, 2);
  assert.deepEqual(tokens(r), ['tok-a']);
  const plans = await pg(`select custom_medicine_name, stock_quantity, end_date::text, dosage from medication_plans
    where patient_id = $1 order by custom_medicine_name`, [M]);
  assert.deepEqual(plans.map(x => [x.custom_medicine_name, Number(x.stock_quantity), x.end_date, x.dosage]),
    [['Paracetamol 500mg', 2, '9999-12-31', '1'], ['Vitamin C 500mg', 1, '9999-12-31', '1']]);
  assert.equal((await pg1(`select status from consultation_sessions where id = $1`, [(await order(o1)).session_id])).status, 'COMPLETED');
});

section('463: từ chối, chuyển, hết hàng đợi; 459 AC1: huỷ trước khi trả');
let o2;
await check('B từ chối kèm lý do → CANNOT_FULFIL, vẫn giữ B và chat', async () => {
  o2 = (await create(P, { deliveryMethod: 'PICKUP', items: [items[0]] })).id;
  assert.equal((await order(o2)).pharmacist_id, B);
  await fails(rpc(`public.order_refuse($1, $2, '')`, [B, o2]), /reason required/);
  const r = await rpc(`public.order_refuse($1, $2, 'Hết Paracetamol')`, [B, o2]);
  assert.deepEqual([r.status, r.pharmacistId, r.cancelReason], ['CANNOT_FULFIL', B, 'Hết Paracetamol']);
  assert.deepEqual(tokens(r), ['tok-p']);
});
await check('chuyển nhà thuốc khác → A', async () => {
  const r = await rpc(`public.order_transfer($1, $2)`, [P, o2]);
  assert.deepEqual([r.status, r.pharmacistId], ['PENDING', A]);
});
await check('AC3: A quá giờ, C ngoài ca, B đã từ chối → "Chưa có nhà thuốc nhận", báo bệnh nhân', async () => {
  await pg(`update orders set routed_at = now() - interval '6 minutes' where id = $1`, [o2]);
  const r = await rpc(`public.claim_order_timeouts(now())`);
  assert.deepEqual(tokens(r), ['tok-p']);
  assert.equal(r.pushes[0].type, 'ORDER_UNASSIGNED');
  const o = await order(o2);
  assert.deepEqual([o.status, o.pharmacist_id, o.cancel_reason], ['CANNOT_FULFIL', null, 'NO_PHARMACY']);
});
await check('459 AC1: bệnh nhân huỷ → CANCELLED', async () => {
  const r = await rpc(`public.order_cancel($1, $2, null)`, [P, o2]);
  assert.equal(r.status, 'CANCELLED');
});
await check('457 AC3: dược sĩ huỷ không lý do → invalid', async () => {
  const o3 = (await create(P, { deliveryMethod: 'PICKUP', items: [items[1]] })).id;
  await fails(rpc(`public.order_cancel($1, $2, null)`, [B, o3]), /reason required/);
  const r = await rpc(`public.order_cancel($1, $2, 'Nhà thuốc nghỉ chiều nay')`, [B, o3]);
  assert.deepEqual(tokens(r), ['tok-p']);
});

section('RLS: ai đọc được đơn');
await check('chủ đơn thấy 3 đơn, người lạ 0, B thấy đơn đã từng qua mình, C không thấy', async () => {
  assert.equal((await asUser(P, `select id from orders`)).length, 3);
  assert.equal((await asUser(STRANGER, `select id from orders`)).length, 0);
  assert.ok((await asUser(B, `select id from orders`)).some(x => x.id === o1));
  assert.equal((await asUser(C, `select id from orders`)).length, 0);
  assert.equal((await asUser(P, `select id from order_items where order_id = '${o1}'`)).length, 2);
  assert.equal((await asUser(A, `select id from order_payouts`)).length, 1);
  assert.equal((await asUser(B, `select id from order_payouts`)).length, 0);
});
await check('order_list: bệnh nhân / dược sĩ', async () => {
  assert.equal((await rpc(`public.order_list($1, 'USER', null)`, [P])).items.length, 3);
  assert.equal((await rpc(`public.order_list($1, 'PHARMACIST', 'DELIVERED')`, [A])).items.length, 1);
});

done();
