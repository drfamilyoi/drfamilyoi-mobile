// Kiểm 118 trên PGlite: nền chung (harness.mjs) + 118 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test118.mjs
import { db, mig, svc, asUser, pg, pg1, fails, section, check, seedUser, done } from './harness.mjs';
import assert from 'node:assert/strict';

// Nền chung rút gọn pharmacist_applications: thêm trạng thái CHANGES_REQUESTED như live.
await db.exec(`
  alter table public.pharmacist_applications drop constraint if exists pharmacist_applications_status_check;
  alter table public.pharmacist_applications add constraint pharmacist_applications_status_check
    check (status in ('PENDING','CHANGES_REQUESTED','APPROVED','REJECTED'));
`);

for (const run of [1, 2]) await db.exec(mig('118_application_precheck.sql'));
console.log('118 chạy hai lần: ok');

const admin = await seedUser('Admin', 'ADMIN');
const claim = () => svc(`select coalesce(json_agg(c.id order by c.created_at), '[]') as r
  from public.claim_application_prechecks() c`).then(x => x.r);
const app = id => pg1(`select status, precheck_status, precheck_acknowledged_by, precheck_claimed_at
  from pharmacist_applications where id = $1`, [id]);
const result = (id, status) => svc(`update pharmacist_applications set precheck_status = $2,
  precheck_detail = '{"checks":[]}', precheck_at = now() where id = $1 returning id`, [id, status]);
const approve = id => pg(`update pharmacist_applications set status = 'APPROVED' where id = $1`, [id]);

section('nộp hồ sơ');
const u1 = await seedUser('DS Một');
let a1;
await check('client không tự ghi kết quả khi nộp', async () => {
  a1 = (await asUser(u1, `insert into pharmacist_applications (user_id, precheck_status, precheck_acknowledged_by)
    values ($1, 'PASSED', $1) returning id`, [u1]))[0].id;
  const r = await app(a1);
  assert.equal(r.precheck_status, null);
  assert.equal(r.precheck_acknowledged_by, null);
});
await check('job nhận hồ sơ chờ, lần sau không nhận lại', async () => {
  assert.deepEqual(await claim(), [a1]);
  assert.equal((await app(a1)).precheck_status, 'RUNNING');
  assert.deepEqual(await claim(), []);
});
await check('client không sửa được kết quả', async () => {
  await asUser(u1, `update pharmacist_applications set precheck_status = 'PASSED' where id = $1`, [a1]);
  assert.equal((await app(a1)).precheck_status, 'RUNNING');
});
await check('client không gọi được claim', async () =>
  fails(asUser(u1, `select * from public.claim_application_prechecks()`), 'permission denied'));

section('cổng duyệt');
await check('đang kiểm thì không duyệt được', async () => fails(approve(a1), 'precheck not passed'));
await result(a1, 'FAILED');
await check('FAILED thì không duyệt được', async () => fails(approve(a1), 'precheck not passed'));
await result(a1, 'NEEDS_REVIEW');
await check('NEEDS_REVIEW chưa xác nhận thì không duyệt được', async () => fails(approve(a1), 'precheck not passed'));
await check('chạy lại thì xác nhận cũ hết hiệu lực', async () => {
  const u = await seedUser('DS Chạy lại');
  const id = (await pg1(`insert into pharmacist_applications (user_id) values ($1) returning id`, [u])).id;
  await claim();
  await result(id, 'NEEDS_REVIEW');
  await svc(`update pharmacist_applications set precheck_acknowledged_by = $2 where id = $1 returning id`, [id, admin]);
  assert.equal((await app(id)).precheck_acknowledged_by, admin);
  await svc(`update pharmacist_applications set precheck_status = 'RUNNING' where id = $1 returning id`, [id]);
  await result(id, 'NEEDS_REVIEW');
  assert.equal((await app(id)).precheck_acknowledged_by, null);
  await fails(approve(id), 'precheck not passed');
});
await check('NEEDS_REVIEW đã xác nhận thì duyệt được', async () => {
  await svc(`update pharmacist_applications set precheck_acknowledged_by = $2 where id = $1 returning id`, [a1, admin]);
  await approve(a1);
  assert.equal((await app(a1)).status, 'APPROVED');
});
const u2 = await seedUser('DS Hai');
const a2 = (await pg1(`insert into pharmacist_applications (user_id) values ($1) returning id`, [u2])).id;
await claim();
await result(a2, 'PASSED');
await check('PASSED thì duyệt được', async () => {
  await approve(a2);
  assert.equal((await app(a2)).status, 'APPROVED');
});

section('nộp lại và kẹt');
const u3 = await seedUser('DS Ba');
const a3 = (await pg1(`insert into pharmacist_applications (user_id) values ($1) returning id`, [u3])).id;
await claim();
await result(a3, 'NEEDS_REVIEW');
await svc(`update pharmacist_applications set precheck_acknowledged_by = $2 where id = $1 returning id`, [a3, admin]);
await pg(`update pharmacist_applications set status = 'CHANGES_REQUESTED' where id = $1`, [a3]);
await check('nộp lại xoá kết quả cũ và xác nhận cũ, job kiểm lại', async () => {
  await pg(`update pharmacist_applications set status = 'PENDING' where id = $1`, [a3]);
  const r = await app(a3);
  assert.equal(r.precheck_status, null);
  assert.equal(r.precheck_acknowledged_by, null);
  assert.deepEqual(await claim(), [a3]);
});
await check('RUNNING quá 10 phút thì job nhận lại', async () => {
  await pg(`update pharmacist_applications set precheck_claimed_at = now() - interval '11 minutes' where id = $1`, [a3]);
  assert.deepEqual(await claim(), [a3]);
});
await check('hồ sơ không còn PENDING thì không nhận', async () => {
  await pg(`update pharmacist_applications set status = 'REJECTED', precheck_status = null where id = $1`, [a3]);
  assert.deepEqual(await claim(), []);
});

done();
