// Kiểm 131: harness + 082 + 083 + 096 + 097 + 098 + 099 + 101 + 120 + 127 + 129, rồi 131 (hai lần).
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test131.mjs
import { db, mig, svc, pg, pg1, check, section, seedUser, seedPharmacist, done } from './harness.mjs';
import assert from 'node:assert/strict';

await db.exec(mig('082_consultation_payments.sql'));
await db.exec(mig('083_pharmacist_payouts.sql'));
await db.exec(mig('096_subscription_plans.sql'));
const m097 = mig('097_call_log.sql');
await db.exec(`alter table public.call_records add column if not exists ended_by uuid;`);
await db.exec(m097.slice(m097.indexOf('create or replace function private.call_outcome'),
                         m097.indexOf('create or replace function public.consultation_calls')));
await db.exec(`create or replace function private.user_push_tokens(p_user uuid) returns jsonb language sql stable as $$
  select coalesce(jsonb_agg(u.fcm_token), '[]'::jsonb) from public.users u where u.id = p_user and u.fcm_token is not null $$;`);
await db.exec(mig('098_call_quota_ledger.sql'));
await db.exec(mig('099_plan_call_rules.sql'));
await db.exec(mig('101_payroll_kpi.sql'));
await db.exec(mig('120_plan_quota_session_duration.sql'));
await db.exec(mig('127_plan_quota_no_grace.sql'));
await db.exec(mig('129_plan_quota_on_match.sql'));
for (const run of [1, 2]) await db.exec(mig('131_payroll_no_kpi_flat_plan_rate.sql'));
console.log('131 chạy hai lần: ok');

const PH = await seedPharmacist({ name: 'DS', onDuty: true, token: 'tok-ph' });
const subscribe = async (name, pkg) => {
  const u = await seedUser(name, 'PATIENT', `tok-${pkg}`);
  const p = await pg1(`insert into payments (patient_id, amount, status) values ($1, 0, 'PAID') returning id`, [u]);
  await pg(`insert into subscriptions (user_id, package, starts_at, ends_at, period, payment_id)
    values ($1, $2, now(), now() + interval '1 month', 'MONTHLY', $3)`, [u, pkg, p.id]);
  return u;
};
const FAM = await subscribe('Gia đình', 'FAMILY');
const GOLD = await subscribe('Vàng', 'GOLD');
const planSession = async (patient, acceptedAgo) => {
  const s = (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, status, accepted_at)
    values ($1, $2, 'ACTIVE', now() - make_interval(secs => $3)) returning id`, [patient, PH, acceptedAgo])).id;
  await svc(`select public.quota_reserve($1, $2) as r`, [patient, s]);
  return s;
};
const connected = (s, patient, secs) => pg(`insert into call_records (session_id, pharmacist_id, patient_id, type,
  caller_id, started_at, connected_at, ended_at, callee_joined_at) values ($1, $2, $3, 'VOICE', $3,
  now() - make_interval(secs => $4::int + 5), now() - make_interval(secs => $4::int), now(), now() - make_interval(secs => $4::int))`,
  [s, PH, patient, secs]);
const end = s => pg(`update consultation_sessions set status = 'COMPLETED', ended_at = now() where id = $1`, [s]);
const pay = s => pg(`select amount_vnd from pharmacist_earnings where session_id = $1 and kind = 'PLAN_CALL'`, [s]);

section('DFOI-444 / 377: 30.000₫ cố định mỗi lượt');
await check('Gia đình, kết nối 3 phút → 30.000₫ (trước: 20.000₫)', async () => {
  const s = await planSession(FAM, 200);
  await connected(s, FAM, 180);
  await end(s);
  assert.deepEqual((await pay(s)).map(x => Number(x.amount_vnd)), [30000]);
});
await check('Vàng, kết nối 7:30 → 30.000₫ (trước: 40.000₫)', async () => {
  const s = await planSession(GOLD, 500);
  await connected(s, GOLD, 450);
  await end(s);
  assert.deepEqual((await pay(s)).map(x => Number(x.amount_vnd)), [30000]);
});

section('DFOI-444: bảng lương tháng');
const NOW = '2026-12-05T02:00:00Z'; // 05/12 09:00 giờ VN → kỳ tháng 11
const A = await seedPharmacist({ name: 'DS An' });
const P = await seedUser('Bệnh nhân');
await pg(`insert into payout_accounts (user_id, bank_name, bank_bin, account_number, account_holder_name, status, verified_at)
  values ($1, 'Vietcombank', '970436', '0123456789', 'NGUYEN A', 'VERIFIED', '2026-09-01T00:00:00Z')`, [A]);
const earn = (kind, amt, session, payment = null, reason = null) => pg(`insert into pharmacist_earnings
  (pharmacist_id, kind, amount_vnd, earned_month, session_id, payment_id, reason) values ($1, $2, $3, '2026-11-01', $4, $5, $6)`,
  [A, kind, amt, session, payment, reason]);
const session = async () => (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, status, created_at, accepted_at)
  values ($1, $2, 'COMPLETED', '2026-11-15T03:00:00Z', '2026-11-15T03:00:00Z') returning id`, [P, A])).id;
// Mười đánh giá 5 sao: theo 101 thì A đủ điều kiện thưởng KPI. Sau 131 không được có thưởng.
for (let i = 0; i < 10; i++) await pg(`insert into consultation_sessions (patient_id, pharmacist_id, status, created_at,
  accepted_at, ended_at, rating, rated_at) values ($1, $2, 'COMPLETED', $3, $3, $3, 5, $3)`, [P, A, `2026-11-${10 + i}T03:00:00Z`]);
await pg(`insert into payments (patient_id, amount, list_price_vnd, package, gateway, payment_method, status, purpose, paid_at)
  values ($1, 1000000, 1000000, 'FAMILY', 'VNPAY', 'VNPAY', 'PAID', 'SUBSCRIPTION', '2026-11-10T03:00:00Z')`, [P]);
// AC1: hai cuộc gọi gói + một phiên trả phí 40.000₫ (giá riêng của dược sĩ).
await earn('PLAN_CALL', 30000, await session(), null, 'PLAN_CALL:1');
await earn('PLAN_CALL', 30000, await session(), null, 'PLAN_CALL:1');
const paid = await session();
const p = await pg1(`insert into payments (patient_id, amount, list_price_vnd, status, purpose, pharmacist_id, session_id, request, tier, multiplier)
  values ($1, 40000, 40000, 'SETTLED', 'CONSULTATION', $2, $3, '{}'::jsonb, 1, 1.0) returning id`, [P, A, paid]);
await earn('CONSULTATION', 40000, paid, p.id);

await svc(`select public.claim_due_payouts($1::timestamptz) as r`, [NOW]);
await check('AC1: 2 × 30.000 + 70% × 40.000 = 88.000₫', async () => {
  const r = await pg1(`select gross_vnd, commission_vnd, net_vnd from pharmacist_payouts where pharmacist_id = $1`, [A]);
  assert.deepEqual([Number(r.gross_vnd), Number(r.commission_vnd), Number(r.net_vnd)], [100000, 12000, 88000]);
});
await check('không có dòng KPI_BONUS, không có kết quả KPI', async () => {
  assert.equal(Number((await pg1(`select count(*) n from pharmacist_earnings where kind = 'KPI_BONUS'`)).n), 0);
  assert.equal(Number((await pg1(`select count(*) n from pharmacist_kpi_results`)).n), 0);
});

done();
