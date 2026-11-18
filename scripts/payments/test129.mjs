// Kiểm 129: harness + 082 + 083 + 096 + 097 + 098 + 099 + 120 + 127 + 129 (hai lần).
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test129.mjs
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
await db.exec(mig('120_plan_quota_session_duration.sql'));
await db.exec(mig('127_plan_quota_no_grace.sql'));
for (const run of [1, 2]) await db.exec(mig('129_plan_quota_on_match.sql'));
console.log('129 chạy hai lần: ok');

const HOST = await seedUser('Chủ nhóm', 'PATIENT', 'tok-host');
const PH = await seedPharmacist({ name: 'DS', onDuty: true, token: 'tok-ph' });
await pg(`update subscription_packages set monthly_call_quota = 20 where code = 'FAMILY'`); // đủ lượt cho mọi ca
const p = await pg1(`insert into payments (patient_id, amount, status) values ($1, 0, 'PAID') returning id`, [HOST]);
await pg(`insert into subscriptions (user_id, package, starts_at, ends_at, period, payment_id)
  values ($1, 'FAMILY', now(), now() + interval '1 month', 'MONTHLY', $2)`, [HOST, p.id]);

const planSession = async (acceptedAgo = 0) => {
  const s = (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, status, accepted_at)
    values ($1, $2, 'ACTIVE', now() - make_interval(secs => $3)) returning id`, [HOST, PH, acceptedAgo])).id;
  await svc(`select public.quota_reserve($1, $2) as r`, [HOST, s]);
  return s;
};
// caller = người gọi; joined = bên được gọi đã vào phòng; secs = giây kết nối (0 = không kết nối).
const call = (s, caller, { secs = 0, joined = secs > 0 } = {}) => pg(`insert into call_records (session_id, pharmacist_id,
  patient_id, type, caller_id, started_at, connected_at, ended_at, callee_joined_at) values ($1, $2, $3, 'VOICE', $4,
  now() - make_interval(secs => $5::int + 5), case when $5::int > 0 then now() - make_interval(secs => $5::int) end, now(),
  case when $6 then now() - make_interval(secs => $5::int) end)`, [s, PH, HOST, caller, secs, joined]);
const end = s => pg(`update consultation_sessions set status = 'COMPLETED', ended_at = now() where id = $1`, [s]);
const remaining = async () => Number((await pg1(`select coalesce(sum(remaining), 0) n from private.quota_pots($1, 'GROUP', now())`, [HOST])).n);
const pay = s => pg(`select amount_vnd from pharmacist_earnings where session_id = $1 and kind = 'PLAN_CALL'`, [s]);

section('lượt tính ngay khi bệnh nhân tham gia');
await check('bệnh nhân gọi, kết nối 10 s rồi kết thúc → giữ lượt, dược sĩ không được trả', async () => {
  const before = await remaining();
  const s = await planSession(15);
  await call(s, HOST, { secs: 10 });
  await end(s);
  assert.equal(await remaining(), before - 1);
  assert.deepEqual(await pay(s), []);
});
await check('bệnh nhân bấm gọi rồi gác ngay (không kết nối) → giữ lượt', async () => {
  const before = await remaining();
  const s = await planSession(5);
  await call(s, HOST);
  await end(s);
  assert.equal(await remaining(), before - 1);
});
await check('chỉ nhắn tin → giữ lượt (như 120)', async () => {
  const before = await remaining();
  const s = await planSession(20);
  await pg(`insert into chat_messages (session_id, sender_id, content) values ($1, $2, 'xin chào')`, [s, HOST]);
  await end(s);
  assert.equal(await remaining(), before - 1);
});
await check('kết nối 3 phút → giữ lượt, dược sĩ 20.000₫ (không đổi)', async () => {
  const before = await remaining();
  const s = await planSession(200);
  await call(s, HOST, { secs: 180 });
  await end(s);
  assert.equal(await remaining(), before - 1);
  assert.deepEqual((await pay(s)).map(x => x.amount_vnd), [20000]);
});

section('đã ghép là trừ lượt, kể cả bệnh nhân vắng');
await check('nhận xong không ai làm gì → giữ lượt, dược sĩ không được trả', async () => {
  const before = await remaining();
  const s = await planSession(400);
  await end(s);
  assert.equal(await remaining(), before - 1);
  assert.equal(await pg1(`select 1 from call_quota_ledger where session_id = $1 and entry_type = 'RETURN'`, [s]), undefined);
});
await check('dược sĩ gọi, bệnh nhân không nghe → giữ lượt', async () => {
  const before = await remaining();
  const s = await planSession(400);
  await call(s, PH);
  await end(s);
  assert.equal(await remaining(), before - 1);
});
await check('quota_return lúc phiên còn mở, chưa ai làm gì → không trả lượt 1', async () => {
  const before = await remaining();
  const s = await planSession(3);
  assert.equal((await svc(`select public.quota_return($1) as r`, [s])).r, 0);
  assert.equal(await remaining(), before - 1);
});
await check('plan_patient_engaged đã xoá', async () => {
  assert.equal((await pg1(`select to_regprocedure('private.plan_patient_engaged(uuid)') f`)).f, null);
});

await done();
