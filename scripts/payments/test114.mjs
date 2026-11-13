// Kiểm 114 trên PGlite: nền chung (harness.mjs) + 082 + 096 + 114 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test114.mjs
// PGlite chỉ có một kết nối nên không chạy song song thật được; ở đây kiểm luật. Hai giao dịch thật cùng lúc
// thì lần sau chờ khoá users của lần trước rồi thấy dòng PENDING của nó — câu kiểm live ở cuối migration.
import { db, mig, svc, pg1, fails, section, check, seedUser, done } from './harness.mjs';
import assert from 'node:assert/strict';

await db.exec(mig('082_consultation_payments.sql'));
await db.exec(mig('096_subscription_plans.sql'));
for (const run of [1, 2]) await db.exec(mig('114_one_open_subscription_checkout.sql'));
console.log('114 chạy hai lần: ok');

const pay = (u, pkg = 'FAMILY', period = 'MONTHLY') =>
  svc(`select * from public.create_subscription_payment($1, $2, 'VNPAY', null, $3)`, [u, pkg, period]);

section('một thanh toán gói đang mở mỗi tài khoản');
const A = await seedUser('Chủ nhóm');
const first = await pay(A);
await check('lần thứ hai bị từ chối, kèm id lần đầu', () => fails(pay(A), `conflict: checkout in progress ${first.id}`));
await check('khác gói / khác kỳ cũng bị từ chối', () => fails(pay(A, 'GOLD', 'YEARLY'), 'conflict: checkout in progress'));
await check('không tạo thêm dòng nào', async () =>
  assert.equal(Number((await pg1(`select count(*) n from payments where patient_id = $1`, [A])).n), 1));

const B = await seedUser('Thành viên');
await check('tài khoản khác (kể cả cùng nhóm) mua được', async () => assert.ok((await pay(B)).id));

section('khi nào được mở lại');
await svc(`select public.fail_payment($1, 'CANCELLED', 'test') as s`, [first.reference]);
const second = await pay(A);
await check('huỷ thanh toán đang mở thì mua lại được', () => assert.ok(second.id));

await svc(`select public.confirm_payment($1, 179000, 'txn-2') as r`, [second.reference]);
const third = await pay(A);
await check('đã PAID thì mua tiếp (gia hạn) được', () => assert.ok(third.id));

await db.query(`update payments set created_at = now() - interval '16 minutes' where id = $1`, [third.id]);
await check('PENDING quá 15 phút (trang cổng đã hết hạn) không chặn', async () => assert.ok((await pay(A)).id));

section('thanh toán muộn của dòng đã huỷ vẫn không mất');
await check('confirm_payment trên dòng CANCELLED vẫn cấp kỳ', async () => {
  const r = await svc(`select public.confirm_payment($1, 179000, 'txn-late') as r`, [first.reference]);
  assert.equal(r.r.outcome === 'ALREADY_CONFIRMED', false);
  const s = await pg1(`select count(*) n from subscriptions where payment_id = $1`, [first.id]);
  assert.equal(Number(s.n), 1);
});
await check('hai kỳ nối nhau, không đè', async () => {
  const s = await pg1(`select count(*) n, count(distinct starts_at) d from subscriptions where user_id = $1`, [A]);
  assert.deepEqual([Number(s.n), Number(s.d)], [2, 2]);
});

section('vẫn giữ luật DFOI-385 (116)')
const G = await seedUser('Đang Vàng');
const g = await pay(G, 'GOLD');
await svc(`select public.confirm_payment($1, 399000, 'txn-g') as r`, [g.reference]);
await check('đang GOLD thì không mua FAMILY', () => fails(pay(G, 'FAMILY'), 'lower plan than active'));
await check('đang GOLD vẫn gia hạn GOLD được', async () => assert.ok((await pay(G, 'GOLD')).id));

done();
