// Kiểm 104 trên PGlite: harness + 082/096/098/099/102/103, rồi 104 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test104.mjs
import { db, mig, svc, asUser, pg, pg1, fails, section, check, seedUser, seedPharmacist, done } from './harness.mjs';
import assert from 'node:assert/strict';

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
for (const run of [1, 2]) {
  try { await db.exec(mig('104_family_feature_switches.sql')); }
  catch (e) { console.log(`104 lần chạy ${run} lỗi: ${e.message}`); process.exit(1); }
}
console.log('104 chạy hai lần: ok');

const sub = async (u, pkg) => {
  const pay = await pg1(`insert into payments (patient_id, amount, status) values ($1, 0, 'PAID') returning id`, [u]);
  return pg(`insert into subscriptions (user_id, package, starts_at, ends_at, period, payment_id)
    values ($1, $2, now() - interval '1 minute', now() + interval '1 month', 'MONTHLY', $3)`, [u, pkg, pay.id]);
};
const HOST = await seedUser('Chủ nhóm');
const KID = await seedUser('Con');
const GRAN = await seedUser('Bà');
await sub(HOST, 'GOLD');
const G = (await pg1(`insert into family_groups (host_id, name) values ($1, 'Nhà') returning id`, [HOST])).id;
const join = m => pg(`insert into family_relationships (caregiver_id, patient_id, relationship, group_id)
  values ($1, $2, 'Con', $3)`, [HOST, m, G]);
await join(KID); await join(GRAN);

const set = (actor, member, feature, on) =>
  asUser(actor, `select public.set_family_feature($1, $2, $3) r`, [member, feature, on]).then(r => r[0].r);
const overview = actor => asUser(actor, `select public.family_plan_overview() r`).then(r => r[0].r);
const callSource = u => svc(`select public.consultation_call_source($1) r`, [u]).then(r => r.r);
const aiPools = u => pg1(`select private.ai_quota_pools($1) r`, [u]).then(r => r.r);

section('mặc định');
await check('AC8: chưa có dòng nào = bật cả hai', async () => {
  const o = await overview(HOST);
  assert.equal(o.members.length, 2);
  for (const m of o.members) assert.deepEqual([m.aiChat, m.planCalls], [true, true]);
  assert.equal((await callSource(KID)).memberAllowed, true);
});

section('chủ nhóm tắt');
await check('AC3: tắt PLAN_CALLS → thành viên không còn nguồn nhóm', async () => {
  await set(HOST, KID, 'PLAN_CALLS', false);
  const s = await callSource(KID);
  assert.deepEqual([s.source, s.memberAllowed], ['NONE', false]);
  assert.equal((await callSource(GRAN)).source, 'GROUP_QUOTA');
});
await check('AC7: tắt AI_CHAT → túi nhóm biến mất, báo aiBlockedByHost', async () => {
  await set(HOST, KID, 'AI_CHAT', false);
  const p = await aiPools(KID);
  assert.equal(p.aiBlockedByHost, true);
  assert.deepEqual(p.pools.map(x => x.pool), ['FREE']);
});
await check('bật lại → như cũ', async () => {
  await set(HOST, KID, 'PLAN_CALLS', true);
  assert.equal((await callSource(KID)).source, 'GROUP_QUOTA');
});

section('quyền');
await check('AC6: thành viên đổi công tắc → 42501 forbidden', async () => {
  await fails(set(KID, GRAN, 'AI_CHAT', false), 'forbidden: host only');
  await fails(set(KID, KID, 'AI_CHAT', true), 'forbidden: host only');
});
await check('thành viên không xem được tổng quan; bảng không đọc thẳng được', async () => {
  await fails(overview(KID), 'forbidden: host only');
  await fails(asUser(HOST, `select * from public.family_feature_switches`), 'permission denied');
});
await check('feature lạ → invalid', async () => {
  await fails(set(HOST, KID, 'SOMETHING', false), 'invalid: feature');
});

section('tổng quan chỉ có số');
await check('AC1/AC2: số lượt nhóm, hạn chu kỳ, túi AI, mỗi thành viên chỉ có số đếm', async () => {
  const o = await overview(HOST);
  assert.equal(typeof o.callsRemaining, 'number');
  assert.ok(o.cycleEndsAt);
  assert.equal(o.aiPool.limit, 30);
  for (const m of o.members) {
    assert.deepEqual(Object.keys(m).sort(), ['aiChat', 'aiToday', 'callsUsed', 'id', 'locked', 'name', 'planCalls']);
  }
});
await check('đếm tin AI hôm nay của thành viên từ túi nhóm', async () => {
  const r = await svc(`select public.ai_quota_reserve($1) r`, [GRAN]);
  assert.equal(r.r.pool, 'GROUP');
  const m = (await overview(HOST)).members.find(x => x.id === GRAN);
  assert.equal(Number(m.aiToday), 1);
});

section('rời nhóm');
await check('rời nhóm xoá công tắc; vào lại bắt đầu bật', async () => {
  await set(HOST, KID, 'AI_CHAT', false);
  await pg(`delete from family_relationships where patient_id = $1`, [KID]);
  assert.equal(Number((await pg1(`select count(*) n from family_feature_switches where member_id = $1`, [KID])).n), 0);
  await join(KID);
  assert.equal((await aiPools(KID)).aiBlockedByHost, false);
});

section('tổng quan sau khi nâng gói');
await check('FAMILY → GOLD giữa chu kỳ: cycleEndsAt và callsUsed chỉ tính túi mới', async () => {
  const H2 = await seedUser('Chủ 2');
  const M2 = await seedUser('Con 2');
  await sub(H2, 'FAMILY');
  const g2 = (await pg1(`insert into family_groups (host_id, name) values ($1, 'Nhà 2') returning id`, [H2])).id;
  await pg(`insert into family_relationships (caregiver_id, patient_id, relationship, group_id) values ($1, $2, 'Con', $3)`, [H2, M2, g2]);
  const PHx = await seedPharmacist({ name: 'DS x', onDuty: true });
  const mk = async () => (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, status)
    values ($1, $2, 'ACTIVE') returning id`, [M2, PHx])).id;
  await svc(`select public.quota_reserve($1, $2) r`, [M2, await mk()]); // trừ ở túi FAMILY cũ
  await sub(H2, 'GOLD');
  await svc(`select public.quota_reserve($1, $2) r`, [M2, await mk()]); // trừ ở túi GOLD mới
  const o = await overview(H2);
  const src = await callSource(H2);
  assert.equal(new Date(o.cycleEndsAt).getTime(), new Date(src.groupCycleEndsAt).getTime());
  assert.equal(o.callsRemaining, 5);
  assert.equal(Number(o.members[0].callsUsed), 1);
});

section('gia hạn sau khi tắt PLAN_CALLS');
const PH = await seedPharmacist({ name: 'DS', onDuty: true });
const sess = async u => (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, status)
  values ($1, $2, 'ACTIVE') returning id`, [u, PH])).id;
const canExtend = (u, s) => svc(`select public.consultation_calls($1, $2) r`, [u, s]).then(r => r.r.plan.canExtend);
await check('tắt giữa phiên: canExtend false, plan_call_extend bị chặn; bật lại thì được', async () => {
  const s = await sess(KID);
  await svc(`select public.quota_reserve($1, $2) r`, [KID, s]);
  assert.equal(await canExtend(KID, s), true);
  await set(HOST, KID, 'PLAN_CALLS', false);
  assert.equal(await canExtend(KID, s), false);
  await fails(svc(`select public.plan_call_extend($1, $2) r`, [KID, s]), 'member not allowed');
  await set(HOST, KID, 'PLAN_CALLS', true);
  assert.equal(await canExtend(KID, s), true);
});
await check('quota_reserve từ chối thành viên đang bị tắt', async () => {
  await set(HOST, KID, 'PLAN_CALLS', false);
  await fails(svc(`select public.quota_reserve($1, $2) r`, [KID, await sess(KID)]), 'member not allowed');
  await set(HOST, KID, 'PLAN_CALLS', true);
});

section('gói riêng, lượt thử, sai người');
await check('thành viên có gói riêng bị tắt vẫn giữ lượt gọi và túi AI của mình', async () => {
  const M3 = await seedUser('Con gói riêng');
  await sub(M3, 'GOLD');
  await join(M3);
  await set(HOST, M3, 'PLAN_CALLS', false);
  await set(HOST, M3, 'AI_CHAT', false);
  const s = await callSource(M3);
  assert.equal(s.source, 'GROUP_QUOTA');
  assert.equal((await svc(`select public.quota_reserve($1, $2) r`, [M3, await sess(M3)])).r.ownerId, M3);
  assert.ok((await aiPools(M3)).pools.some(p => p.pool === 'OWN'));
});
await check('thành viên Miễn phí còn lượt thử vẫn gọi được khi bị tắt', async () => {
  const M4 = await seedUser('Con thử');
  await join(M4);
  await pg(`update users set phone = '84900000201' where id = $1`, [M4]);
  await set(HOST, M4, 'PLAN_CALLS', false);
  const r = (await svc(`select public.quota_reserve($1, $2) r`, [M4, await sess(M4)])).r;
  assert.equal(r.source, 'TRIAL');
});
await check('chủ nhóm đặt cho chính mình hoặc người ngoài nhóm → 42501', async () => {
  const OUT = await seedUser('Người ngoài');
  await fails(set(HOST, HOST, 'AI_CHAT', false), 'forbidden: host only');
  await fails(set(HOST, OUT, 'AI_CHAT', false), 'forbidden: host only');
});

done();
