// Kiểm 083 trên PGlite: nền chung (harness.mjs) + 082 + dạng live của 062/006 (rút gọn), rồi 083 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test083.mjs
import { db, mig, svc, asUser, pg, pg1, fails, section, check, seedUser, seedPharmacist, done } from './harness.mjs';
import assert from 'node:assert/strict';

// ---------------------------------------------------------------- dạng live trước 083
await db.exec(`
  create table public.pharmacist_payouts (id uuid primary key default gen_random_uuid(),
    pharmacist_id uuid references public.users(id), period date, payable_calls integer, rate_vnd integer,
    amount_vnd bigint, status text default 'PENDING');
  create function public.pharmacist_payouts_lock_paid() returns trigger language plpgsql as $$ begin return new; end $$;
  create trigger pharmacist_payouts_lock_paid before update on public.pharmacist_payouts
    for each row execute function public.pharmacist_payouts_lock_paid();
  create view public.pharmacist_payout_status as select * from public.pharmacist_payouts;
  create view public.pharmacist_month_earnings as select pharmacist_id, period as month, payable_calls from public.pharmacist_payouts;
  create function public.payout_rate_per_call() returns integer language sql as $$ select 30000 $$;
  create function public.compute_monthly_payouts(p_period date default null) returns integer language sql as $$ select 0 $$;
  create function public.record_payout_paid(p_payout uuid, p_admin uuid) returns void language plpgsql as $$ begin end $$;
  create table public.wallets (id uuid primary key default gen_random_uuid(), user_id uuid, balance numeric default 0);
  -- withdraw_requests: dạng rút gọn (live có thêm cột), chỉ để kiểm 083 xoá hết dòng.
  create table public.withdraw_requests (id uuid primary key default gen_random_uuid(),
    wallet_id uuid references public.wallets(id), amount numeric);
`);
const OLD = await seedPharmacist({ name: 'DS cũ', years: 1 });
await pg(`insert into pharmacist_payouts (pharmacist_id, period, payable_calls, rate_vnd, amount_vnd) values ($1, '2026-09-01', 1, 30000, 30000)`, [OLD]);
const w = await pg1(`insert into wallets (user_id) values ($1) returning id`, [OLD]);
await pg(`insert into wallets (user_id) values ($1)`, [OLD]);
await pg(`insert into withdraw_requests (wallet_id, amount) values ($1, 1)`, [w.id]);

await db.exec(mig('082_consultation_payments.sql'));
for (const run of [1, 2]) {
  try { await db.exec(mig('083_pharmacist_payouts.sql')); }
  catch (e) { console.log(`083 lần chạy ${run} lỗi: ${e.message}`); process.exit(1); }
}
console.log('083 chạy hai lần: ok');

// ---------------------------------------------------------------- công cụ
const ADMIN = await seedUser('Admin', 'ADMIN');
const P = await seedUser('Bệnh nhân');
const verify = (uid, acct = '0123456789', at = '2026-09-01T00:00:00Z') => pg(`insert into payout_accounts (user_id, bank_name, bank_bin,
  account_number, account_holder_name, status, verified_at) values ($1, 'Vietcombank', '970436', $2, 'NGUYEN D', 'VERIFIED', $3)`, [uid, acct, at]);
const suspend = (u, s) => pg(`update pharmacist_profiles set suspended = $2 where user_id = $1`, [u, s]);
// Một phiên đã chốt [amount]₫ ghi vào tháng [month] ('2026-09-01'): phiên + thanh toán SETTLED + dòng thu nhập.
async function earning(pharmacist, amount, month) {
  const s = await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, topic, status)
    values ($1, $2, 't', 'COMPLETED') returning id`, [P, pharmacist]);
  const pay = await pg1(`insert into payments (patient_id, pharmacist_id, session_id, amount, status, purpose, request,
    list_price_vnd, tier, multiplier, gateway) values ($1, $2, $3, $4::int, 'SETTLED', 'CONSULTATION', '{}', $4::int, 1, 1.0, 'VNPAY')
    returning id`, [P, pharmacist, s.id, amount]);
  return (await pg1(`insert into pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, session_id, payment_id)
    values ($1, 'CONSULTATION', $2, $3, $4, $5) returning id`, [pharmacist, amount, month, s.id, pay.id])).id;
}
// Hoàn theo khiếu nại sau khi đã chốt: một dòng REVERSAL âm.
async function reversal(pharmacist, amount, month) {
  const pay = await pg1(`insert into payments (patient_id, pharmacist_id, amount, status, purpose, request, list_price_vnd,
    tier, multiplier, gateway) values ($1, $2, $3::int, 'REFUNDED', 'CONSULTATION', '{}', $3::int, 1, 1.0, 'VNPAY') returning id`,
    [P, pharmacist, amount]);
  await pg(`insert into pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, payment_id)
    values ($1, 'REVERSAL', $2, $3, $4)`, [pharmacist, -amount, month, pay.id]);
}
const claim = async (now) => (await svc(`select claim_due_payouts($1::timestamptz) j`, [now])).j.payouts;
const vn = (date, time = '09:00') => `${date}T${time.length === 5 ? time + ':00' : time}+07:00`;

// ================================================================ §1 xoá mô hình cũ
section('§1 xoá mô hình 062 và ví');
await check('062 không còn, ví trống, bảng mới', async () => {
  assert.equal((await pg1(`select to_regproc('public.compute_monthly_payouts') x`)).x, null);
  assert.equal((await pg1(`select to_regproc('public.payout_rate_per_call') x`)).x, null);
  assert.equal((await pg1(`select to_regclass('public.pharmacist_payout_status') x`)).x, null);
  assert.equal((await pg1(`select count(*)::int n from wallets`)).n, 0);
  assert.equal((await pg1(`select count(*)::int n from withdraw_requests`)).n, 0);
  assert.equal((await pg1(`select count(*)::int n from pharmacist_payouts`)).n, 0);
  assert.ok((await pg1(`select 1 x from information_schema.columns where table_name = 'pharmacist_payouts' and column_name = 'net_vnd'`)));
});

// ================================================================ §2 kỳ chuyển tự động
section('§2 ngày 05, phí 30%, tháng đang chạy không tính');
const D = await seedPharmacist({ name: 'DS D', years: 6, token: 'tok-d' });
const E = await seedPharmacist({ name: 'DS E (chưa có TK)', years: 6 });
const F = await seedPharmacist({ name: 'DS F (tạm ngưng)', years: 6, suspended: true });
await verify(D); await verify(F);
const dSep = [await earning(D, 60000, '2026-09-01'), await earning(D, 45000, '2026-09-01')];
const dOct = await earning(D, 90000, '2026-10-01');
await earning(E, 30000, '2026-09-01');
await earning(F, 30000, '2026-09-01');
let payoutD;

await check('trước ngày 05 không trả gì', async () => {
  assert.deepEqual(await claim(vn('2026-10-04')), []);
});

await check('ngày 05: một kỳ cho D, 105.000 − 31.500 = 73.500, chỉ tháng 9', async () => {
  const out = await claim(vn('2026-10-05'));
  assert.equal(out.length, 1);
  payoutD = out[0];
  assert.equal(payoutD.pharmacistId, D);
  assert.equal(payoutD.netVnd, 73500);
  assert.equal(payoutD.bank.accountNumber, '0123456789');
  assert.equal(payoutD.attempt, 1);
  const row = await pg1(`select period::text, gross_vnd::int g, commission_vnd::int c, net_vnd::int n, commission_rate::text r,
    status from pharmacist_payouts where id = $1`, [payoutD.payoutId]);
  assert.deepEqual(row, { period: '2026-09-01', g: 105000, c: 31500, n: 73500, r: '0.3000', status: 'PROCESSING' });
  const tagged = await pg(`select id from pharmacist_earnings where payout_id = $1 order by id`, [payoutD.payoutId]);
  assert.deepEqual(tagged.map(r => r.id).sort(), [...dSep].sort());
  assert.equal((await pg1(`select payout_id from pharmacist_earnings where id = $1`, [dOct])).payout_id, null);
});

await check('không có TK đã xác minh / tạm ngưng: giữ lại, không kỳ nào', async () => {
  assert.equal((await pg1(`select count(*)::int n from pharmacist_payouts where pharmacist_id in ($1, $2)`, [E, F])).n, 0);
  assert.equal((await pg1(`select count(*)::int n from pharmacist_earnings where pharmacist_id in ($1, $2) and payout_id is null`, [E, F])).n, 2);
});

await check('chạy lại cùng ngày: không kỳ thứ hai', async () => {
  assert.deepEqual(await claim(vn('2026-10-05', '09:05')), []);
  assert.equal((await pg1(`select count(*)::int n from pharmacist_payouts where pharmacist_id = $1`, [D])).n, 1);
});

await check('đang PROCESSING quá 15 phút: trả lại cho job (cổng nhận idempotent theo id kỳ)', async () => {
  const again = await claim(vn('2026-10-05', '09:30'));
  assert.deepEqual(again.map(p => p.payoutId), [payoutD.payoutId]);
});

await check('complete: PAID, rồi bị khoá', async () => {
  const r = (await svc(`select complete_payout($1, 'SBPO-1') j`, [payoutD.payoutId])).j;
  assert.equal(r.changed, true);
  assert.equal(r.token, 'tok-d');
  assert.equal(r.accountNumber, '0123456789');
  assert.equal((await svc(`select complete_payout($1, 'SBPO-1') j`, [payoutD.payoutId])).j.changed, false);
  await fails(pg(`update pharmacist_payouts set net_vnd = 1 where id = $1`, [payoutD.payoutId]), 'locked');
});

section('§3 lỗi chuyển khoản: thử lại 1 ngày, tối đa 3 lần');
const G = await seedPharmacist({ name: 'DS G', years: 0, token: 'tok-g' });
await verify(G);
await earning(G, 30000, '2026-09-01');
await check('lỗi 3 lần qua 3 ngày thì báo Admin, không tự thử nữa', async () => {
  let [p] = (await claim(vn('2026-10-06'))).filter(x => x.pharmacistId === G);
  for (let attempt = 1; attempt <= 3; attempt++) {
    const f = (await svc(`select fail_payout($1, 'sandbox transfer configured to fail', $2::timestamptz) j`,
      [p.payoutId, vn(`2026-10-0${5 + attempt}`, '09:00:40')])).j;
    assert.equal(f.attempts, attempt);
    assert.equal(f.escalated, attempt === 3);
    const row = await pg1(`select next_attempt_at = $2::timestamptz same, next_attempt_at is null none
      from pharmacist_payouts where id = $1`, [p.payoutId, vn(`2026-10-0${6 + attempt}`, '00:00:00')]);
    assert.equal(attempt < 3 ? row.same : row.none, true);
    const day = `2026-10-0${6 + attempt}`;
    const next = (await claim(vn(day))).filter(x => x.pharmacistId === G);
    if (attempt < 3) { assert.equal(next.length, 1); assert.equal(next[0].attempt, attempt + 1); p = next[0]; }
    else assert.equal(next.length, 0);
  }
  const row = await pg1(`select status, attempts, next_attempt_at from pharmacist_payouts where id = $1`, [p.payoutId]);
  assert.deepEqual([row.status, row.attempts, row.next_attempt_at], ['FAILED', 3, null]);
});

await check('Admin thử lại: về PROCESSING với TK mới nhất; không phải Admin thì bị từ chối', async () => {
  const p = await pg1(`select id from pharmacist_payouts where pharmacist_id = $1`, [G]);
  await fails(svc(`select admin_retry_payout($1, $2)`, [P, p.id]), 'not an admin');
  const r = (await svc(`select admin_retry_payout($1, $2) j`, [ADMIN, p.id])).j;
  assert.equal(r.payoutId, p.id);
  assert.equal((await pg1(`select status from pharmacist_payouts where id = $1`, [p.id])).status, 'PROCESSING');
  await fails(svc(`select admin_retry_payout($1, $2)`, [ADMIN, p.id]), 'not failed');
});

await check('Admin thử lại mà TK đã bị gỡ xác minh: conflict', async () => {
  const H = await seedPharmacist({ name: 'DS H', years: 0 });
  await verify(H);
  await earning(H, 30000, '2026-09-01');
  const [p] = (await claim(vn('2026-10-07'))).filter(x => x.pharmacistId === H);
  await svc(`select fail_payout($1, 'x')`, [p.payoutId]);
  await pg(`update payout_accounts set status = 'REJECTED' where user_id = $1`, [H]);
  await fails(svc(`select admin_retry_payout($1, $2)`, [ADMIN, p.payoutId]), 'no verified bank account');
});

section('§4 hoàn tiền sau khi đã trả, điều chỉnh');
await check('REVERSAL tháng 10 trừ vào kỳ tháng 10 (AC7)', async () => {
  await reversal(D, 60000, '2026-10-01');
  const [p] = (await claim(vn('2026-11-05'))).filter(x => x.pharmacistId === D);
  const row = await pg1(`select gross_vnd::int g, commission_vnd::int c, net_vnd::int n, period::text from pharmacist_payouts where id = $1`, [p.payoutId]);
  assert.deepEqual(row, { g: 30000, c: 9000, n: 21000, period: '2026-10-01' });
});

await check('net ≤ 0: không trả, khoản âm chờ tháng sau', async () => {
  const K = await seedPharmacist({ name: 'DS K', years: 0 });
  await verify(K);
  await reversal(K, 30000, '2026-10-01');
  assert.equal((await claim(vn('2026-11-05', '10:00'))).filter(x => x.pharmacistId === K).length, 0);
  assert.equal((await pg1(`select payout_id from pharmacist_earnings where pharmacist_id = $1`, [K])).payout_id, null);
});

await check('điều chỉnh: 0 thì invalid; 5.000 thì một dòng ADJUSTMENT tháng hiện tại', async () => {
  await fails(svc(`select admin_add_adjustment($1, $2, 0, 'x')`, [ADMIN, D]), 'invalid');
  await fails(svc(`select admin_add_adjustment($1, $2, 5000, '')`, [ADMIN, D]), 'invalid');
  await svc(`select admin_add_adjustment($1, $2, 5000, 'Bù phiên lỗi')`, [ADMIN, D]);
  const r = await pg1(`select kind, amount_vnd::int a, created_by, earned_month = date_trunc('month', now() at time zone 'Asia/Ho_Chi_Minh')::date ok
    from pharmacist_earnings where pharmacist_id = $1 and kind = 'ADJUSTMENT'`, [D]);
  assert.deepEqual(r, { kind: 'ADJUSTMENT', a: 5000, created_by: ADMIN, ok: true });
});

await check('tổng tài chính cho Admin', async () => {
  const s = (await svc(`select admin_finance_summary($1, '2026-09-01') j`, [ADMIN])).j;
  // D 31.500 + G 9.000 + H 9.000 (kỳ đã tạo) + E, F chưa trả 60.000 × 0,3 = 18.000
  assert.deepEqual(s, { month: '2026-09-01', commissionVnd: 67500, payoutsNetVnd: 73500, refundsVnd: 0 });
  await fails(svc(`select admin_finance_summary($1, '2026-09-01')`, [P]), 'not an admin');
});

await check('admin retry: dược sĩ đang tạm ngưng thì conflict', async () => {
  const S = await seedPharmacist({ name: 'DS S', years: 0 });
  await verify(S); await earning(S, 30000, '2026-09-01');
  const [p] = (await claim(vn('2026-10-08'))).filter(x => x.pharmacistId === S);
  await svc(`select fail_payout($1, 'x')`, [p.payoutId]);
  await suspend(S, true);
  await fails(svc(`select admin_retry_payout($1, $2)`, [ADMIN, p.payoutId]), 'pharmacist suspended');
});

section('§4b làm tròn, mang khoản âm sang tháng sau, ranh giới giờ VN');
await check('làm tròn: 10.005 × 0,3 = 3.001,5 → 3.002, net 7.003', async () => {
  const R = await seedPharmacist({ name: 'DS R', years: 0 });
  await verify(R); await earning(R, 10005, '2026-09-01');
  const [p] = (await claim(vn('2026-10-09'))).filter(x => x.pharmacistId === R);
  assert.deepEqual(await pg1(`select commission_vnd::int c, net_vnd::int n from pharmacist_payouts where id = $1`, [p.payoutId]), { c: 3002, n: 7003 });
});
await check('khoản âm (K) được trừ vào kỳ sau: +50.000 tháng 11 → gross 20.000, net 14.000, REVERSAL gắn vào kỳ', async () => {
  const K = (await pg1(`select pharmacist_id k from pharmacist_earnings where kind = 'REVERSAL' and amount_vnd = -30000 and payout_id is null`)).k;
  await earning(K, 50000, '2026-11-01');
  const [p] = (await claim(vn('2026-12-05'))).filter(x => x.pharmacistId === K);
  assert.deepEqual(await pg1(`select period::text, gross_vnd::int g, net_vnd::int n from pharmacist_payouts where id = $1`, [p.payoutId]),
    { period: '2026-11-01', g: 20000, n: 14000 });
  assert.equal((await pg1(`select payout_id from pharmacist_earnings where pharmacist_id = $1 and kind = 'REVERSAL'`, [K])).payout_id, p.payoutId);
});
await check('ngày 05 giờ VN bắt đầu lúc 17:00Z ngày 04', async () => {
  const V = await seedPharmacist({ name: 'DS V', years: 0 });
  await verify(V); await earning(V, 30000, '2026-12-01');
  assert.equal((await claim('2027-01-04T16:59:59Z')).filter(x => x.pharmacistId === V).length, 0);
  assert.equal((await claim('2027-01-04T17:00:00Z')).filter(x => x.pharmacistId === V).length, 1);
});

section('§4c thử lại qua cùng cổng với kỳ mới');
await check('FAILED + tạm ngưng: giữ; bỏ tạm ngưng + TK mới: lượt 2 với TK mới', async () => {
  const S = await seedPharmacist({ name: 'DS PS', years: 0 }); await verify(S); await earning(S, 30000, '2026-09-01');
  const [p] = (await claim(vn('2026-10-10'))).filter(x => x.pharmacistId === S);
  await svc(`select fail_payout($1, 'x', $2::timestamptz)`, [p.payoutId, vn('2026-10-10', '09:01:00')]);
  await suspend(S, true);
  assert.equal((await claim(vn('2026-10-11', '12:00:00'))).filter(x => x.pharmacistId === S).length, 0);
  assert.deepEqual(await pg1(`select status, attempts from pharmacist_payouts where id = $1`, [p.payoutId]), { status: 'FAILED', attempts: 1 });
  await suspend(S, false); await verify(S, '999', '2026-10-10T12:00:00Z');
  const [q] = (await claim(vn('2026-10-12', '12:00:00'))).filter(x => x.pharmacistId === S);
  assert.equal(q.bank.accountNumber, '999'); assert.equal(q.attempt, 2);
});
await check('FAILED + không còn TK đã xác minh: giữ', async () => {
  const B = await seedPharmacist({ name: 'DS PB', years: 0 }); await verify(B); await earning(B, 30000, '2026-09-01');
  const [p] = (await claim(vn('2026-10-10'))).filter(x => x.pharmacistId === B);
  await svc(`select fail_payout($1, 'x', $2::timestamptz)`, [p.payoutId, vn('2026-10-10', '09:01:00')]);
  await pg(`update payout_accounts set status = 'REJECTED' where user_id = $1`, [B]);
  assert.equal((await claim(vn('2026-10-11', '12:00:00'))).filter(x => x.pharmacistId === B).length, 0);
  assert.equal((await pg1(`select status from pharmacist_payouts where id = $1`, [p.payoutId])).status, 'FAILED');
});
await check('PROCESSING bỏ dở + tạm ngưng: giữ; sau đó trả lại với TK cũ (không làm mới)', async () => {
  const T = await seedPharmacist({ name: 'DS PT', years: 0 }); await verify(T); await earning(T, 30000, '2026-09-01');
  const [p] = (await claim(vn('2026-10-10'))).filter(x => x.pharmacistId === T);
  await suspend(T, true); await verify(T, '777', '2026-10-10T05:00:00Z');
  assert.equal((await claim(vn('2026-10-11'))).filter(x => x.pharmacistId === T).length, 0);
  await suspend(T, false);
  const [q] = (await claim(vn('2026-10-12'))).filter(x => x.pharmacistId === T);
  assert.equal(q.payoutId, p.payoutId); assert.equal(q.bank.accountNumber, '0123456789');
});

section('§5 quyền');
await check('client không gọi được hàm job/Admin; dược sĩ chỉ đọc kỳ của mình', async () => {
  for (const q of [`claim_due_payouts()`, `complete_payout(gen_random_uuid(), 'x')`, `fail_payout(gen_random_uuid(), 'x')`, `fail_payout(gen_random_uuid(), 'x', now())`,
    `admin_retry_payout(gen_random_uuid(), gen_random_uuid())`, `admin_add_adjustment(gen_random_uuid(), gen_random_uuid(), 1, 'x')`,
    `admin_finance_summary(gen_random_uuid(), '2026-09-01')`])
    await fails(asUser(D, `select ${q}`), 'permission denied');
  const mine = await asUser(D, `select pharmacist_id from pharmacist_payouts`);
  assert.ok(mine.length >= 1 && mine.every(r => r.pharmacist_id === D));
  assert.equal((await asUser(G, `select count(*)::int n from pharmacist_payouts where pharmacist_id = $1`, [D]))[0].n, 0);
});

done();
