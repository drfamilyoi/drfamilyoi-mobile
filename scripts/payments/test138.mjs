// Kiểm 138 trên PGlite: chuỗi tới 134 (prelude134.mjs) + 135 + 136, rồi 138 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test138.mjs
import { db, mig, svc, pg, pg1, fails, section, check, seedUser, done } from './harness.mjs';
import assert from 'node:assert/strict';
import { seedReadyPharmacist } from './prelude134.mjs';

await db.exec(`set check_function_bodies = off;
  alter table public.commercial_drugs add column if not exists is_active boolean;
  alter table public.medication_plans add column if not exists instructions text,
    add column if not exists stock_quantity numeric, add column if not exists start_date date,
    add column if not exists end_date date, add column if not exists schedule_mode text;`);
await db.exec(mig('135_free_consultation.sql'));
await db.exec(mig('136_orders.sql'));
for (const run of [1, 2]) {
  try { await db.exec(mig('138_order_pushes_and_substitutes.sql')); }
  catch (e) { console.log(`138 lần chạy ${run} lỗi: ${e.message}`); process.exit(1); }
}
console.log('138 chạy hai lần: ok');

const rpc = (sql, params) => svc(`select ${sql} as r`, params).then(r => r.r);
const P = await seedUser('Khách', 'PATIENT', 'tok-p');
const STRANGER = await seedUser('Người lạ');
const A = await seedReadyPharmacist({ name: 'NT An', onDuty: true, token: 'tok-a' });
const [para, ibu, eff] = (await pg(`insert into commercial_drugs (ten_thuoc, is_active) values
  ('Paracetamol 500mg', true), ('Ibuprofen 400mg', true), ('Efferalgan 500mg', true) returning id`)).map(r => r.id);
const create = args => rpc(`public.order_create($1, $2::jsonb)`, [P, JSON.stringify(args)]);
const lines = async o => pg(`select id, drug_name, quantity, substitute_drug_id from order_items where order_id = $1 order by drug_name`, [o]);
const propose = (actor, o, args) => rpc(`public.order_substitute_propose($1, $2, $3::jsonb)`, [actor, o, JSON.stringify(args)]);
const answer = (actor, o, item, ok) => rpc(`public.order_substitute_answer($1, $2, $3, $4)`, [actor, o, item, ok]);
const priceAll = async o => {
  const its = await lines(o);
  return rpc(`public.order_price($1, $2, $3::jsonb)`, [A, o, JSON.stringify({ items: its.map(i => ({ id: i.id, unitPriceVnd: 10000 })) })]);
};

section('460: push mang người nhận và vai');
let o1;
await check('ORDER_NEW tới dược sĩ: recipientId = A, role PHARMACIST', async () => {
  const r = await create({ deliveryMethod: 'PICKUP', items: [{ drugId: para, quantity: 2 }, { drugId: ibu, quantity: 1 }] });
  o1 = r.id;
  assert.equal(r.pushes[0].recipientId, A);
  assert.equal(r.pushes[0].role, 'PHARMACIST');
});
await check('ORDER_ACCEPTED tới khách: recipientId = P, role PATIENT', async () => {
  const r = await rpc(`public.order_accept($1, $2)`, [A, o1]);
  assert.deepEqual([r.pushes[0].recipientId, r.pushes[0].role, r.pushes[0].type], [P, 'PATIENT', 'ORDER_ACCEPTED']);
});

section('464: đề nghị thuốc thay thế');
await check('thay bằng thuốc đã có trong đơn → conflict', async () => {
  const [p] = await lines(o1); // Ibuprofen < Paracetamol theo tên
  await fails(propose(A, o1, { itemId: p.id, drugId: para, quantity: 1 }), /already on the order/);
});
await check('người không giữ đơn không đề nghị được', async () => {
  const [p] = await lines(o1);
  await fails(propose(STRANGER, o1, { itemId: p.id, drugId: eff }), /pharmacist required|not your order/);
});
let itemPara;
await check('A1/A2: đề nghị Paracetamol → Efferalgan × 2; khách được báo, chat có một dòng', async () => {
  itemPara = (await lines(o1)).find(i => i.drug_name.startsWith('Paracetamol')).id;
  const session = (await pg1(`select session_id from orders where id = $1`, [o1])).session_id;
  const before = Number((await pg1(`select count(*) n from chat_messages where session_id = $1`, [session])).n);
  const r = await propose(A, o1, { itemId: itemPara, drugId: eff, quantity: 2, note: 'Cùng hoạt chất' });
  const line = r.items.find(i => i.id === itemPara);
  assert.deepEqual([line.substitute.name, line.substitute.quantity, line.substitute.note], ['Efferalgan 500mg', 2, 'Cùng hoạt chất']);
  assert.deepEqual([r.pushes[0].type, r.pushes[0].recipientId], ['ORDER_SUBSTITUTE', P]);
  const after = Number((await pg1(`select count(*) n from chat_messages where session_id = $1`, [session])).n);
  assert.equal(after, before + 1);
});
await check('còn đề nghị chờ khách → chưa lên đơn được', async () => {
  await fails(priceAll(o1), /substitute is waiting/);
});
await check('người lạ không trả lời được', async () => {
  await fails(answer(STRANGER, o1, itemPara, true), /not your order/);
});
await check('AC1: khách chọn → dòng thành Efferalgan × 2, dược sĩ được báo, lên đơn được', async () => {
  const r = await answer(P, o1, itemPara, true);
  const line = r.items.find(i => i.id === itemPara);
  assert.deepEqual([line.name, line.quantity, line.substitute], ['Efferalgan 500mg', 2, null]);
  assert.deepEqual([r.pushes[0].type, r.pushes[0].recipientId, r.pushes[0].role], ['ORDER_SUBSTITUTE_ANSWERED', A, 'PHARMACIST']);
  assert.equal((await priceAll(o1)).status, 'AWAITING_PAYMENT');
});
await check('trả lời lần nữa → conflict (không còn đề nghị)', async () => {
  await fails(answer(P, o1, itemPara, false), /no substitute to answer|order is/);
});

section('464: từ chối, rồi đơn rời ACCEPTED');
await check('khách không đồng ý → dòng giữ nguyên; đề nghị lại rồi dược sĩ chuyển đơn → đề nghị bị xoá', async () => {
  const r0 = await create({ deliveryMethod: 'PICKUP', items: [{ drugId: para, quantity: 1 }] });
  await rpc(`public.order_accept($1, $2)`, [A, r0.id]);
  const [it] = await lines(r0.id);
  await propose(A, r0.id, { itemId: it.id, drugId: eff });
  const r1 = await answer(P, r0.id, it.id, false);
  assert.deepEqual([r1.items[0].name, r1.items[0].substitute], ['Paracetamol 500mg', null]);
  await propose(A, r0.id, { itemId: it.id, drugId: eff });
  await rpc(`public.order_refuse($1, $2, $3)`, [A, r0.id, 'Hết Paracetamol']);
  assert.equal((await lines(r0.id))[0].substitute_drug_id, null);
});

await done();
