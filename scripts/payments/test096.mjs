// Kiểm 096 trên PGlite: nền chung (harness.mjs) + 082 + 096 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test096.mjs
import { db, mig, svc, asUser, pg, pg1, fails, section, check, seedUser, done } from './harness.mjs';
import assert from 'node:assert/strict';

await db.exec(mig('082_consultation_payments.sql'));
for (const run of [1, 2]) await db.exec(mig('096_subscription_plans.sql'));
console.log('096 chạy hai lần: ok');

section('bảng gói');
const k = Object.fromEntries((await pg(`select * from subscription_packages`)).map(r => [r.code, r]));
await check('FREE: 3 lượt thử, 5 phút, AI 5', () => {
  assert.deepEqual([k.FREE.trial_calls, k.FREE.monthly_call_quota, k.FREE.max_call_minutes, k.FREE.ai_daily_limit], [3, 0, 5, 5]);
});
await check('FAMILY: 179k / 1,79tr, 4 lượt, AI 15', () => {
  assert.equal(k.FAMILY.name, 'Gia đình là số 1');
  assert.deepEqual([k.FAMILY.price_vnd, k.FAMILY.yearly_price_vnd, k.FAMILY.monthly_call_quota, k.FAMILY.ai_daily_limit],
    [179000, 1790000, 4, 15]);
});
await check('GOLD bán lại: 399k / 3,99tr, 6 lượt, 10 phút, AI 30, quyền lợi Gold', () => {
  assert.equal(k.GOLD.name, 'Sức khỏe là Vàng');
  assert.equal(k.GOLD.sellable, true);
  assert.deepEqual([k.GOLD.price_vnd, k.GOLD.yearly_price_vnd, k.GOLD.monthly_call_quota, k.GOLD.max_call_minutes,
    k.GOLD.ai_daily_limit], [399000, 3990000, 6, 10, 30]);
  assert.ok(k.GOLD.priority_matching && k.GOLD.can_choose_pharmacist && k.GOLD.session_summary);
});

section('thanh toán theo kỳ');
const U = await seedUser('Chủ nhóm');
const pay = (pkg, period) => svc(
  `select * from public.create_subscription_payment($1, $2, 'VNPAY', null${period ? ', $3' : ''})`,
  period ? [U, pkg, period] : [U, pkg]);
const m = await pay('FAMILY');
const y = await pay('GOLD', 'YEARLY');
await check('mặc định MONTHLY, giá tháng', async () => {
  assert.equal(Number(m.amount), 179000);
  assert.equal((await pg1(`select period from payments where id = $1`, [m.id])).period, 'MONTHLY');
});
await check('YEARLY: giá năm', () => assert.equal(Number(y.amount), 3990000));
await check('kỳ lạ bị từ chối', () => fails(pay('FAMILY', 'WEEKLY'), 'unknown period'));
await check('FREE không mua được', () => fails(pay('FREE', 'MONTHLY'), 'not purchasable'));
await check('authenticated không gọi được', () =>
  fails(asUser(U, `select * from public.create_subscription_payment($1, 'FAMILY', 'VNPAY', null, 'MONTHLY')`, [U]),
    'permission denied'));

section('kích hoạt');
await svc(`select public.confirm_payment($1, 3990000, 'txn-y') as r`, [y.reference]);
await svc(`select public.confirm_payment($1, 179000, 'txn-m') as r`, [m.reference]);
await check('YEARLY kéo dài đúng 1 năm', async () => {
  const s = await pg1(`select period, ends_at = starts_at + interval '1 year' as one_year from subscriptions
                        where payment_id = $1`, [y.id]);
  assert.deepEqual([s.period, s.one_year], ['YEARLY', true]);
});
await check('MONTHLY ghi period, 1 tháng', async () => {
  const s = await pg1(`select period, ends_at = starts_at + interval '1 month' as one_month from subscriptions
                        where payment_id = $1`, [m.id]);
  assert.deepEqual([s.period, s.one_month], ['MONTHLY', true]);
});
await check('active_package chọn gói cao nhất', async () =>
  assert.equal((await svc(`select public.active_package($1) as p`, [U])).p, 'GOLD'));

section('lặp, sai tiền, gia hạn sớm');
await check('xác nhận lần hai trả đúng kỳ cũ, không nối thêm', async () => {
  const a = await svc(`select public.confirm_payment($1, 3990000, 'txn-y2') as r`, [y.reference]);
  const n = await pg1(`select count(*)::int as n from subscriptions where payment_id = $1`, [y.id]);
  assert.equal(n.n, 1);
  assert.equal(a.r.outcome, 'ALREADY_CONFIRMED');
});
const early = await pay('FAMILY', 'YEARLY');
await check('sai số tiền bị từ chối', () => fails(svc(`select public.confirm_payment($1, 1790001, 'txn-bad') as r`, [early.reference]), 'amount mismatch'));
await check('gia hạn sớm cùng gói: bắt đầu ở ends_at cũ, YEARLY sau MONTHLY', async () => {
  const old = await pg1(`select ends_at from subscriptions where payment_id = $1`, [m.id]);
  await svc(`select public.confirm_payment($1, 1790000, 'txn-e') as r`, [early.reference]);
  const s = await pg1(`select starts_at = $2::timestamptz as same_start, ends_at = starts_at + interval '1 year' as one_year
                         from subscriptions where payment_id = $1`, [early.id, old.ends_at]);
  assert.deepEqual([s.same_start, s.one_year], [true, true]);
});

done();
