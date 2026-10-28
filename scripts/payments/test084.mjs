// Kiểm 084 trên PGlite: nền chung (harness.mjs) + 082 + 083, rồi 084 HAI lần. Dữ liệu đi đúng đường thật:
// thanh toán PAID gắn phiên, rồi đổi trạng thái phiên để trigger của 082 chốt / hoàn.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test084.mjs
import { db, mig, rows, svc, asUser, pg, pg1, fails, section, check, seedUser, seedPharmacist, done } from './harness.mjs';
import assert from 'node:assert/strict';

await db.exec(mig('082_consultation_payments.sql'));
await db.exec(mig('083_pharmacist_payouts.sql'));
for (const run of [1, 2]) {
  try { await db.exec(mig('084_consultation_history.sql')); }
  catch (e) { console.log(`084 lần chạy ${run} lỗi: ${e.message}`); process.exit(1); }
}
console.log('084 chạy hai lần: ok');

const ADMIN = await seedUser('Admin', 'ADMIN');
const P = await seedUser('Bệnh nhân P'), Q = await seedUser('Chủ nhóm Q');
const D = await seedPharmacist({ name: 'DS D', years: 6 });        // hạng 3, ×2, 60.000₫
const OTHER = await seedPharmacist({ name: 'DS khác', years: 0 });
await pg(`insert into family_relationships (caregiver_id, patient_id, relationship) values ($1, $2, 'Con')`, [Q, P]);

// Một thanh toán đã trả 60.000₫ lúc [day] tháng 10, gắn một phiên [status].
async function paid(patient, day, status) {
  const at = `2026-10-${day}T03:00:00Z`;
  const s = (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, topic, status, accepted_at)
    values ($1, $2, 'Huyết áp', $3, $4::timestamptz) returning id`, [patient, D, status, at])).id;
  const pay = (await pg1(`insert into payments (patient_id, pharmacist_id, session_id, purpose, amount, list_price_vnd, tier,
      multiplier, gateway, payment_method, gateway_txn_id, status, request, paid_at)
    values ($1, $2, $3, 'CONSULTATION', 60000, 60000, 3, 2.0, 'VNPAY', 'VNPAY', 'VNP-' || $5, 'PAID', '{"topic":"Huyết áp"}',
      $4::timestamptz) returning id`, [patient, D, s, at, day])).id;
  return { s, pay, at };
}
const endSession = (s, at) => pg(`update consultation_sessions set status = 'COMPLETED',
  ended_at = $2::timestamptz + interval '20 minutes' where id = $1`, [s, at]);

// P: 5 thanh toán tháng 10 + 1 bỏ dở; Q: 1 của chính mình.
const s1 = await paid(P, '10', 'ACTIVE'); await endSession(s1.s, s1.at);                        // SETTLED
const s2 = await paid(P, '11', 'PENDING'); await pg(`update consultation_sessions set status = 'EXPIRED' where id = $1`, [s2.s]);
await svc(`select complete_refund($1, 'SBRF-2')`, [s2.pay]);                                       // REFUNDED (EXPIRED)
const s3 = await paid(P, '12', 'PENDING'); await pg(`update consultation_sessions set status = 'REJECTED' where id = $1`, [s3.s]);
const s4 = await paid(P, '13', 'ACTIVE'); await endSession(s4.s, s4.at);                         // rồi khiếu nại
const rep = (await pg1(`insert into reports (reporter_id, session_id, reason, topic)
  values ($1, $2, 'Dược sĩ tư vấn sai thuốc cho tôi', 'CONSULTATION') returning id`, [P, s4.s])).id;
await svc(`select admin_resolve_report_with_refund($1, $2, 'Đã hoàn tiền')`, [ADMIN, rep]);
await svc(`select complete_refund($1, 'SBRF-4')`, [s4.pay]);                                       // REFUNDED (COMPLAINT)
const s5 = await paid(P, '14', 'ACTIVE');                                                        // HELD
await pg(`insert into payments (patient_id, pharmacist_id, purpose, amount, list_price_vnd, tier, multiplier, gateway,
  payment_method, status, request) values ($1, $2, 'CONSULTATION', 60000, 60000, 3, 2.0, 'VNPAY', 'VNPAY', 'CANCELLED', '{}')`, [P, D]);
const q1 = await paid(Q, '15', 'ACTIVE'); await endSession(q1.s, q1.at);
// s1 đã được trả trong một kỳ.
const po = (await pg1(`insert into pharmacist_payouts (pharmacist_id, period, gross_vnd, commission_rate, commission_vnd, net_vnd,
  status, gateway_ref, bank_snapshot, paid_at) values ($1, '2026-10-01', 60000, 0.3, 18000, 42000, 'PAID', 'SBPO-x', '{}', now())
  returning id`, [D])).id;
await pg(`update pharmacist_earnings set payout_id = $1 where payment_id = $2 and kind = 'CONSULTATION'`, [po, s1.pay]);

const hist = async (uid, role, filter = 'ALL', month = null, before = null, limit = 20) =>
  (await asUser(uid, `select consultation_history($1, $2, $3::date, $4::timestamptz, $5) j`,
    [role, filter, month, before, limit]))[0].j;
const item = async (uid, payment) => (await asUser(uid, `select consultation_history_item($1) j`, [payment]))[0].j;
const totals = async (uid, role, month) =>
  (await asUser(uid, `select consultation_history_totals($1, $2::date) j`, [role, month]))[0].j;

section('bệnh nhân');
await check('1. năm phiên đã trả, mới nhất trước; phiên bỏ dở không có; trạng thái tiền đúng', async () => {
  const h = await hist(P, 'PATIENT');
  assert.deepEqual(h.items.map(i => i.paymentId), [s5.pay, s4.pay, s3.pay, s2.pay, s1.pay]);
  assert.deepEqual(h.items.map(i => i.moneyStatus), ['HELD', 'REFUNDED_COMPLAINT', 'REFUNDING', 'REFUNDED', 'SETTLED']);
  assert.equal(h.items[4].counterpart.name, 'DS D');
  assert.equal(h.items[4].feeVnd, 60000);
  assert.equal(h.items[4].durationSeconds, 1200);
  assert.ok(h.items[4].invoiceReference.startsWith('HD'));
  assert.equal(h.nextBefore, null);
});
await check('2. lọc: Hoàn tiền 3, Hoàn thành 1', async () => {
  assert.equal((await hist(P, 'PATIENT', 'REFUNDED')).items.length, 3);
  assert.deepEqual((await hist(P, 'PATIENT', 'COMPLETED')).items.map(i => i.paymentId), [s1.pay]);
  await fails(hist(P, 'PATIENT', 'NOPE'), 'invalid: filter');
  await fails(hist(P, 'ADMIN'), 'invalid: role');
});
await check('3. hoàn theo khiếu nại mang mã KN; biên nhận có bảng tính', async () => {
  const it = await item(P, s4.pay);
  assert.match(it.complaintReference, /^KN\d+/);
  assert.equal(it.role, 'PATIENT');
  assert.deepEqual([it.breakdown.baseFeeVnd, it.breakdown.feeVnd, it.breakdown.finalPaidVnd], [30000, 60000, 0]);
  assert.equal(it.breakdown.refund.reason, 'COMPLAINT');
  assert.equal(it.breakdown.refund.done, true);
  assert.equal(it.breakdown.paid.gatewayRef, 'VNP-13');
  assert.equal(it.breakdown.commissionVnd, undefined); // bản của bệnh nhân không có phí nền tảng
  assert.equal(it.canRate, false);
  const settled = await item(P, s1.pay);
  assert.equal(settled.canRate, true);
  assert.equal(settled.breakdown.finalPaidVnd, 60000);
  assert.equal(settled.invoice.details.feeVnd, 60000);
});
await check('4. tổng tháng = tổng các thẻ', async () => {
  const t = await totals(P, 'PATIENT', '2026-10-01');
  const items = (await hist(P, 'PATIENT', 'ALL', '2026-10-01')).items;
  const sum = (ss) => items.filter(i => ss.includes(i.moneyStatus)).reduce((a, i) => a + i.feeVnd, 0);
  assert.deepEqual([t.spentVnd, t.refundedVnd], [120000, 180000]);
  assert.deepEqual([t.spentVnd, t.refundedVnd], [sum(['HELD', 'SETTLED']), sum(['REFUNDING', 'REFUNDED', 'REFUNDED_COMPLAINT'])]);
  assert.equal((await hist(P, 'PATIENT', 'ALL', '2026-09-01')).items.length, 0);
});
await check('5. người nhà không thấy gì của P (AC6)', async () => {
  assert.deepEqual((await hist(Q, 'PATIENT')).items.map(i => i.paymentId), [q1.pay]);
  assert.equal(await item(Q, s1.pay), null);
  assert.equal(await item(OTHER, s1.pay), null);
});

section('dược sĩ');
await check('6. sáu phiên; khiếu nại là REVERSED; phiên đã trả mang kỳ PAID; tổng = sổ thu nhập', async () => {
  const h = await hist(D, 'PHARMACIST');
  assert.equal(h.items.length, 6);
  const by = Object.fromEntries(h.items.map(i => [i.paymentId, i]));
  assert.equal(by[s4.pay].moneyStatus, 'REVERSED');
  assert.equal(by[s1.pay].payoutStatus, 'PAID');
  assert.equal(by[s1.pay].counterpart.name, 'Bệnh nhân P');
  const it = await item(D, s1.pay);
  assert.deepEqual([it.role, it.breakdown.commissionVnd, it.breakdown.netVnd], ['PHARMACIST', 18000, 42000]);
  const t = await totals(D, 'PHARMACIST', '2026-10-01');
  const ledger = (await pg1(`select coalesce(sum(amount_vnd), 0)::int s from pharmacist_earnings
    where pharmacist_id = $1 and earned_month = '2026-10-01'`, [D])).s;
  assert.equal(t.earnedVnd, ledger);
  assert.equal(t.commissionVnd + t.netVnd, t.earnedVnd);
  assert.equal((await hist(OTHER, 'PHARMACIST')).items.length, 0);
});
await check('7. đổi giá sau đó không đổi giá đã trả (AC5)', async () => {
  await pg(`update platform_settings set base_fee_vnd = base_fee_vnd * 2`);
  assert.ok((await hist(P, 'PATIENT')).items.every(i => i.feeVnd === 60000));
  assert.equal((await item(P, s1.pay)).breakdown.baseFeeVnd, 30000);
});
await check('8. phân trang theo paidAt: 2, 2, 1, không trùng', async () => {
  const a = await hist(P, 'PATIENT', 'ALL', null, null, 2);
  const b = await hist(P, 'PATIENT', 'ALL', null, a.nextBefore, 2);
  const c = await hist(P, 'PATIENT', 'ALL', null, b.nextBefore, 2);
  assert.deepEqual([a.items.length, b.items.length, c.items.length], [2, 2, 1]);
  assert.equal(new Set([...a.items, ...b.items, ...c.items].map(i => i.paymentId)).size, 5);
});
await check('9. anon không gọi được', async () => {
  await fails(rows('anon', null, `select consultation_history('PATIENT')`), 'permission denied');
  await fails(rows('anon', null, `select consultation_history_item(gen_random_uuid())`), 'permission denied');
  await fails(rows('anon', null, `select consultation_history_totals('PATIENT', '2026-10-01')`), 'permission denied');
});

done();
