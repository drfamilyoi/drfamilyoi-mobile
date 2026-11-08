// Kiểm 099: harness + 082 + 083 + 096 + 097 + 098 + 099 (hai lần).
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test099.mjs
import { db, mig, svc, pg, pg1, fails, section, check, seedUser, seedPharmacist, done } from './harness.mjs';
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
for (const run of [1, 2]) await db.exec(mig('099_plan_call_rules.sql'));
console.log('099 chạy hai lần: ok');

const HOST = await seedUser('Chủ nhóm', 'PATIENT', 'tok-host');
const PH = await seedPharmacist({ name: 'DS', onDuty: true, token: 'tok-ph' });
const sub = async (u, pkg) => {
  // subscriptions.payment_id not null (060) và period (096): như test098, mỗi gói cần một dòng payments.
  const pay = await pg1(`insert into payments (patient_id, amount, status) values ($1, 0, 'PAID') returning id`, [u]);
  return pg(`insert into subscriptions (user_id, package, starts_at, ends_at, period, payment_id)
    values ($1, $2, now(), now() + interval '1 month', 'MONTHLY', $3)`, [u, pkg, pay.id]);
};
const GOLD = await seedUser('Chủ Vàng', 'PATIENT', 'tok-gold');
await sub(HOST, 'FAMILY');
await sub(GOLD, 'GOLD');

const planSession = async (patient, acceptedAgo = 0) => {
  const s = (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, status, accepted_at)
    values ($1, $2, 'ACTIVE', now() - make_interval(secs => $3)) returning id`, [patient, PH, acceptedAgo])).id;
  await svc(`select public.quota_reserve($1, $2) as r`, [patient, s]);
  return s;
};
// Một cuộc gọi đã xong: kết nối `secs` giây, kết thúc `endedAgo` giây trước.
const call = (s, patient, secs, endedAgo = 0) => pg(`insert into call_records (session_id, pharmacist_id, patient_id, type,
  caller_id, started_at, connected_at, ended_at) values ($1, $2, $3, 'VOICE', $3,
  now() - make_interval(secs => $4::int + $5::int + 5), now() - make_interval(secs => $4::int + $5::int), now() - make_interval(secs => $5::int))`,
  [s, PH, patient, secs, endedAgo]);
const openCall = (s, patient, connectedAgo) => pg(`insert into call_records (session_id, pharmacist_id, patient_id, type,
  caller_id, started_at, connected_at) values ($1, $2, $3, 'VIDEO', $3, now() - make_interval(secs => $4 + 5),
  now() - make_interval(secs => $4))`, [s, PH, patient, connectedAgo]);
const end = s => pg(`update consultation_sessions set status = 'COMPLETED', ended_at = now() where id = $1`, [s]);
const remaining = async owner => Number((await pg1(`select coalesce(sum(remaining), 0) n from private.quota_pots($1, 'GROUP', now())`, [owner])).n);
const pay = s => pg(`select amount_vnd, reason from pharmacist_earnings where session_id = $1 and kind = 'PLAN_CALL' order by reason`, [s]);
const log = (actor, s) => svc(`select public.consultation_calls($1, $2) as r`, [actor, s]).then(r => r.r);

section('đếm');
await check('AC3: dưới 60 s → trả lượt, không trả tiền dược sĩ', async () => {
  const s = await planSession(HOST);
  await call(s, HOST, 40);
  await end(s);
  assert.equal(await remaining(HOST), 4);
  assert.deepEqual(await pay(s), []);
});
await check('AC1: 3 phút → trừ 1, dược sĩ 20.000₫', async () => {
  const s = await planSession(HOST);
  await call(s, HOST, 180);
  await end(s);
  assert.equal(await remaining(HOST), 3);
  assert.deepEqual((await pay(s)).map(r => r.amount_vnd), [20000]);
});
await check('AC4: rớt mạng rồi gọi lại trong phiên → một lượt, cộng dồn thời gian', async () => {
  const s = await planSession(HOST);
  await call(s, HOST, 40, 100);
  await call(s, HOST, 40, 0);
  await end(s);
  assert.equal(await remaining(HOST), 2);
  assert.deepEqual((await pay(s)).length, 1);
});
await check('AC6: Vàng 7:30 → 1 lượt, 40.000₫; AC7: Vàng 4:00 → 20.000₫', async () => {
  const a = await planSession(GOLD);
  await call(a, GOLD, 450);
  await end(a);
  assert.deepEqual((await pay(a)).map(r => r.amount_vnd), [40000]);
  const b = await planSession(GOLD);
  await call(b, GOLD, 240);
  await end(b);
  assert.deepEqual((await pay(b)).map(r => r.amount_vnd), [20000]);
});
await check('kết thúc lại / trigger chạy lại: không trả tiền hai lần', async () => {
  const s = await planSession(HOST);
  await call(s, HOST, 120);
  await end(s);
  await pg(`select private.settle_plan_session($1)`, [s]);
  assert.equal((await pay(s)).length, 1);
});

section('gia hạn');
// Thêm lượt cho chủ nhóm để các ca dưới không phụ thuộc số còn lại của các ca trên.
await pg(`insert into call_quota_ledger (owner_id, source, entry_type, amount, grant_id, reason)
          select owner_id, 'GROUP', 'ADJUST', 10, id, 'test: thêm lượt' from call_quota_ledger
           where owner_id = $1 and entry_type = 'GRANT' and source = 'GROUP'`, [HOST]);
await check('chỉ bệnh nhân, một lần, trước khi hết giờ; trừ thêm 1 lượt', async () => {
  const before = await remaining(HOST);
  const s = await planSession(HOST);
  await openCall(s, HOST, 200);
  await fails(svc(`select public.plan_call_extend($1, $2) as r`, [PH, s]), 'only the patient');
  const r = (await svc(`select public.plan_call_extend($1, $2) as r`, [HOST, s])).r;
  assert.deepEqual([r.plan.units, r.plan.limitSeconds, r.plan.canExtend], [2, 600, false]);
  await fails(svc(`select public.plan_call_extend($1, $2) as r`, [HOST, s]), 'already extended');
  assert.equal(await remaining(HOST), before - 2);
  await pg(`update call_records set ended_at = now() where session_id = $1 and ended_at is null`, [s]);
  await end(s);
});
await check('gia hạn mà không dùng tới → trả lại lượt gia hạn', async () => {
  const before = await remaining(HOST);
  const s = await planSession(HOST);
  await openCall(s, HOST, 250);
  await svc(`select public.plan_call_extend($1, $2) as r`, [HOST, s]);
  await pg(`update call_records set ended_at = now() where session_id = $1 and ended_at is null`, [s]);
  await end(s); // 250 s ≤ 300: lượt 2 không dùng
  assert.equal(await remaining(HOST), before - 1);
  assert.equal((await pay(s)).length, 1);
});
await check('hết lượt thì không gia hạn được', async () => {
  const LOW = await seedUser('Còn một lượt');
  await sub(LOW, 'FAMILY');
  await pg(`insert into call_quota_ledger (owner_id, source, entry_type, amount, grant_id, reason)
            select owner_id, 'GROUP', 'ADJUST', -3, id, 'test' from call_quota_ledger
             where owner_id = $1 and entry_type = 'GRANT'`, [LOW]);
  const s = await planSession(LOW);
  await openCall(s, LOW, 100);
  await fails(svc(`select public.plan_call_extend($1, $2) as r`, [LOW, s]), 'no quota left');
  await pg(`update call_records set ended_at = now() where session_id = $1 and ended_at is null`, [s]);
  await end(s);
});

section('đồng hồ máy chủ');
await check('consultation_calls có plan cho phiên dùng lượt, không cho phiên trả phí', async () => {
  const s = await planSession(HOST, 30);
  await openCall(s, HOST, 100);
  const p = (await log(HOST, s)).plan;
  assert.deepEqual([p.source, p.callMinutes, p.units, p.limitSeconds, p.canExtend], ['GROUP_QUOTA', 5, 1, 300, true]);
  assert.ok(p.usedSeconds >= 99 && p.usedSeconds <= 102);
  assert.equal((await log(PH, s)).plan.canExtend, false);
  await pg(`update call_records set ended_at = now() where session_id = $1`, [s]);
  await end(s);
  const paid = (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, status) values ($1, $2, 'ACTIVE') returning id`, [HOST, PH])).id;
  assert.equal((await log(HOST, paid)).plan, null);
});

section('job mỗi phút');
await check('cuộc quá giờ bị đóng ở đúng giới hạn; phiên hết giờ kết thúc và được chốt', async () => {
  const s = await planSession(GOLD);
  await openCall(s, GOLD, 610); // giới hạn 600
  const r = (await svc(`select public.claim_plan_call_timeouts() as r`)).r;
  assert.ok(r.endedCalls.some(c => c.sessionId === s && c.tokens.includes('tok-ph') && c.tokens.includes('tok-gold')));
  const c = await pg1(`select connected_seconds from call_records where session_id = $1`, [s]);
  assert.ok(c.connected_seconds >= 599 && c.connected_seconds <= 601);
  const r2 = (await svc(`select public.claim_plan_call_timeouts() as r`)).r; // lượt sau: không còn cuộc mở → hết giờ → kết thúc phiên
  assert.ok([...r.endedSessions, ...r2.endedSessions].some(x => x.sessionId === s));
  assert.equal((await pg1(`select status from consultation_sessions where id = $1`, [s])).status, 'COMPLETED');
  assert.deepEqual((await pay(s)).map(x => x.amount_vnd), [40000]);
});
await check('không ai gọi 2 phút sau khi nhận (bệnh nhân vắng) → kết thúc, trả lượt', async () => {
  const before = await remaining(GOLD);
  const s = await planSession(GOLD, 130);
  assert.equal(await remaining(GOLD), before - 1);
  await svc(`select public.claim_plan_call_timeouts() as r`);
  assert.equal((await pg1(`select status from consultation_sessions where id = $1`, [s])).status, 'COMPLETED');
  assert.equal(await remaining(GOLD), before);
});
await check('cuộc vừa xong < 2 phút: phiên còn mở để gọi lại', async () => {
  const s = await planSession(HOST, 300);
  await call(s, HOST, 70, 30);
  await svc(`select public.claim_plan_call_timeouts() as r`);
  assert.equal((await pg1(`select status from consultation_sessions where id = $1`, [s])).status, 'ACTIVE');
});

section('rà soát');
await check('phiên đã trả phí từng phiên: không chốt theo lượt', async () => {
  const s = await planSession(HOST);
  await call(s, HOST, 120);
  await pg(`insert into payments (patient_id, session_id, amount, status, purpose, pharmacist_id, request, list_price_vnd, tier, multiplier)
    values ($1, $2, 50000, 'PAID', 'CONSULTATION', $3, '{}'::jsonb, 50000, 1, 1)`, [HOST, s, PH]);
  await end(s);
  assert.deepEqual(await pay(s), []);
});
await check('lượt đã có dòng PLAN_CALL thì quota_return không trả lại', async () => {
  const before = await remaining(HOST);
  const s = await planSession(HOST);
  await openCall(s, HOST, 250);
  await svc(`select public.plan_call_extend($1, $2) as r`, [HOST, s]);
  await pg(`update call_records set ended_at = now() + interval '100 seconds' where session_id = $1 and ended_at is null`, [s]);
  await end(s); // 350 s > 300: giữ cả hai lượt, hai dòng PLAN_CALL
  assert.equal((await pay(s)).length, 2);
  assert.equal(await remaining(HOST), before - 2);
  const n = (await svc(`select public.quota_return($1, null, 'TEST') as r`, [s])).r;
  assert.equal(n, 0);
  assert.equal(await remaining(HOST), before - 2);
});
await check('job: khoá cả dòng phiên khi quét cuộc quá giờ', async () => {
  assert.match(mig('099_plan_call_rules.sql'), /for update of s, c skip locked/);
});

section('quyền');
await check('client không gọi được các hàm mới', async () => {
  for (const f of ['plan_call_extend(uuid, uuid)', 'claim_plan_call_timeouts(timestamptz)']) {
    const r = await pg1(`select has_function_privilege('authenticated', 'public.${f}', 'execute') as a`);
    assert.equal(r.a, false, f);
  }
});

done();
