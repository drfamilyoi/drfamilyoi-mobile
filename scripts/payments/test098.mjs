// Kiểm 098 trên PGlite: harness + 082 + 096 + 098 (hai lần).
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test098.mjs
import { db, mig, svc, asUser, pg, pg1, fails, section, check, seedUser, seedPharmacist, done } from './harness.mjs';
import assert from 'node:assert/strict';

await db.exec(mig('082_consultation_payments.sql'));
await db.exec(mig('096_subscription_plans.sql'));
for (const run of [1, 2]) await db.exec(mig('098_call_quota_ledger.sql'));
console.log('098 chạy hai lần: ok');

const HOST = await seedUser('Chủ nhóm'), MEM = await seedUser('Thành viên'), SOLO = await seedUser('Một mình');
const PH = await seedPharmacist({ name: 'DS', onDuty: true });
const group = (await pg1(`insert into family_groups (host_id, name) values ($1, 'Nhà') returning id`, [HOST])).id;
await pg(`insert into family_relationships (caregiver_id, patient_id, relationship, group_id) values ($1, $2, 'Con', $3)`,
  [HOST, MEM, group]);
const sub = async (user, pkg, start = `now()`, len = `interval '1 month'`) => {
  // subscriptions.payment_id not null (060): mỗi gói cần một dòng payments (harness không đi qua cổng thanh toán).
  const pay = await pg1(`insert into payments (patient_id, amount, status) values ($1, 0, 'PAID') returning id`, [user]);
  return pg1(`insert into subscriptions (user_id, package, starts_at, ends_at, period, payment_id)
     values ($1, $2, ${start}, ${start} + ${len}, $3, $4) returning id`, [user, pkg, len.includes('year') ? 'YEARLY' : 'MONTHLY', pay.id]);
};
const session = async patient => (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, status)
  values ($1, $2, 'ACTIVE') returning id`, [patient, PH])).id;
const source = u => svc(`select public.consultation_call_source($1) as r`, [u]).then(r => r.r);
const reserve = (u, s, unit = 1) => svc(`select public.quota_reserve($1, $2, $3::smallint) as r`, [u, s, unit]).then(r => r.r);
const balance = async owner => Number((await pg1(`select coalesce(sum(remaining), 0) n from private.quota_pots($1, 'GROUP', now())`, [owner])).n);

section('cấp theo tháng');
await sub(HOST, 'FAMILY');
await check('AC1: mua Gia đình → GRANT +4, số dư 4', async () => {
  const g = await pg(`select amount from call_quota_ledger where owner_id = $1 and entry_type = 'GRANT' and source = 'GROUP'`, [HOST]);
  assert.deepEqual(g.map(r => r.amount), [4]);
  assert.equal(await balance(HOST), 4);
});
await check('thành viên dùng chung số dư của chủ nhóm', async () => {
  const s = await source(MEM);
  assert.deepEqual([s.source, s.groupRemaining, s.ownerId, s.maxCallMinutes, s.memberAllowed], ['GROUP_QUOTA', 4, HOST, 5, true]);
});
await check('đọc lại không cấp thêm', async () => {
  await source(HOST); await source(MEM);
  assert.equal(await balance(HOST), 4);
});
await check('người không nhóm, không gói: NONE', async () => assert.equal((await source(SOLO)).source, 'NONE'));

section('trừ và trả');
const s1 = await session(MEM);
await check('trừ 1 lượt, ghi vào phiên', async () => {
  const r = await reserve(MEM, s1);
  assert.deepEqual([r.source, r.remaining], ['GROUP_QUOTA', 3]);
  const s = await pg1(`select call_source, call_minutes from consultation_sessions where id = $1`, [s1]);
  assert.deepEqual([s.call_source, s.call_minutes], ['GROUP_QUOTA', 5]);
});
await check('trừ lại cùng phiên: không trừ thêm', async () => {
  await reserve(MEM, s1);
  assert.equal(await balance(HOST), 3);
});
await check('AC5: trả lại → RETURN +1 cùng phiên, hai lần vẫn một dòng', async () => {
  await svc(`select public.quota_return($1) as n`, [s1]);
  await svc(`select public.quota_return($1) as n`, [s1]);
  const r = await pg(`select amount from call_quota_ledger where session_id = $1 and entry_type = 'RETURN'`, [s1]);
  assert.deepEqual(r.map(x => x.amount), [1]);
  assert.equal(await balance(HOST), 4);
});
await check('AC4: hết lượt thì từ chối, không bao giờ âm', async () => {
  for (let i = 0; i < 4; i++) await reserve(MEM, await session(MEM));
  await fails(reserve(HOST, await session(HOST)), 'no quota left');
  assert.equal(await balance(HOST), 0);
});

section('hết chu kỳ, nâng gói, năm');
await check('AC3: hết chu kỳ → EXPIRE số còn lại, chu kỳ mới đúng bằng hạn mức', async () => {
  const OWN = await seedUser('Chủ 2');
  await sub(OWN, 'FAMILY', `now()`, `interval '1 year'`);
  const pot0 = await pg1(`select id from call_quota_ledger where owner_id = $1 and entry_type = 'GRANT'`, [OWN]);
  await pg(`insert into call_quota_ledger (owner_id, source, entry_type, amount, grant_id, session_id, member_id, unit, reason)
            values ($1, 'GROUP', 'ADJUST', -2, $2, null, $1, null, 'test: dùng 2 lượt')`, [OWN, pot0.id]);
  // Một tháng sau: chu kỳ 0 đã hết, chu kỳ 1 bắt đầu.
  const later = `now() + interval '1 month 1 day'`;
  await pg(`select private.quota_grant_cycle($1, ${later})`, [OWN]);
  const left = await pg1(`select coalesce(sum(remaining), 0)::int n from private.quota_pots($1, 'GROUP', ${later})`, [OWN]);
  assert.equal(left.n, 4);
  const exp = await pg(`select amount, reason from call_quota_ledger where grant_id = $1 and entry_type = 'EXPIRE'`, [pot0.id]);
  assert.deepEqual(exp.map(r => [r.amount, r.reason]), [[-2, 'CYCLE_END']]);
  // Chạy lại: không cấp, không ghi EXPIRE thêm.
  await pg(`select private.quota_grant_cycle($1, ${later})`, [OWN]);
  assert.equal(Number((await pg1(`select count(*) n from call_quota_ledger where owner_id = $1`, [OWN])).n), 4);
});
await check('AC2: gói năm cấp từng tháng, không bao giờ 48', async () => {
  const OWN = await seedUser('Chủ 3');
  await sub(OWN, 'GOLD', `now()`, `interval '1 year'`);
  const g = await pg(`select amount from call_quota_ledger where owner_id = $1 and entry_type = 'GRANT'`, [OWN]);
  assert.deepEqual(g.map(r => r.amount), [6]);
});
await check('nâng Gia đình → Vàng giữa chu kỳ: hết số cũ, cấp đủ 6, 10 phút', async () => {
  const OWN = await seedUser('Chủ 4');
  await sub(OWN, 'FAMILY');
  await sub(OWN, 'GOLD');
  const s = await source(OWN);
  assert.deepEqual([s.groupRemaining, s.maxCallMinutes, s.priorityMatching, s.package], [6, 10, true, 'GOLD']);
  const exp = await pg(`select amount, reason from call_quota_ledger where owner_id = $1 and entry_type = 'EXPIRE'`, [OWN]);
  assert.deepEqual(exp.map(r => [r.amount, r.reason]), [[-4, 'REPLACED']]);
});
await check('AC6: huỷ gói — số còn lại dùng tới hết chu kỳ, không cấp chu kỳ mới', async () => {
  const OWN = await seedUser('Chủ 5');
  const sid = (await sub(OWN, 'FAMILY')).id;
  await pg(`update subscriptions set cancelled_at = now() where id = $1`, [sid]);
  assert.equal((await source(OWN)).groupRemaining, 4);
});

section('lượt gọi thử');
await check('xác minh số → 3 lượt thử, 30 ngày, dùng trước lượt nhóm', async () => {
  await pg(`update users set phone = '84900000101' where id = $1`, [MEM]);
  const s = await source(MEM);
  assert.deepEqual([s.source, s.trialRemaining, s.maxCallMinutes], ['TRIAL', 3, 5]);
  const r = await reserve(MEM, await session(MEM));
  assert.equal(r.source, 'TRIAL');
});
await check('một số chỉ một lần trọn đời, kể cả tài khoản mới', async () => {
  await pg(`update users set phone = null where id = $1`, [MEM]);
  const NEW = await seedUser('Tài khoản mới');
  await pg(`update users set phone = '84900000101' where id = $1`, [NEW]);
  assert.equal((await source(NEW)).trialRemaining, 0);
  await pg(`update users set phone = '84900000102' where id = $1`, [MEM]); // đổi số khác: cũng không cấp lại
  assert.equal(Number((await pg1(`select count(*) n from call_quota_ledger where owner_id = $1 and source = 'TRIAL'
    and entry_type = 'GRANT'`, [MEM])).n), 1);
});
await check('lượt thử hết hạn sau 30 ngày', async () => {
  const OLD = await seedUser('Thử cũ');
  await pg(`update users set phone = '84900000103' where id = $1`, [OLD]);
  await pg(`update call_quota_ledger set cycle_start = now() - interval '31 days', cycle_end = now() - interval '1 day'
            where owner_id = $1 and source = 'TRIAL'`, [OLD]);
  assert.equal((await source(OLD)).trialRemaining, 0);
});

section('quyền');
await check('client đọc được dòng của mình, không ghi được', async () => {
  const mine = await asUser(HOST, `select count(*)::int n from call_quota_ledger`);
  assert.ok(mine[0].n > 0);
  const other = await asUser(SOLO, `select count(*)::int n from call_quota_ledger`);
  assert.equal(other[0].n, 0);
  await fails(asUser(HOST, `insert into call_quota_ledger (owner_id, source, entry_type, amount, cycle_start, cycle_end)
    values ($1, 'GROUP', 'GRANT', 99, now(), now() + interval '1 day')`, [HOST]), 'permission denied');
  await fails(asUser(HOST, `select public.quota_reserve($1, $2)`, [HOST, s1]), 'permission denied');
});
await check('my_call_quota cho chính mình', async () => {
  const r = await asUser(MEM, `select public.my_call_quota() as r`);
  assert.equal(r[0].r.ownerId, undefined);
  assert.equal(typeof r[0].r.groupRemaining, 'number');
});
await check('AC7: Admin xem sổ của một chủ nhóm', async () => {
  const ADMIN = await seedUser('Admin', 'ADMIN');
  const r = (await svc(`select public.admin_call_quota_ledger($1, $2) as r`, [ADMIN, HOST])).r;
  assert.ok(r.entries.length >= 6);
  assert.ok(r.entries.every(e => e.entryType && e.createdAt));
  await fails(svc(`select public.admin_call_quota_ledger($1, $2) as r`, [HOST, HOST]), 'admin');
});

section('sửa theo review');
await check('1: thành viên tự mua gói thì dùng gói của mình', async () => {
  const M2 = await seedUser('Thành viên có gói');
  await pg(`insert into family_relationships (caregiver_id, patient_id, relationship, group_id) values ($1, $2, 'Con', $3)`, [HOST, M2, group]);
  assert.equal((await source(M2)).ownerId, HOST);
  await sub(M2, 'GOLD');
  const s = await source(M2);
  assert.deepEqual([s.ownerId, s.groupRemaining, s.package], [M2, 6, 'GOLD']);
});
await check('2: cuộc gọi đã kết nối từ 60 giây thì không trả lượt', async () => {
  const U = await seedUser('Gọi đủ 60s'); await sub(U, 'FAMILY');
  const s = await session(U); await reserve(U, s);
  await pg(`insert into call_records (session_id, pharmacist_id, patient_id, type, connected_at, ended_at)
            values ($1, $2, $3, 'VOICE', now() - interval '5 min', now())`, [s, PH, U]);
  assert.equal((await svc(`select public.quota_return($1) as n`, [s])).n, 0);
  assert.equal(await balance(U), 3);
});
await check('3: túi của gói Vàng đã huỷ vẫn giữ 10 phút', async () => {
  const U = await seedUser('Vàng rồi huỷ');
  const id = (await sub(U, 'GOLD')).id;
  await pg(`update subscriptions set cancelled_at = now() where id = $1`, [id]);
  assert.equal((await source(U)).maxCallMinutes, 10);
  const r = await reserve(U, await session(U));
  assert.equal(r.callMinutes, 10);
});
await check('4: phiên đã đóng hoặc đã trả tiền thì không trừ lượt', async () => {
  const U = await seedUser('Phiên sai'); await sub(U, 'FAMILY');
  const done_ = await session(U);
  await pg(`update consultation_sessions set status = 'COMPLETED' where id = $1`, [done_]);
  await fails(reserve(U, done_), 'not open');
  const paid = await session(U);
  await pg(`insert into payments (patient_id, amount, status, session_id, purpose, pharmacist_id, request, list_price_vnd, tier, multiplier) values ($1, 0, 'PAID', $2, 'CONSULTATION', '${PH}', '{}'::jsonb, 50000, 1, 1)`, [U, paid]);
  await fails(reserve(U, paid), 'already paid');
  assert.equal(await balance(U), 4);
});
await check('5-7: trial_phones khoá, quota_member_allowed không gọi được, fk phiên không set null', async () => {
  await fails(asUser(HOST, `select * from private.trial_phones`), 'permission denied');
  await fails(asUser(HOST, `select private.quota_member_allowed($1, $1)`, [HOST]), 'permission denied');
  const fk = await pg1(`select confdeltype from pg_constraint where conname = 'call_quota_ledger_session_id_fkey'`);
  assert.equal(fk.confdeltype, 'a');
});
await check('8: quota_grant_cycle khoá hàng chủ túi (cùng khoá với quota_reserve)', async () => {
  const f = await pg1(`select prosrc from pg_proc where proname = 'quota_grant_cycle'`);
  assert.match(f.prosrc, /from public\.users where id = p_owner for update/); // PGlite một kết nối: không dựng được cuộc đua
});

section('quota_return chỉ chặn lượt 1');
const call = (s, u, secs) => pg(`insert into call_records (session_id, pharmacist_id, patient_id, type, connected_at, ended_at)
  values ($1, $2, $3, 'VOICE', now() - interval '1 hour', now() - interval '1 hour' + ($4 || ' seconds')::interval)`, [s, PH, u, String(secs)]);
const ret = (s, unit, why) => svc(`select public.quota_return($1, $2::smallint, $3) as n`, [s, unit, why ?? 'T']).then(r => r.n);
await check('lượt 1 + 2, gọi 90 s: trả lượt 2 được (1), lượt 1 thì không (0)', async () => {
  const U = await seedUser('Hai lượt'); await sub(U, 'FAMILY');
  const s = await session(U); await reserve(U, s, 1); await reserve(U, s, 2);
  await call(s, U, 90);
  assert.equal(await ret(s, 2, 'EXTENSION_UNUSED'), 1);
  assert.equal(await ret(s, 1), 0);
  assert.equal(await balance(U), 3);
});
await check('hai cuộc 40 s cộng lại 80 s: lượt 1 không được trả', async () => {
  const U = await seedUser('Hai cuộc'); await sub(U, 'FAMILY');
  const s = await session(U); await reserve(U, s, 1);
  await call(s, U, 40); await call(s, U, 40);
  assert.equal(await ret(s, 1), 0);
});
await check('p_unit null với cuộc 90 s: chỉ lượt 2 được trả', async () => {
  const U = await seedUser('Null unit'); await sub(U, 'FAMILY');
  const s = await session(U); await reserve(U, s, 1); await reserve(U, s, 2);
  await call(s, U, 90);
  assert.equal(await ret(s, null), 1);
  const r = await pg(`select unit from call_quota_ledger where session_id = $1 and entry_type = 'RETURN'`, [s]);
  assert.deepEqual(r.map(x => x.unit), [2]);
});

done();
