// Kiểm 101: harness + 082 + 083 + 096 + 097 + 098 + 099, rồi 101 (hai lần).
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test101.mjs
import { db, mig, svc, asUser, pg, pg1, fails, section, check, seedUser, seedPharmacist, done } from './harness.mjs';
import assert from 'node:assert/strict';

await db.exec(mig('082_consultation_payments.sql'));
await db.exec(mig('083_pharmacist_payouts.sql'));
await db.exec(mig('096_subscription_plans.sql'));
// Harness chỉ dựng bảng call_records (không có hàm gọi của 072/074/091). 099 thay consultation_calls của 097,
// nên chỉ cần cột ended_by và private.call_outcome của 097, cộng private.user_push_tokens (091) dạng rút gọn.
const m097 = mig('097_call_log.sql');
await db.exec(`alter table public.call_records add column if not exists ended_by uuid;`);
await db.exec(m097.slice(m097.indexOf('create or replace function private.call_outcome'),
                         m097.indexOf('create or replace function public.consultation_calls')));
await db.exec(`create or replace function private.user_push_tokens(p_user uuid) returns jsonb language sql stable as $$
  select coalesce(jsonb_agg(u.fcm_token), '[]'::jsonb) from public.users u where u.id = p_user and u.fcm_token is not null $$;`);
await db.exec(mig('098_call_quota_ledger.sql'));
await db.exec(mig('099_plan_call_rules.sql'));
for (const run of [1, 2]) await db.exec(mig('101_payroll_kpi.sql'));
console.log('101 chạy hai lần: ok');

// Ngày chạy: 05/12/2026 09:00 giờ VN → kỳ tháng 11/2026.
const NOW = '2026-12-05T02:00:00Z';
const NOV = (day, h = 10) => `2026-11-${String(day).padStart(2, '0')}T0${h - 7}:00:00Z`; // giờ VN → UTC
const ADMIN = await seedUser('Admin', 'ADMIN');
const A = await seedPharmacist({ name: 'DS An' }), B = await seedPharmacist({ name: 'DS Bình' });
const P = await seedUser('Bệnh nhân');
// Như test083: một TK VERIFIED.
const verify = (uid, acct = '0123456789', at = '2026-09-01T00:00:00Z') => pg(`insert into payout_accounts (user_id, bank_name, bank_bin,
  account_number, account_holder_name, status, verified_at) values ($1, 'Vietcombank', '970436', $2, 'NGUYEN D', 'VERIFIED', $3)`, [uid, acct, at]);
await verify(A); await verify(B, '0987654321');

// 10 đánh giá 5 sao cho A, 9 cho B (B không đủ điều kiện thưởng).
const rated = async (ph, n, stars, call = false) => {
  for (let i = 0; i < n; i++) {
    const s = await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at,
      ended_at, rating, rated_at) values ($1, $2, 'COMPLETED', $3, $3, $3, $4, $3) returning id`, [P, ph, NOV(3 + i), stars]);
    if (call) await pg(`insert into call_records (session_id, pharmacist_id, patient_id, type, caller_id, started_at,
      connected_at, ended_at) values ($1, $2, $3, 'VOICE', $3, $4, $4, $4::timestamptz + interval '3 minutes')`, [s.id, ph, P, NOV(3 + i)]);
  }
};
await rated(A, 10, 5);
await rated(B, 9, 5);
// Một yêu cầu A từ chối. A nhận: 10 phiên đánh giá + 3 phiên dưới (1 trả phí, 2 gói) = 13 trên 14.
await pg(`insert into consultation_sessions (patient_id, pharmacist_id, status, created_at) values ($1, $2, 'REJECTED', $3)`, [P, A, NOV(20)]);
// Doanh thu gói tháng 11: 1.000.000₫ → quỹ 50.000₫.
await pg(`insert into payments (patient_id, amount, list_price_vnd, package, gateway, payment_method, status, purpose, paid_at)
          values ($1, 1000000, 1000000, 'FAMILY', 'VNPAY', 'VNPAY', 'PAID', 'SUBSCRIPTION', $2)`, [P, NOV(10)]);
// Thu nhập tháng 11: A một phiên trả phí 100.000 + hai cuộc gọi gói 20.000; B một phiên 80.000 đang bị khiếu nại + một phiên 50.000.
const earn = (ph, kind, amt, session = null, payment = null, reason = null) => pg(`insert into pharmacist_earnings
  (pharmacist_id, kind, amount_vnd, earned_month, session_id, payment_id, reason) values ($1, $2, $3, '2026-11-01', $4, $5, $6)`,
  [ph, kind, amt, session, payment, reason]);
const paidSession = async (ph, amt) => {
  const s = await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at) values ($1, $2, 'COMPLETED', $3, $3) returning id`, [P, ph, NOV(15)]);
  // payments_consultation_shape (082): thanh toán tư vấn cần request, tier, multiplier.
  const p = await pg1(`insert into payments (patient_id, amount, list_price_vnd, status, purpose, pharmacist_id, session_id, request, tier, multiplier)
    values ($1, $2::int, $2::int, 'SETTLED', 'CONSULTATION', $3, $4, '{}'::jsonb, 1, 1.0) returning id`, [P, amt, ph, s.id]);
  await earn(ph, 'CONSULTATION', amt, s.id, p.id);
  return s.id;
};
await paidSession(A, 100000);
const planS = (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at) values ($1, $2, 'COMPLETED', $3, $3) returning id`, [P, A, NOV(16)])).id;
await earn(A, 'PLAN_CALL', 20000, planS, null, 'PLAN_CALL:1');
const planS2 = (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at) values ($1, $2, 'COMPLETED', $3, $3) returning id`, [P, A, NOV(17)])).id;
await earn(A, 'PLAN_CALL', 20000, planS2, null, 'PLAN_CALL:1');
const disputed = await paidSession(B, 80000);
// reports_reason_length + reports_topic_check (065): lý do 20-2000 ký tự, topic là mã.
await pg(`insert into reports (reporter_id, session_id, reason, status, topic) values ($1, $2, 'Tư vấn sai liều thuốc cho bệnh nhân', 'OPEN', 'CONSULTATION')`, [P, disputed]);
await paidSession(B, 50000);

const run = () => svc(`select public.claim_due_payouts($1::timestamptz) as r`, [NOW]).then(r => r.r);
const r1 = await run();

section('KPI');
await check('A đủ điều kiện, nhận cả quỹ 50.000₫; B 9 đánh giá: không', async () => {
  const k = Object.fromEntries((await pg(`select * from pharmacist_kpi_results where month = '2026-11-01'`)).map(x => [x.pharmacist_id, x]));
  assert.deepEqual([k[A].eligible, Number(k[A].bonus_vnd), k[A].ratings_count, k[A].requests_received, k[A].requests_accepted],
    [true, 50000, 10, 14, 13]);
  assert.deepEqual([k[B].eligible, Number(k[B].bonus_vnd)], [false, 0]);
  assert.equal(Number(k[A].pool_vnd), 50000);
});
await check('thưởng ghi một dòng KPI_BONUS', async () => {
  const e = await pg(`select amount_vnd from pharmacist_earnings where pharmacist_id = $1 and kind = 'KPI_BONUS'`, [A]);
  assert.deepEqual(e.map(x => Number(x.amount_vnd)), [50000]);
});

section('bảng lương');
await check('kỳ mới chờ Admin duyệt, chưa chuyển tiền', async () => {
  assert.deepEqual(r1.payouts, []);
  const a = await pg1(`select status, gross_vnd, commission_vnd, net_vnd from pharmacist_payouts where pharmacist_id = $1`, [A]);
  // gộp 100.000 + 40.000 + 50.000 = 190.000; phí 30% chỉ trên 100.000 = 30.000
  assert.deepEqual([a.status, Number(a.gross_vnd), Number(a.commission_vnd), Number(a.net_vnd)], ['PENDING_APPROVAL', 190000, 30000, 160000]);
});
await check('phiên đang khiếu nại bị giữ lại kỳ sau', async () => {
  const b = await pg1(`select id, gross_vnd from pharmacist_payouts where pharmacist_id = $1`, [B]);
  assert.equal(Number(b.gross_vnd), 50000);
  const held = await pg1(`select payout_id from pharmacist_earnings where session_id = $1`, [disputed]);
  assert.equal(held.payout_id, null);
});
await check('chạy lại: không thêm kỳ, không tính KPI lại', async () => {
  await run();
  assert.equal(Number((await pg1(`select count(*) n from pharmacist_payouts`)).n), 2);
  assert.equal(Number((await pg1(`select count(*) n from pharmacist_earnings where kind = 'KPI_BONUS'`)).n), 1);
});
await check('trước ngày 5: không làm gì', async () => {
  const r = (await svc(`select public.compute_kpi_bonus('2027-01-04T02:00:00Z') as r`)).r;
  assert.equal(r.skipped, 'before the 5th');
});

section('duyệt');
await check('Admin duyệt → PROCESSING và trả về claim để chuyển', async () => {
  const id = (await pg1(`select id from pharmacist_payouts where pharmacist_id = $1`, [A])).id;
  await fails(svc(`select public.admin_approve_payout($1, $2) as r`, [A, id]), 'admin');
  const c = (await svc(`select public.admin_approve_payout($1, $2) as r`, [ADMIN, id])).r;
  assert.deepEqual([c.payoutId, Number(c.netVnd)], [id, 160000]);
  assert.equal((await pg1(`select status from pharmacist_payouts where id = $1`, [id])).status, 'PROCESSING');
  await fails(svc(`select public.admin_approve_payout($1, $2) as r`, [ADMIN, id]), 'not pending approval');
});

section('quyền');
await check('dược sĩ chỉ đọc KPI của mình', async () => {
  assert.equal((await asUser(A, `select count(*)::int n from pharmacist_kpi_results`))[0].n, 1);
  await fails(asUser(A, `select public.compute_kpi_bonus()`), 'permission denied');
  await fails(asUser(A, `select public.admin_approve_payout($1, $1)`, [A]), 'permission denied');
});

done();
