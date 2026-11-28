import assert from 'node:assert/strict';
import { db, mig, svc, asUser, pg, fails, check, seedUser, seedPharmacist, done } from './harness.mjs';

await db.exec(mig('139_closed_booking_pagination.sql'));
const patient = await seedUser('Patient');
const pharmacist = await seedPharmacist({ name: 'Pharmacist' });
const other = await seedPharmacist({ name: 'Other pharmacist' });

await pg(`insert into public.consultation_bookings
  (patient_id, pharmacist_id, starts_at, ends_at, topic, status, expires_at, created_at)
  select $1, $2, date_trunc('day',now()) - interval '2 days',
    date_trunc('day',now()) - interval '2 days' + interval '30 minutes',
    'Closed booking ' || i, (array['REJECTED','CANCELLED','EXPIRED'])[i % 3 + 1],
    now() - interval '3 days', now() - i * interval '1 second'
  from generate_series(1, 120) i`, [patient, pharmacist]);
const extras = await pg(`insert into public.consultation_bookings
  (patient_id, pharmacist_id, starts_at, ends_at, topic, status, expires_at)
  values ($1, $2, now() - interval '1 day', now() - interval '23 hours', 'Elapsed request', 'REQUESTED', now() - interval '2 days'),
         ($1, $2, now() + interval '1 day', now() + interval '25 hours', 'Open request', 'REQUESTED', now() + interval '1 hour'),
         ($1, $3, now() - interval '1 day', now() - interval '23 hours', 'Other pharmacist', 'CANCELLED', now() - interval '2 days')
  returning id`, [patient, pharmacist, other]);
const page = async (actor, sort, cursor = null, limit = 24) =>
  (await svc('select public.consultation_closed_booking_page($1,$2,$3,$4) as value',
    [actor, sort, cursor, limit])).value;

for (const [sort, field] of [['startsAt', 'starts_at'], ['createdAt', 'created_at']]) {
  await check(`121 owned closed rows paginate without omissions in ${sort} order`, async () => {
    const expected = (await pg(`select id from public.consultation_bookings
      where pharmacist_id=$1 and id<>$2 order by ${field}, id`, [pharmacist, extras[1].id])).map(r => r.id);
    let cursor = null;
    const actual = [];
    const counts = [];
    do {
      const result = await page(pharmacist, sort, cursor);
      assert.equal(result.code, 0);
      counts.push(result.data.items.length);
      actual.push(...result.data.items.map(row => row.id));
      cursor = result.data.nextCursor;
    } while (cursor !== null);
    assert.deepEqual(counts, [24, 24, 24, 24, 24, 1]);
    assert.deepEqual(actual, expected);
    assert.ok(actual.includes(extras[0].id));
  });
}

await check('rejects an open cursor, another pharmacist cursor, and invalid arguments', async () => {
  for (const cursor of [extras[1].id, extras[2].id]) {
    assert.equal((await page(pharmacist, 'startsAt', cursor)).code, 4001);
  }
  assert.equal((await page(pharmacist, 'invalid')).code, 4001);
  assert.equal((await page(pharmacist, 'startsAt', null, 51)).code, 4001);
  assert.equal((await page(patient, 'startsAt')).httpStatus, 403);
});

await check('authenticated role cannot invoke the service RPC directly', async () => {
  await fails(() => asUser(pharmacist, 'select public.consultation_closed_booking_page($1)', [pharmacist]), /permission denied/);
});

done();
