// Isolated PostgreSQL. Run with Node 22, @electric-sql/pglite 0.6.3 and the Java checkout.
// node scripts/payments/test199.mjs [directory with node_modules] [path to drfamilyoi-backend-java]
import assert from 'node:assert/strict';
import {readFileSync, readdirSync} from 'node:fs';
import {createRequire} from 'node:module';
import {resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

const require = createRequire(process.argv[2] ? resolve(process.argv[2], 'package.json') : import.meta.url);
const {PGlite} = require('@electric-sql/pglite');
const {btree_gist} = require('@electric-sql/pglite/contrib/btree_gist');
const here = fileURLToPath(new URL('.', import.meta.url));
const dir = resolve(here, '../../migrations');
const backend = resolve(process.argv[3] ?? resolve(here, '../../../drfamilyoi-backend-java'), 'docs/sql');
const read = file => readFileSync(file, 'utf8');
const migration = prefix => {
  const files = readdirSync(dir).filter(f => f.startsWith(prefix + '_') && f.endsWith('.sql'));
  assert.equal(files.length, 1, String(prefix));
  return read(resolve(dir, files[0]));
};

// Reuse actual pre-188 tables and functions needed on the paths under test.
function section(prefix, first, next) {
  const source = migration(prefix);
  const start = source.indexOf(first);
  const end = source.indexOf(next, start + first.length);
  assert.ok(start >= 0 && end > start, first);
  return source.slice(start, end);
}
function fn(prefix, name) {
  const source = migration(prefix);
  const start = source.indexOf('create or replace function ' + name + '(');
  assert.ok(start >= 0, name);
  const body = source.slice(start);
  const end = body.search(/\$(fn)?\$;/);
  assert.ok(end > 0, name);
  return body.slice(0, body.indexOf(';', end) + 1);
}

const db = await PGlite.create({extensions: {btree_gist}});
async function setup() {
  await db.exec(read(resolve(here, 'fixtures/flow_review.sql')));
  await db.exec([
    section('068', 'create table if not exists public.consultation_bookings', 'create or replace function dfoi_consultation.booking_dto'),
    section('082', 'create table if not exists public.consultation_slot_holds', 'revoke all on public.consultation_slot_holds'),
    section(136, 'create table if not exists public.orders', 'alter table public.consultation_sessions drop constraint'),
    'alter table public.orders add column prescription_id uuid, add column pharmacy_name text;',
    'alter table public.order_items add column prescription_line_index int, add column packaging text, add column rx jsonb,' +
      ' add column rx_original jsonb, add column rx_reason text, add column substitute_drug_id uuid, add column substitute_name text,' +
      ' add column substitute_quantity int, add column substitute_note text;',
    fn('082', 'private.require_admin'), fn('082', 'private.pharmacist_took_part'), fn('082', 'private.request_refund'),
    fn('089', 'public.notification_category'), fn('089', 'private.inbox_recipient'), fn('089', 'public.record_notification'),
    fn('130_family', 'private.invite_target'), fn('130_family', 'public.invite_family_member_by_email'),
    fn(136, 'private.order_code'), fn(136, 'private.end_order_chat'), fn(136, 'private.order_next_pharmacist'),
    fn(138, 'private.order_push'), fn(153, 'private.order_new_push'), fn(153, 'private.order_route_next'),
    fn(182, 'private.order_item_rx'), fn(187, 'public.order_create'), fn(187, 'public.order_received'),
  ].join('\n'));
  await db.exec(migration('188_booking'));
  for (let n = 189; n <= 199; n++) await db.exec(migration(n));
  await db.exec(migration(199)); // must also be safe to reapply
  const {rows} = await db.query(`
    select has_function_privilege('authenticated', 'public.consultation_booking_change(text,uuid,jsonb)', 'execute') as direct_booking,
           has_function_privilege('service_role', 'public.consultation_booking_change(text,uuid,jsonb)', 'execute') as backend_booking,
           has_function_privilege('anon', 'public.record_medication_dose(uuid,uuid,date,time,text,numeric,timestamptz)', 'execute') as anon_dose,
           has_function_privilege('authenticated', 'public.record_medication_dose(uuid,uuid,date,time,text,numeric,timestamptz)', 'execute') as user_dose
  `);
  assert.deepEqual(rows, [{direct_booking: false, backend_booking: true, anon_dose: false, user_dose: true}]);
  await db.exec(read(resolve(backend, '05_clinical_review.sql')));
  await db.exec(read(resolve(backend, '14_preserve_clinical_decision.sql')));
}

async function existingBookings() {
  await db.exec(`
    with past as (
      insert into consultation_bookings (patient_id, pharmacist_id, starts_at, ends_at, topic, status, expires_at)
      select auth.uid(), user_id, now()-interval '451 days', now()-interval '450 days', 'credit','CANCELLED', now()
      from pharmacist_profiles returning id
    ) insert into call_quota_ledger (booking_id,entry_type) select id,'RETURN' from past;
  `);
  await assert.rejects(db.exec(read(resolve(here, 'test188.sql'))), err => {
    if (!err.message.startsWith('TEST188 {')) return false;
    const result = JSON.parse(err.message.slice(8));
    for (const [check, ok] of Object.entries(result)) assert.equal(ok, true, check);
    return result.ok_all === true;
  });
  console.log('PASS test188 booking regression suite');
}

try {
  await setup();
  await existingBookings();
  const tests = read(resolve(here, 'test199.sql')).split(/^-- CASE /m).slice(1);
  assert.equal(tests.length, 6);
  for (const test of tests) {
    const [name, ...sql] = test.split('\n');
    await db.exec('begin;\n' + sql.join('\n') + '\nrollback;');
    console.log('PASS', name);
  }
} catch (error) {
  console.error(error.message, error.detail ?? '', error.where ?? '', error.position ?? '');
  process.exitCode = 1;
} finally {
  await db.close();
}
