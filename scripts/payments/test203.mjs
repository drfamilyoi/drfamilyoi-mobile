// In-memory PostgreSQL with the test199 fixture. Node 22 and @electric-sql/pglite 0.6.3.
// node scripts/payments/test203.mjs [directory containing node_modules]
import assert from 'node:assert/strict';
import {readFileSync, readdirSync} from 'node:fs';
import {createRequire} from 'node:module';
import {resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

const require = createRequire(process.argv[2] ? resolve(process.argv[2], 'package.json') : import.meta.url);
const {PGlite} = require('@electric-sql/pglite');
const {btree_gist} = require('@electric-sql/pglite/contrib/btree_gist');
const here = fileURLToPath(new URL('.', import.meta.url));
const migrations = resolve(here, '../../migrations');
function migration(prefix) {
  const names = readdirSync(migrations).filter(f => f.startsWith(prefix + '_') && f.endsWith('.sql'));
  assert.equal(names.length, 1, String(prefix));
  return readFileSync(resolve(migrations, names[0]), 'utf8');
}

const db = await PGlite.create({extensions: {btree_gist}});
const rows = async (sql, params = []) => (await db.query(sql, params)).rows;
const scan = '00000000-0000-4000-8000-000000000101';
const order = '00000000-0000-4000-8000-000000000102';
const slots = id => rows('select id, meal, reminder_time as time from medication_schedules where plan_id=$1 order by meal', [id]);
const changeBreakfast = time => rows("select set_meal_times($1, '11:30', '18:30') as moved", [time]);
const save = (previous, next) => rows(
  'select save_medication_schedule($1, $2::jsonb, $3::jsonb, $4::jsonb, 10)',
  [scan, JSON.stringify({
    schedule_mode: 'MEAL', instructions: 'Bữa ăn: Trước ăn', meal_offset_minutes: -30,
    dosage: '2 viên', stock_quantity: 99, alarm_enabled: true, remind_before: false,
  }), JSON.stringify(next), JSON.stringify(Object.fromEntries(previous.map(s => [s.id, s.time])))],
);

try {
  await db.exec(readFileSync(resolve(here, 'fixtures/flow_review.sql'), 'utf8'));
  await db.exec(`
    create table health_profiles (user_id uuid primary key);
    alter table medication_plans add column dose_locked boolean not null default false;
    alter table medication_logs add column dose_action_at timestamptz;
  `);
  for (const n of ['081', 108, 201]) await db.exec(migration(n));
  await db.exec(`
    insert into medication_plans (id, patient_id, status, schedule_mode, instructions, meal_offset_minutes,
                                  dosage, stock_quantity, prescription_locked, dose_locked) values
      ('${scan}', auth.uid(), 'ACTIVE', 'MEAL', 'Bữa ăn: Sau ăn', 30, '1 viên', 10, true, false),
      ('${order}', auth.uid(), 'ACTIVE', 'MEAL', 'Bữa ăn: Sau ăn', 30, '1 viên', 10, false, true);
    insert into medication_schedules (plan_id, meal, reminder_time) values
      ('${scan}', 'BREAKFAST', '08:15'), ('${order}', 'BREAKFAST', '10:00'), ('${order}', 'LUNCH', '12:00');
    insert into medication_logs (schedule_id, scheduled_date, scheduled_time, status)
      select id, current_date, reminder_time, 'PENDING' from medication_schedules where plan_id = '${scan}';
    grant usage on schema auth, private to authenticated;
    grant select, insert, update, delete on all tables in schema public to authenticated;
  `);
  // 184 also creates unrelated order functions. Only its lock triggers are needed here.
  const source = migration(184);
  const start = source.indexOf('create or replace function private.medication_plan_dose_lock()');
  assert.ok(start > 0);
  await db.exec(source.slice(start, source.indexOf('notify pgrst', start)));
  for (const n of [202, 203, 203]) await db.exec(migration(n));
  await db.exec('set role authenticated');

  const initial = await slots(scan);
  assert.deepEqual(await changeBreakfast('06:00'), [{moved: 2}]);
  const moved = await slots(scan);
  assert.equal(moved[0].time, '07:15:00');
  assert.deepEqual(await rows('select scheduled_time from medication_logs'), [{scheduled_time: '07:15:00'}]);
  assert.deepEqual(await changeBreakfast('06:00'), [{moved: 0}]);
  await assert.rejects(save(initial, moved), /MEDICATION_SCHEDULE_CHANGED/);
  console.log('PASS shifted slots and logs, idempotent save, stale snapshot rejected');

  await db.exec('update medication_plans set instructions=null, meal_offset_minutes=null');
  const locked = await rows('select instructions, meal_offset_minutes from medication_plans');
  assert.equal(locked.length, 2);
  for (const row of locked) assert.deepEqual(row, {instructions: 'Bữa ăn: Sau ăn', meal_offset_minutes: 30});
  await assert.rejects(save(moved, [{...moved[0], meal: 'DINNER', time: '18:00'}]),
    e => e.hint === 'PRESCRIPTION_LOCKED');
  await assert.rejects(save(moved, [{...moved[0], time: '06:01'}]), /MEAL_SLOT_CONFLICT/);
  await save(moved, [{...moved[0], time: '05:30'}]);
  assert.equal((await slots(scan))[0].time, '05:30:00');
  assert.deepEqual(await rows('select dosage, instructions, stock_quantity::int from medication_plans where id=$1', [scan]),
    [{dosage: '1 viên', instructions: 'Bữa ăn: Trước ăn', stock_quantity: 10}]);
  console.log('PASS both null guards, locked meal, before/after relation, dose and stock');

  await changeBreakfast('09:00');
  assert.deepEqual((await slots(order)).map(s => s.time), ['10:00:00', '12:00:00']);
  await assert.rejects(changeBreakfast('10:00'), /MEAL_SLOT_CONFLICT/);
  assert.deepEqual(await rows('select breakfast_time from health_profiles'), [{breakfast_time: '09:00:00'}]);
  assert.equal((await slots(scan))[0].time, '08:30:00');
  console.log('PASS independent meal windows and atomic rollback of incompatible changes');
} finally {
  await db.close();
}
