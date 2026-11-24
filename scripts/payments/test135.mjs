// Kiểm 135 trên PGlite: chuỗi tới 134 (prelude134.mjs), rồi 135 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test135.mjs
import { db, mig, svc, pg, pg1, fails, section, check, seedUser, done } from './harness.mjs';
import assert from 'node:assert/strict';

import { seedReadyPharmacist } from './prelude134.mjs';
await db.exec(`set check_function_bodies = off;`);
for (const run of [1, 2]) {
  try { await db.exec(mig('135_free_consultation.sql')); }
  catch (e) { console.log(`135 lần chạy ${run} lỗi: ${e.message}`); process.exit(1); }
}
console.log('135 chạy hai lần: ok');

const create = u => svc(`select public.free_consult_create($1, 'Đau đầu', 'Từ sáng', null) as r`, [u]).then(r => r.r);
const accept = (ph, id) => svc(`select public.plan_call_accept($1, $2) as r`, [ph, id]).then(r => r.r);
const pending = ph => svc(`select public.plan_call_pending($1) as r`, [ph]).then(r => r.r.items);
const end = s => pg(`update consultation_sessions set status = 'COMPLETED', ended_at = now() where id = $1`, [s]);

const P = await seedUser('Bệnh nhân Miễn phí', 'PATIENT', 'tok-p');
const PH1 = await seedReadyPharmacist({ name: 'DS Một', onDuty: true, token: 'tok-ph1' });
const PH2 = await seedReadyPharmacist({ name: 'DS Hai', onDuty: true, token: 'tok-ph2' });

section('AC5: không ai nhận phiên miễn phí');
await check('dược sĩ 50.000₫ chưa bật "Nhận khách hàng mới" → conflict, không tạo yêu cầu', async () => {
  await fails(create(P), /no free pharmacist/);
  assert.equal(Number((await pg1(`select count(*) n from plan_call_requests where patient_id = $1`, [P])).n), 0);
});

section('AC1/AC3: dược sĩ bật "Nhận khách hàng mới"');
await pg(`update pharmacist_profiles set accepts_free_sessions = true where user_id = $1`, [PH1]);
let req;
await check('tạo được; chỉ đẩy tới dược sĩ đủ điều kiện', async () => {
  req = await create(P);
  assert.equal(req.free, true);
  assert.equal(req.source, 'FREE');
  assert.deepEqual(req.pharmacistTokens, ['tok-ph1']);
});
await check('hộp p15: PH1 thấy (free = true), PH2 không thấy', async () => {
  const mine = await pending(PH1);
  assert.equal(mine.length, 1);
  assert.equal(mine[0].free, true);
  assert.deepEqual(await pending(PH2), []);
});
await check('PH2 bấm Nhận → conflict', async () => {
  await fails(accept(PH2, req.id), /request no longer available/);
});
let session;
await check('PH1 nhận → phiên ACTIVE free, không call_source, không chạm sổ lượt', async () => {
  const a = await accept(PH1, req.id);
  assert.equal(a.accepted, true);
  assert.equal(a.source, 'FREE');
  session = a.sessionId;
  const s = await pg1(`select free, call_source, status from consultation_sessions where id = $1`, [session]);
  assert.deepEqual([s.free, s.call_source, s.status], [true, null, 'ACTIVE']);
  assert.equal(Number((await pg1(`select count(*) n from call_quota_ledger where session_id = $1`, [session])).n), 0);
});
await check('AC4: gọi video trong phiên miễn phí bị từ chối (bệnh nhân Miễn phí — luật video của Huy, 133)', async () => {
  await fails(svc(`select public.call_start($1, $2, 'VIDEO') as r`, [P, session]), /video requires/);
});
await check('AC3: kết thúc phiên → không có dòng thu nhập nào', async () => {
  await end(session);
  assert.equal(Number((await pg1(`select count(*) n from pharmacist_earnings where session_id = $1`, [session])).n), 0);
});

section('AC2: không giới hạn');
await check('20 phiên miễn phí liên tiếp đều được', async () => {
  for (let i = 0; i < 20; i++) {
    const r = await create(P);
    const a = await accept(PH1, r.id);
    assert.equal(a.accepted, true, `lần ${i + 1}`);
    await end(a.sessionId);
  }
});

section('dược sĩ 0₫ (DFOI-443) cũng đủ điều kiện, không cần bật công tắc');
await check('PH1 tắt công tắc, PH2 giá 0₫ → yêu cầu đi tới PH2', async () => {
  await pg(`update pharmacist_profiles set accepts_free_sessions = false where user_id = $1`, [PH1]);
  await pg(`update pharmacist_profiles set consultation_fee_vnd = 0 where user_id = $1`, [PH2]);
  const r = await create(P);
  assert.deepEqual(r.pharmacistTokens, ['tok-ph2']);
});

section('yêu cầu theo gói không đổi');
await check('dược sĩ không đủ điều kiện miễn phí vẫn thấy yêu cầu thường', async () => {
  await pg(`update plan_call_requests set status = 'CANCELLED', closed_at = now() where status = 'OPEN'`);
  await pg(`insert into plan_call_requests (patient_id, expires_at) values ($1, now() + interval '1 minute')`, [P]);
  assert.equal((await pending(PH1)).length, 1);
  assert.notEqual((await pending(PH1))[0].free, true);
});

done();
