// Kiểm 144 trên PGlite: chuỗi tới 134 (prelude134.mjs) + 135 + 136 + 138, rồi 144 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test144.mjs
import { db, mig, svc, pg, check, seedUser, done } from './harness.mjs';
import assert from 'node:assert/strict';
import { seedReadyPharmacist } from './prelude134.mjs';

await db.exec(`set check_function_bodies = off;
  alter table public.commercial_drugs add column if not exists is_active boolean;
  alter table public.medication_plans add column if not exists instructions text,
    add column if not exists stock_quantity numeric, add column if not exists start_date date,
    add column if not exists end_date date, add column if not exists schedule_mode text;`);
await db.exec(mig('135_free_consultation.sql'));
await db.exec(mig('136_orders.sql'));
await db.exec(mig('138_order_pushes_and_substitutes.sql'));
for (const run of [1, 2]) {
  try { await db.exec(mig('144_order_list_page.sql')); }
  catch (e) { console.log(`144 lần chạy ${run} lỗi: ${e.message}`); process.exit(1); }
}
console.log('144 chạy hai lần: ok');

const rpc = (sql, params) => svc(`select ${sql} as r`, params).then(r => r.r);
const P = await seedUser('Khách', 'PATIENT', 'tok-p');
const A = await seedReadyPharmacist({ name: 'NT An', onDuty: true, token: 'tok-a' });
const B = await seedReadyPharmacist({ name: 'NT Bình', onDuty: false, token: 'tok-b' });
const [para] = (await pg(`insert into commercial_drugs (ten_thuoc, is_active) values ('Paracetamol 500mg', true) returning id`)).map(r => r.id);
const ids = [];
for (let i = 0; i < 3; i++) {
  const o = await rpc(`public.order_create($1, $2::jsonb)`,
    [P, JSON.stringify({ deliveryMethod: 'PICKUP', items: [{ drugId: para, quantity: 1 }] })]);
  ids.push(o.id);
  await pg(`update orders set created_at = now() - make_interval(mins => $2) where id = $1`, [o.id, 10 - i]); // ids[2] mới nhất
}
const list = (actor, role, status, limit = null, before = null) =>
  rpc(`public.order_list($1, $2, $3, $4, $5)`, [actor, role, status, limit, before]);

await check('BE cũ gọi 3 tham số vẫn chạy', async () => {
  const r = await rpc(`public.order_list(p_actor => $1, p_role => 'USER', p_status => null)`, [P]);
  assert.equal(r.items.length, 3);
  assert.equal(r.next, null);
});

await check('phân trang: 2 rồi 1, mới nhất trước, next null ở trang cuối', async () => {
  const p1 = await list(P, 'USER', null, 2);
  assert.deepEqual(p1.items.map(o => o.id), [ids[2], ids[1]]);
  assert.ok(p1.next);
  const p2 = await list(P, 'USER', null, 2, p1.next);
  assert.deepEqual(p2.items.map(o => o.id), [ids[0]]);
  assert.equal(p2.next, null);
});

// A từ chối ids[0] → CANNOT_FULFIL (vẫn giữ); B vào ca, khách chuyển → ids[0] rời A.
await rpc(`public.order_refuse($1, $2, 'Hết hàng')`, [A, ids[0]]);
await pg(`update pharmacist_profiles set on_duty = true where user_id = $1`, [B]);
await rpc(`public.order_transfer($1, $2)`, [P, ids[0]]);
await rpc(`public.order_accept($1, $2)`, [A, ids[1]]);

await check('lọc nhiều trạng thái ở máy chủ (vai khách)', async () => {
  assert.deepEqual((await list(P, 'USER', 'ACCEPTED')).items.map(o => o.id), [ids[1]]);
  assert.equal((await list(P, 'USER', 'PENDING,ACCEPTED,CANNOT_FULFIL')).items.length, 3);
  assert.equal((await list(P, 'USER', 'DELIVERED')).items.length, 0);
});

await check('dược sĩ: trạng thái thường chỉ đơn mình đang giữ, GONE = đơn đã rời mình', async () => {
  assert.deepEqual((await list(A, 'PHARMACIST', 'PENDING')).items.map(o => o.id), [ids[2]]);
  assert.deepEqual((await list(A, 'PHARMACIST', 'CANCELLED,CANNOT_FULFIL,GONE')).items.map(o => o.id), [ids[0]]);
  assert.deepEqual((await list(B, 'PHARMACIST', 'PENDING')).items.map(o => o.id), [ids[0]]);
  assert.equal((await list(B, 'PHARMACIST', 'GONE')).items.length, 0);
});

await check('limit kẹp 1–100', async () => {
  assert.equal((await list(P, 'USER', null, 0)).items.length, 1);
  assert.equal((await list(P, 'USER', null, 500)).items.length, 3);
});

done();
