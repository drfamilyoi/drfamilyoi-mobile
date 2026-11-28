// Run beside the payment harness with @electric-sql/pglite installed.
import assert from 'node:assert/strict';
import { db, mig, svc, pg, pg1, asUser, fails, check, seedUser, done } from './harness.mjs';
import { seedReadyPharmacist } from './prelude134.mjs';

await db.exec(`set check_function_bodies = off;
  alter table commercial_drugs add column is_active boolean default true,
    add column phan_loai_thuoc_enum integer default 2, add column is_da_rut_so_dang_ky boolean,
    add column is_het_han boolean, add column dong_goi text, add column ham_luong text;
  alter table medication_plans add column if not exists instructions text,
    add column if not exists stock_quantity numeric, add column if not exists start_date date,
    add column if not exists end_date date, add column if not exists schedule_mode text;`);
for (const file of [
  '135_free_consultation.sql', '136_orders.sql', '138_order_pushes_and_substitutes.sql',
  '144_prescription_purchase.sql', '151_order_item_packaging.sql',
  '153_prescription_pharmacy_orders.sql', '154_prescription_review_quotes.sql',
]) await db.exec(mig(file));

const customer = await seedUser('Khách');
const first = await seedReadyPharmacist({ name: 'Dược sĩ An', onDuty: true });
const second = await seedReadyPharmacist({ name: 'Dược sĩ Bình', onDuty: true });
const assigned = (id) => pg1('select * from pharmacies where pharmacist_id = $1', [id]);
const oldPharmacy = (await assigned(first)).id;
const sharedPharmacy = (await assigned(second)).id;
await pg('update pharmacies set name = $2, address = $3 where id = $1', [oldPharmacy, 'An', 'Địa chỉ cũ']);
await pg('update pharmacies set name = $2, address = $3 where id = $1', [sharedPharmacy, 'Bình', 'Địa chỉ Bình']);

const oldOrder = (await pg1(`insert into orders(user_id, pharmacist_id, delivery_method)
  values ($1, $2, 'PICKUP') returning id`, [customer, first])).id;
await pg('insert into order_pharmacy_history(order_id, pharmacist_id) values ($1, $2)', [oldOrder, first]);
await db.exec(mig('155_admin_pharmacy_management.sql'));

await check('Existing order and its routing history keep the original location', async () => {
  const order = await svc('select pharmacy_id, pharmacy_address from orders where id = $1', [oldOrder]);
  const history = await svc('select pharmacy_id, pharmacy_address from order_pharmacy_history where order_id = $1', [oldOrder]);
  assert.deepEqual(order, { pharmacy_id: oldPharmacy, pharmacy_address: 'Địa chỉ cũ' });
  assert.deepEqual(history, order);
});

await check('Approval still creates a location and assigns the pharmacist', async () => {
  const pharmacist = await seedReadyPharmacist({ name: 'Dược sĩ Cảnh' });
  const assignment = await assigned(pharmacist);
  assert.equal(assignment.location_id, assignment.id);
  assert.equal((await svc('select is_active from pharmacy_locations where id = $1', [assignment.location_id])).is_active, true);
});

const move = (pharmacist, pharmacy) => svc('select public.admin_move_pharmacist_pharmacy($1, $2)', [pharmacist, pharmacy]);
await check('Only the service role can move assignments or edit a location', async () => {
  await fails(asUser(first, 'select public.admin_move_pharmacist_pharmacy($1, $2)', [first, sharedPharmacy]), /permission denied/);
  await fails(asUser(first, 'update pharmacy_locations set address = $1 where id = $2', ['Sai', oldPharmacy]), /permission denied/);
  await fails(asUser(first, 'update pharmacies set location_id = $1 where pharmacist_id = $2', [sharedPharmacy, first]), /permission denied/);
});

await check('After a move, an Admin address edit updates both S31 cards and old orders keep their snapshot', async () => {
  await move(first, sharedPharmacy);
  await svc('update pharmacy_locations set address = $2 where id = $1', [sharedPharmacy, 'Địa chỉ mới']);
  const { data } = await svc(`select public.consultation_ranked_directory_api(
    'ranked_directory', $1, '{"limit": 50}'::jsonb) data`, [customer]);
  for (const id of [first, second]) {
    assert.equal(data.data.items.find(item => item.id === id)?.pharmacyAddress, 'Địa chỉ mới');
    assert.equal((await assigned(id)).location_id, sharedPharmacy);
  }
  assert.equal((await svc('select pharmacy_id from orders where id = $1', [oldOrder])).pharmacy_id, oldPharmacy);
});

await check('New routing snapshots the shared location and ignores deactivated locations', async () => {
  const drug = (await pg1("insert into commercial_drugs(ten_thuoc) values ('Test OTC') returning id")).id;
  const create = () => svc(`select public.order_create($1, $2::jsonb) as result`, [customer, JSON.stringify({
    deliveryMethod: 'PICKUP', items: [{ drugId: drug, quantity: 1 }],
  })]);
  const { result } = await create();
  const routed = await svc('select pharmacy_id, pharmacy_address, pharmacist_id from orders where id = $1', [result.id]);
  assert.equal(routed.pharmacy_id, sharedPharmacy);
  assert.equal(routed.pharmacy_address, 'Địa chỉ mới');
  await svc('update pharmacy_locations set is_active = false where id = $1', [sharedPharmacy]);
  await fails(move(routed.pharmacist_id === first ? second : first, sharedPharmacy), /ngừng hoạt động/);
  assert.equal((await pg1('select private.order_next_pharmacist($1, $2) id', [result.id, customer])).id, null);
  const { result: directory } = await svc(`select public.consultation_ranked_directory_api(
    'ranked_directory', $1, '{"limit": 50}'::jsonb) result`, [customer]);
  assert.ok(directory.data.items.some(item => item.id === first));
  const choices = await asUser(customer, 'select public.prescription_purchase_pharmacies() as pharmacies');
  assert.equal(choices[0].pharmacies.some(({ address }) => address === 'Địa chỉ mới'), false);
  assert.equal((await svc('select pharmacy_id from orders where id = $1', [result.id])).pharmacy_id, sharedPharmacy);
});
await db.exec(mig('156_admin_pharmacy_summaries.sql'));

await check('Pharmacy summary counts active, inactive and active incomplete locations', async () => {
  const { result } = await svc('select public.admin_pharmacy_summary() as result');
  assert.deepEqual(result, { active: 2, inactive: 1, needsDetails: 2 });
  await fails(asUser(first, 'select public.admin_pharmacy_summary()'), /permission denied/);
});

await check('Order summary keeps pharmacy scope and includes only the selected VN day and operational statuses', async () => {
  await pg(`insert into public.orders(user_id, delivery_method, status, pharmacy_id, created_at)
    values ($1, 'PICKUP', 'PENDING', $2, '2026-11-24 17:00:00Z'),
           ($1, 'PICKUP', 'AWAITING_PAYMENT', $2, '2026-11-25 16:59:59Z'),
           ($1, 'PICKUP', 'CANNOT_FULFIL', $2, '2026-11-25 00:00:00Z'),
           ($1, 'PICKUP', 'DELIVERED', $2, '2026-11-25 00:00:00Z'),
           ($1, 'PICKUP', 'PENDING', $2, '2026-11-25 17:00:00Z'),
           ($1, 'PICKUP', 'PENDING', $3, '2026-11-25 00:00:00Z')`, [customer, oldPharmacy, sharedPharmacy]);
  const { result } = await svc(`select public.admin_order_summary(
    $1, '2026-11-24 17:00:00Z', '2026-11-25 17:00:00Z') as result`, [oldPharmacy]);
  assert.deepEqual(result, { pending: 1, awaitingPayment: 1, cannotFulfil: 1 });
  await fails(asUser(first, 'select public.admin_order_summary()'), /permission denied/);
});
done();
