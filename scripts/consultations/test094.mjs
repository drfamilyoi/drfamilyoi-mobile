// Offline regression for the actual migration; no shared database access.
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
const { PGlite } = await import('../../.git/dfoi-sql-runtime/node_modules/@electric-sql/pglite/dist/index.js');
const db = new PGlite();
try {
  await db.exec(`create table payments(id int,purpose text,pharmacist_id uuid,request jsonb,
    list_price_vnd int,tier smallint,multiplier numeric);
    alter table payments add constraint payments_consultation_shape check(purpose<>'CONSULTATION' or
      (pharmacist_id is not null and request is not null and list_price_vnd is not null and tier is not null and multiplier is not null)) not valid;
    insert into payments values(1,'CONSULTATION','00000000-0000-0000-0000-000000000001','{}',60000,1,1);`);
  const insert = 'insert into payments values(2,$1,$2,$3,$4,$5,$6)';
  const negotiated = ['CONSULTATION','00000000-0000-0000-0000-000000000001','{}',60000,null,null];
  await assert.rejects(db.query(insert,negotiated),e=>e.code==='23514');
  const migration=await readFile(new URL('../../migrations/094_negotiated_payment_shape.sql',import.meta.url),'utf8');
  await db.exec(migration); await db.exec(migration);
  await db.query(insert,negotiated);
  assert.equal((await db.query('select count(*)::int n from payments')).rows[0].n,2);
  for (const index of [1,2,3]) {
    const invalid=[...negotiated];invalid[index]=null;
    await assert.rejects(db.query(insert,invalid),e=>e.code==='23514');
  }
  await db.query(insert,['SUBSCRIPTION',null,null,null,null,null]);
  assert.deepEqual((await db.query('select tier,multiplier::int multiplier from payments where id=1')).rows[0],{tier:1,multiplier:1});
  console.log('PASS: old constraint reproduces failure; negotiated and legacy payments pass; missing pharmacist/request/price rejected; subscription unchanged; migration rerunnable');
} finally { await db.close(); }
