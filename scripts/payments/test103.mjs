// Kiểm 103 trên PGlite: harness + 082 + 083 + 084 + 096 + 098 + 099, rồi 103 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test103.mjs
// PGlite chỉ có một kết nối nên không dựng được hai lần bấm Nhận cùng lúc: kiểm khoá hàng trong mã hàm, và lần
// bấm thứ hai (tuần tự) nhận 'already taken'. Cuộc đua thật kiểm trên live sau khi chạy 103.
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
for (const run of [1, 2]) {
  try { await db.exec(mig('103_plan_quick_match.sql')); }
  catch (e) { console.log(`103 lần chạy ${run} lỗi: ${e.message}`); process.exit(1); }
}
console.log('103 chạy hai lần: ok');

const sub = async (u, pkg) => {
  const pay = await pg1(`insert into payments (patient_id, amount, status) values ($1, 0, 'PAID') returning id`, [u]);
  return pg(`insert into subscriptions (user_id, package, starts_at, ends_at, period, payment_id)
    values ($1, $2, now(), now() + interval '1 month', 'MONTHLY', $3)`, [u, pkg, pay.id]);
};
const PH1 = await seedPharmacist({ name: 'DS 1', onDuty: true, token: 'tok-ph1' });
const PH2 = await seedPharmacist({ name: 'DS 2', onDuty: true, token: 'tok-ph2' });
const OFF = await seedPharmacist({ name: 'DS ngoài ca', onDuty: false, token: 'tok-off' });
const SUSP = await seedPharmacist({ name: 'DS tạm ngưng', onDuty: true, suspended: true, token: 'tok-susp' });
const HOST = await seedUser('Chủ nhóm', 'PATIENT', 'tok-host');
const MEM = await seedUser('Thành viên', 'PATIENT', 'tok-mem');
const SOLO = await seedUser('Không lượt');
await sub(HOST, 'FAMILY');
const group = (await pg1(`insert into family_groups (host_id, name) values ($1, 'Nhà') returning id`, [HOST])).id;
await pg(`insert into family_relationships (caregiver_id, patient_id, relationship, group_id) values ($1, $2, 'Con', $3)`,
  [HOST, MEM, group]);

const create = u => svc(`select public.plan_call_create($1) as r`, [u]).then(r => r.r);
const detail = (u, id) => svc(`select public.plan_call_detail($1, $2) as r`, [u, id]).then(r => r.r);
const cancel = (u, id) => svc(`select public.plan_call_cancel($1, $2) as r`, [u, id]).then(r => r.r);
const pending = ph => svc(`select public.plan_call_pending($1) as r`, [ph]).then(r => r.r.items);
const accept = (ph, id) => svc(`select public.plan_call_accept($1, $2) as r`, [ph, id]).then(r => r.r);
const reject = (ph, id) => svc(`select public.plan_call_reject($1, $2) as r`, [ph, id]).then(r => r.r);
const source = u => svc(`select public.consultation_call_source($1) as r`, [u]).then(r => r.r);
const ledger = owner => pg(`select entry_type, amount from call_quota_ledger where owner_id = $1 and entry_type <> 'GRANT'
  order by created_at`, [owner]);
const balance = async owner => Number((await pg1(`select coalesce(sum(remaining), 0) n from private.quota_pots($1, 'GROUP', now())`, [owner])).n);
const age = (id, secs) => pg(`update plan_call_requests set created_at = created_at - make_interval(secs => $2),
  expires_at = expires_at - make_interval(secs => $2) where id = $1`, [id, secs]);

section('ba cờ của gói Vàng');
await check('AC6: ba cột đã bỏ, consultation_call_source không còn trả hai cờ', async () => {
  const c = await pg(`select column_name from information_schema.columns where table_name = 'subscription_packages'
    and column_name in ('priority_matching', 'can_choose_pharmacist', 'session_summary')`);
  assert.equal(c.length, 0);
  const s = await source(HOST);
  assert.equal('priorityMatching' in s, false);
  assert.equal('canChoosePharmacist' in s, false);
  assert.deepEqual([s.source, s.groupRemaining, s.ownRemaining], ['GROUP_QUOTA', 4, 4]);
});

section('gửi yêu cầu');
let req;
await check('AC2: gửi → OPEN 3 phút, push tới mọi dược sĩ đang trong ca (không ngoài ca, không tạm ngưng)', async () => {
  req = await create(MEM);
  assert.equal(req.status, 'OPEN');
  assert.ok(req.remainingSeconds > 170 && req.remainingSeconds <= 180);
  assert.deepEqual([...req.pharmacistTokens].sort(), ['tok-ph1', 'tok-ph2']);
  assert.equal(req.source, 'GROUP_QUOTA');
});
await check('gửi lại khi đang chờ: trả đúng yêu cầu cũ, không tạo thêm, không push lại', async () => {
  const again = await create(MEM);
  assert.deepEqual([again.id, again.existing, again.pharmacistTokens.length], [req.id, true, 0]);
  assert.equal(Number((await pg1(`select count(*) n from plan_call_requests where patient_id = $1`, [MEM])).n), 1);
});
await check('AC7: không lượt nào → từ chối', async () => fails(create(SOLO), 'no plan calls left'));

section('hộp yêu cầu, từ chối');
await check('AC3: DS 1 từ chối → chỉ ẩn với DS 1, DS 2 vẫn thấy, số dư không đổi', async () => {
  await reject(PH1, req.id);
  await reject(PH1, req.id); // bấm lại vô hại
  assert.equal((await pending(PH1)).length, 0);
  assert.deepEqual((await pending(PH2)).map(r => r.id), [req.id]);
  assert.equal((await detail(MEM, req.id)).status, 'OPEN');
  assert.deepEqual(await ledger(HOST), []);
});
await check('DS 1 đã từ chối thì không nhận được nữa', async () => fails(accept(PH1, req.id), 'no longer available'));
await check('dược sĩ tạm ngưng không xem được hộp', async () => fails(pending(SUSP), 'approved non-suspended'));
await check('dược sĩ ngoài ca xem được nhưng không nhận được', async () => {
  assert.deepEqual((await pending(OFF)).map(r => r.id), [req.id]);
  await fails(accept(OFF, req.id), 'on duty required');
});

section('nhận: người đầu tiên thắng');
let won;
await check('AC5: DS 2 nhận → phiên ACTIVE, trừ 1 lượt; DS khác bấm sau thấy "already taken"', async () => {
  won = await accept(PH2, req.id);
  assert.equal(won.accepted, true);
  const s = await pg1(`select status, pharmacist_id, patient_id, call_source, call_minutes from consultation_sessions where id = $1`, [won.sessionId]);
  assert.deepEqual([s.status, s.pharmacist_id, s.patient_id, s.call_source, s.call_minutes], ['ACTIVE', PH2, MEM, 'GROUP_QUOTA', 5]);
  assert.deepEqual(won.patientTokens, ['tok-mem']);
  assert.equal(await balance(HOST), 3);
  await fails(accept(OFF, req.id), 'already taken');
  await fails(accept(PH2, req.id), 'already taken');
  assert.equal(await balance(HOST), 3);
  assert.equal(Number((await pg1(`select count(*) n from consultation_sessions where patient_id = $1`, [MEM])).n), 1);
});
await check('bệnh nhân thấy ACCEPTED + sessionId; hộp của mọi dược sĩ trống', async () => {
  const d = await detail(MEM, req.id);
  assert.deepEqual([d.status, d.sessionId], ['ACCEPTED', won.sessionId]);
  assert.equal((await pending(PH1)).length + (await pending(OFF)).length, 0);
});
await check('khoá hàng yêu cầu trước khi tạo phiên (cuộc đua thật kiểm trên live)', async () => {
  const f = await pg1(`select prosrc from pg_proc where proname = 'plan_call_accept'`);
  assert.match(f.prosrc, /from public\.plan_call_requests where id = p_request for update/);
});

section('huỷ, hết hạn');
await check('AC8: huỷ khi chờ → CANCELLED, biến khỏi mọi hộp, số dư không đổi', async () => {
  const r = await create(HOST);
  assert.deepEqual((await pending(PH1)).map(x => x.id), [r.id]);
  assert.equal((await cancel(HOST, r.id)).status, 'CANCELLED');
  assert.equal((await cancel(HOST, r.id)).status, 'CANCELLED'); // bấm lại vô hại
  assert.equal((await pending(PH1)).length, 0);
  await fails(accept(PH1, r.id), 'no longer available');
  assert.equal(await balance(HOST), 3);
});
await check('người khác không xem / huỷ được yêu cầu của mình', async () => {
  const r = await create(HOST);
  await fails(detail(MEM, r.id), 'not found');
  await fails(cancel(MEM, r.id), 'not found');
  await cancel(HOST, r.id);
});
await check('AC4: quá 3 phút → EXPIRED ngay khi đọc, không nhận được, số dư không đổi; cron ghi lại', async () => {
  const r = await create(HOST);
  await age(r.id, 181);
  assert.equal((await detail(HOST, r.id)).status, 'EXPIRED');
  assert.equal((await pending(PH1)).length, 0);
  await fails(accept(PH1, r.id), 'no longer available');
  const job = (await svc(`select public.claim_plan_call_timeouts() as r`)).r;
  assert.equal(job.expiredRequests, 1);
  assert.equal((await pg1(`select status, close_reason from plan_call_requests where id = $1`, [r.id])).close_reason, 'TIMEOUT');
  assert.equal(await balance(HOST), 3);
  // yêu cầu cũ đã hết hạn không chặn yêu cầu mới
  const again = await create(HOST);
  assert.equal(again.existing, false);
  await cancel(HOST, again.id);
});

section('FIFO');
await check('AC10: hộp xếp cũ nhất trước, bất kể gói', async () => {
  const GOLD = await seedUser('Vàng'); await sub(GOLD, 'GOLD');
  const a = await create(HOST); await age(a.id, 30);    // Gia đình, cũ nhất
  const b = await create(GOLD); await age(b.id, 10);    // Vàng, mới hơn
  assert.deepEqual((await pending(PH1)).map(x => x.id), [a.id, b.id]);
  await cancel(HOST, a.id); await cancel(GOLD, b.id);
});

section('thứ tự nguồn: thử → gói mình → túi chủ nhóm');
await check('AC11: thành viên có gói riêng hết lượt lùi sang túi chủ nhóm; túi chủ nhóm 3 → 2', async () => {
  const M2 = await seedUser('Thành viên có gói');
  await pg(`insert into family_relationships (caregiver_id, patient_id, relationship, group_id) values ($1, $2, 'Con', $3)`, [HOST, M2, group]);
  await sub(M2, 'FAMILY');
  assert.equal((await source(M2)).ownerId, M2);                  // còn lượt riêng: dùng của mình
  const pot = await pg1(`select id from call_quota_ledger where owner_id = $1 and entry_type = 'GRANT'`, [M2]);
  await pg(`insert into call_quota_ledger (owner_id, source, entry_type, amount, grant_id, member_id, reason)
            values ($1, 'GROUP', 'ADJUST', -4, $2, $1, 'test: dùng hết')`, [M2, pot.id]);
  const s = await source(M2);
  assert.deepEqual([s.source, s.ownerId, s.ownRemaining, s.groupRemaining], ['GROUP_QUOTA', HOST, 0, 3]);
  const r = await create(M2);
  const a = await accept(PH1, r.id);
  assert.equal(a.accepted, true);
  const d = await pg1(`select owner_id from call_quota_ledger where session_id = $1 and entry_type = 'DEDUCT'`, [a.sessionId]);
  assert.equal(d.owner_id, HOST);
  assert.equal(await balance(HOST), 2);
});
await check('lượt thử dùng trước gói của mình', async () => {
  const T = await seedUser('Có thử'); await sub(T, 'FAMILY');
  await pg(`update users set phone = '84900000188' where id = $1`, [T]);
  const s = await source(T);
  assert.deepEqual([s.source, s.trialRemaining, s.ownRemaining], ['TRIAL', 3, 4]);
  const a = await accept(PH1, (await create(T)).id);
  assert.equal(a.source, 'TRIAL');
  assert.equal(await balance(T), 4);
});
await check('người không nhóm, gói hết lượt: chính mình, NONE', async () => {
  const U = await seedUser('Hết lượt một mình'); await sub(U, 'FAMILY');
  const pot = await pg1(`select id from call_quota_ledger where owner_id = $1 and entry_type = 'GRANT'`, [U]);
  await pg(`insert into call_quota_ledger (owner_id, source, entry_type, amount, grant_id, member_id, reason)
            values ($1, 'GROUP', 'ADJUST', -4, $2, $1, 'test')`, [U, pot.id]);
  const s = await source(U);
  assert.deepEqual([s.source, s.ownerId], ['NONE', U]);
});
await check('vừa hết lượt giữa lúc chờ → nhận trả accepted = false, yêu cầu CANCELLED NO_QUOTA, không tạo phiên', async () => {
  const U = await seedUser('Hết giữa chừng'); await sub(U, 'FAMILY');
  const r = await create(U);
  const pot = await pg1(`select id from call_quota_ledger where owner_id = $1 and entry_type = 'GRANT'`, [U]);
  await pg(`insert into call_quota_ledger (owner_id, source, entry_type, amount, grant_id, member_id, reason)
            values ($1, 'GROUP', 'ADJUST', -4, $2, $1, 'test')`, [U, pot.id]);
  const a = await accept(PH1, r.id);
  assert.deepEqual([a.accepted, a.reason, a.request.status], [false, 'NO_QUOTA', 'CANCELLED']);
  assert.equal(Number((await pg1(`select count(*) n from consultation_sessions where patient_id = $1`, [U])).n), 0);
});

section('lịch sử: "Trừ 1 lượt"');
await check('AC9: phiên dùng lượt đã xong hiện trong lịch sử của bệnh nhân, planCall, units 1, không giá', async () => {
  await pg(`insert into call_records (session_id, pharmacist_id, patient_id, type, connected_at, ended_at)
            values ($1, $2, $3, 'VOICE', now() - interval '4 min', now() - interval '1 min')`, [won.sessionId, PH2, MEM]);
  await pg(`update consultation_sessions set status = 'COMPLETED', ended_at = now() where id = $1`, [won.sessionId]);
  const h = (await asUser(MEM, `select public.consultation_history('PATIENT') as r`))[0].r;
  const item = h.items.find(i => i.sessionId === won.sessionId);
  assert.ok(item, 'thẻ có trong lịch sử');
  assert.deepEqual([item.planCall, item.units, item.feeVnd, item.moneyStatus, item.callSource],
                   [true, 1, null, 'PLAN', 'GROUP_QUOTA']);
  const earn = await pg1(`select amount_vnd from pharmacist_earnings where session_id = $1 and kind = 'PLAN_CALL'`, [won.sessionId]);
  assert.equal(earn.amount_vnd, 20000);
});
await check('phiên dưới 60 giây (lượt đã trả) không hiện; chủ nhóm không thấy phiên của thành viên', async () => {
  const r = await create(HOST);
  const a = await accept(PH1, r.id);
  await pg(`update consultation_sessions set status = 'COMPLETED', ended_at = now() where id = $1`, [a.sessionId]);
  const mine = (await asUser(HOST, `select public.consultation_history('PATIENT') as r`))[0].r.items;
  assert.equal(mine.some(i => i.sessionId === a.sessionId), false);
  assert.equal(mine.some(i => i.sessionId === won.sessionId), false);
});
await check('bộ lọc REFUNDED không có thẻ dùng lượt; vai dược sĩ không đổi', async () => {
  const h = (await asUser(MEM, `select public.consultation_history('PATIENT', 'REFUNDED') as r`))[0].r;
  assert.equal(h.items.length, 0);
  const ph = (await asUser(PH2, `select public.consultation_history('PHARMACIST') as r`))[0].r;
  assert.equal(ph.items.length, 0);
});

section('quyền');
await check('client không đọc bảng yêu cầu, không gọi hàm', async () => {
  await fails(asUser(MEM, `select * from plan_call_requests`), 'permission denied');
  await fails(asUser(MEM, `select * from plan_call_request_rejections`), 'permission denied');
  await fails(asUser(MEM, `select public.plan_call_create($1)`, [MEM]), 'permission denied');
  await fails(asUser(PH1, `select public.plan_call_accept($1, $2)`, [PH1, req.id]), 'permission denied');
});
await check('my_call_quota vẫn chạy cho app, có ownRemaining, không còn hai cờ', async () => {
  const r = (await asUser(MEM, `select public.my_call_quota() as r`))[0].r;
  assert.equal(r.ownerId, undefined);
  assert.equal(typeof r.ownRemaining, 'number');
  assert.equal('priorityMatching' in r, false);
});

done();
