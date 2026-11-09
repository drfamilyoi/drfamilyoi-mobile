// Kiểm 102 trên PGlite: harness + 082 + 096 + 102 (hai lần).
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node ../ai/test102.mjs
import { db, mig, svc, asUser, pg, pg1, fails, invisible, section, check, seedUser, done } from '../payments/harness.mjs';
import assert from 'node:assert/strict';

await db.exec(mig('082_consultation_payments.sql'));
await db.exec(mig('096_subscription_plans.sql'));
for (const run of [1, 2]) await db.exec(mig('102_ai_chat_quota.sql'));
console.log('102 chạy hai lần: ok');

const sub = async (user, pkg) => {
  const pay = await pg1(`insert into payments (patient_id, amount, status) values ($1, 0, 'PAID') returning id`, [user]);
  return pg1(`insert into subscriptions (user_id, package, starts_at, ends_at, period, payment_id)
     values ($1, $2, now() - interval '1 minute', now() + interval '1 month', 'MONTHLY', $3) returning id`, [user, pkg, pay.id]);
};
const group = async (host, ...members) => {
  const g = (await pg1(`insert into family_groups (host_id, name) values ($1, 'Nhà') returning id`, [host])).id;
  for (const m of members) await pg(`insert into family_relationships (caregiver_id, patient_id, relationship, group_id)
    values ($1, $2, 'Con', $3)`, [host, m, g]);
  return g;
};
// Thời điểm cố định giữa trưa giờ VN, để "hôm nay" không lệch khi test chạy sát nửa đêm.
const NOON = (await pg1(`select (date_trunc('day', now() at time zone 'Asia/Ho_Chi_Minh') + interval '12 hours')
  at time zone 'Asia/Ho_Chi_Minh' as t`)).t;
const at = (offset = '0 seconds') => pg1(`select ($1::timestamptz + $2::interval) as t`, [NOON, offset]).then(r => r.t);
const reserveAt = async (u, offset) => (await pg1(`select private.ai_quota_reserve_at($1, $2) as r`, [u, await at(offset)])).r;
const viewAt = async (u, offset) => (await pg1(`select private.ai_quota_view($1, $2) as r`, [u, await at(offset)])).r;
const spend = async (u, n, offset) => { for (let i = 0; i < n; i++) assert.equal((await reserveAt(u, offset)).allowed, true); };
const ms = t => new Date(t).getTime();

section('Miễn phí: 5 tin / 7 ngày cuộn');
const FREE = await seedUser('Miễn phí');
await check('chưa gửi tin nào: 5/5, chưa có giờ đặt lại', async () => {
  const v = await viewAt(FREE);
  assert.deepEqual([v.plan, v.upgradeTo, v.own.pool, v.own.limit, v.own.remaining, v.own.period, v.own.resetsAt, v.group],
    ['FREE', 'FAMILY', 'FREE', 5, 5, 'WEEK', null, null]);
});
await check('AC3: 5 tin được, tin thứ 6 bị từ chối, đặt lại 7 ngày sau tin đầu', async () => {
  const first = await reserveAt(FREE);
  assert.deepEqual([first.allowed, first.pool, first.remaining, first.period], [true, 'FREE', 4, 'WEEK']);
  assert.equal(ms(first.resetsAt), ms(await at('7 days')));
  await spend(FREE, 4, '1 day');
  const no = await reserveAt(FREE, '2 days');
  assert.deepEqual([no.allowed, no.usageId, no.remaining, no.upgradeTo], [false, null, 0, 'FAMILY']);
  assert.equal(ms(no.resetsAt), ms(await at('7 days')));
});
await check('AC8: đúng 7 ngày sau tin đầu → cửa sổ mới, tin này mở nó', async () => {
  assert.equal((await reserveAt(FREE, '6 days 23 hours')).allowed, false);
  const r = await reserveAt(FREE, '7 days');
  assert.deepEqual([r.allowed, r.remaining], [true, 4]);
  assert.equal(ms(r.resetsAt), ms(await at('14 days')));
});

section('trả lại khi Gemini lỗi');
await check('AC12: trả lại → không tính; gọi lại vô hại', async () => {
  const U = await seedUser('Trả lại');
  const r = await reserveAt(U);
  assert.equal((await svc(`select public.ai_quota_return($1) as ok`, [r.usageId])).ok, true);
  assert.equal((await svc(`select public.ai_quota_return($1) as ok`, [r.usageId])).ok, false);
  assert.equal((await viewAt(U)).own.remaining, 5);
});

section('gói trả phí: theo ngày, đổi gói');
await check('AC9: hết 5 tin Miễn phí rồi mua Gia đình → đủ 15 hôm nay', async () => {
  const U = await seedUser('Nâng từ Free');
  await spend(U, 5);
  assert.equal((await reserveAt(U)).allowed, false);
  await sub(U, 'FAMILY');
  const r = await reserveAt(U);
  assert.deepEqual([r.allowed, r.pool, r.limit, r.remaining, r.period, r.plan, r.upgradeTo],
    [true, 'OWN', 15, 14, 'DAY', 'FAMILY', 'GOLD']);
});
await check('AC10: dùng hết 15 rồi nâng Vàng → hạn mức 30, còn 15', async () => {
  const U = await seedUser('Nâng Vàng');
  await sub(U, 'FAMILY');
  await spend(U, 15);
  const no = await reserveAt(U);
  assert.equal(no.allowed, false);
  assert.equal(ms(no.resetsAt), ms(await at('12 hours')));   // 00:00 VN hôm sau
  await sub(U, 'GOLD');
  const v = await viewAt(U);
  assert.deepEqual([v.plan, v.upgradeTo, v.own.limit, v.own.remaining], ['GOLD', null, 30, 15]);
});
await check('AC8: 00:00 VN → đủ hạn mức ngày mới', async () => {
  const U = await seedUser('Qua đêm');
  await sub(U, 'FAMILY');
  await spend(U, 15);
  assert.equal((await reserveAt(U, '11 hours 59 minutes')).allowed, false);
  const r = await reserveAt(U, '12 hours');
  assert.deepEqual([r.allowed, r.remaining], [true, 14]);
});
await check('AC11: đã gửi 10 tin trả phí, gói hết hiệu lực → cửa sổ Miễn phí mới, còn 4', async () => {
  const U = await seedUser('Hạ gói');
  const s = await sub(U, 'FAMILY');
  await spend(U, 10);
  await pg(`update subscriptions set cancelled_at = now() where id = $1`, [s.id]);
  const r = await reserveAt(U);
  assert.deepEqual([r.allowed, r.pool, r.remaining, r.period], [true, 'FREE', 4, 'WEEK']);
});

section('nhóm gia đình');
const HOST = await seedUser('Chủ nhóm Vàng'), M_FAM = await seedUser('Thành viên có gói Gia đình'),
  M_FREE = await seedUser('Thành viên Miễn phí');
await sub(HOST, 'GOLD'); await sub(M_FAM, 'FAMILY');
await group(HOST, M_FAM, M_FREE);
await check('chủ nhóm: chỉ có túi nhóm (không cộng thêm gói riêng)', async () => {
  const v = await viewAt(HOST);
  assert.deepEqual([v.isHost, v.own, v.group.limit, v.group.remaining, v.group.hostPlan], [true, null, 30, 30, 'GOLD']);
  const r = await reserveAt(HOST);
  assert.deepEqual([r.pool, r.remaining], ['GROUP', 29]);
});
await check('AC17: tin thứ 16 của thành viên có gói Gia đình lấy từ túi nhóm', async () => {
  await spend(M_FAM, 15);
  const r = await reserveAt(M_FAM);
  assert.deepEqual([r.allowed, r.pool, r.limit, r.remaining], [true, 'GROUP', 30, 28]);
  const v = await viewAt(M_FAM);
  assert.deepEqual([v.own.pool, v.own.remaining, v.own.limit, v.group.remaining], ['OWN', 0, 15, 28]);
});
await check('AC18: thành viên Miễn phí lấy thẳng túi nhóm, 5/tuần không bị đụng', async () => {
  const r = await reserveAt(M_FREE);
  assert.deepEqual([r.pool, r.remaining], ['GROUP', 27]);
  const v = await viewAt(M_FREE);
  assert.equal(v.own, null);
  assert.equal(Number((await pg1(`select count(*) n from ai_quota_windows where owner_id = $1`, [M_FREE])).n), 0);
});
await check('AC19: cả nhóm dùng hết 30 → 429 tới 00:00, thành viên Miễn phí không lùi về 5/tuần', async () => {
  await spend(HOST, 27);
  for (const u of [HOST, M_FAM, M_FREE]) {
    const no = await reserveAt(u);
    assert.equal(no.allowed, false, u);
    assert.equal(ms(no.resetsAt), ms(await at('12 hours')));
  }
  assert.equal((await reserveAt(M_FREE)).upgradeTo, 'FAMILY');
});
await check('AC20: chủ nhóm tắt AI → thành viên chỉ còn gói của mình, không gói thì Miễn phí', async () => {
  await pg(`create or replace function private.family_feature_allowed(p_member uuid, p_feature text)
    returns boolean language sql stable set search_path = '' as $$ select false $$`);
  try {
    const v = await viewAt(M_FREE);
    assert.deepEqual([v.aiBlockedByHost, v.own.pool, v.own.remaining, v.group], [true, 'FREE', 5, null]);
    const r = await reserveAt(M_FREE);
    assert.deepEqual([r.allowed, r.pool, r.remaining], [true, 'FREE', 4]);
    const f = await viewAt(M_FAM);
    assert.deepEqual([f.aiBlockedByHost, f.own.pool, f.group], [true, 'OWN', null]);
  } finally {
    await pg(`create or replace function private.family_feature_allowed(p_member uuid, p_feature text)
      returns boolean language sql stable set search_path = '' as $$ select true $$`);
  }
});
await check('nhóm của chủ nhóm Miễn phí không có túi chung', async () => {
  const H = await seedUser('Chủ Free'), M = await seedUser('TV nhóm Free');
  await group(H, M);
  const v = await viewAt(M);
  assert.deepEqual([v.own.pool, v.group, v.isHost], ['FREE', null, false]);
  assert.equal((await viewAt(H)).isHost, false);
});

await check('lập nhóm giữa ngày không sinh thêm hạn mức: túi nhóm là bộ đếm OWN của chủ nhóm', async () => {
  const H = await seedUser('Vàng một mình rồi lập nhóm'), M = await seedUser('TV vào sau');
  await sub(H, 'GOLD');
  await spend(H, 10);                                   // chưa có nhóm: trừ OWN
  assert.equal((await viewAt(H)).own.remaining, 20);
  await group(H, M);                                    // lập nhóm
  const v = await viewAt(H);
  assert.deepEqual([v.isHost, v.own, v.group.remaining], [true, null, 20]);   // không phải 30 mới
  const r = await reserveAt(M);
  assert.deepEqual([r.pool, r.remaining], ['GROUP', 19]);
  assert.deepEqual((await pg(`select pool, used from ai_quota_windows where owner_id = $1`, [H])).map(x => [x.pool, x.used]),
    [['OWN', 11]]);                                     // một bộ đếm duy nhất
});

section('đồng thời');
await check('20 tin gửi cùng lúc trên tài khoản Miễn phí: đúng 5 được', async () => {
  const U = await seedUser('Nhiều máy');
  const rs = await Promise.all(Array.from({ length: 20 }, () => svc(`select public.ai_quota_reserve($1) as r`, [U])));
  assert.equal(rs.filter(x => x.r.allowed).length, 5);
  const w = await pg(`select used from ai_quota_windows where owner_id = $1`, [U]);
  assert.deepEqual(w.map(x => x.used), [5]);   // một cửa sổ, không vượt
});
await check('nhóm: chủ nhóm + 2 thành viên gửi xen kẽ 40 tin → đúng 30 từ túi nhóm', async () => {
  const H = await seedUser('Chủ V2'), A = await seedUser('A'), B = await seedUser('B');
  await sub(H, 'GOLD'); await group(H, A, B);
  const users = Array.from({ length: 40 }, (_, i) => [H, A, B][i % 3]);
  const rs = await Promise.all(users.map(u => svc(`select public.ai_quota_reserve($1) as r`, [u])));
  assert.equal(rs.filter(x => x.r.allowed).length, 30);
  assert.deepEqual((await pg(`select used from ai_quota_windows where owner_id = $1`, [H])).map(x => x.used), [30]);
});

section('quyền');
await check('client không gọi được reserve/return, không thấy hai bảng', async () => {
  await fails(asUser(FREE, `select public.ai_quota_reserve($1)`, [FREE]), 'permission denied');
  await fails(asUser(FREE, `select public.ai_quota_return(gen_random_uuid())`), 'permission denied');
  await invisible(FREE, 'ai_quota_windows');
  await invisible(FREE, 'ai_quota_usage');
});
await check('my_ai_quota chỉ của chính mình', async () => {
  const r = (await asUser(M_FAM, `select public.my_ai_quota() as r`))[0].r;
  assert.deepEqual([r.plan, r.own.pool, r.group.hostPlan], ['FAMILY', 'OWN', 'GOLD']);
  assert.equal((await asUser(null, `select public.my_ai_quota() as r`))[0].r, null);
});

done();
