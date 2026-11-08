// Kiểm 097 trên PGlite (dựng nền như test091), không đụng Supabase.
//   cd scripts/consultations && npm install --no-save @electric-sql/pglite@0.5.8 && node test097.mjs
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const read = f => readFileSync(new URL(`../../migrations/${f}`, import.meta.url), 'utf8');
const db = await PGlite.create();
const PAT = '00000000-0000-0000-0000-00000000000a', PH = '00000000-0000-0000-0000-0000000000a1',
      OTHER = '00000000-0000-0000-0000-0000000000b2', S1 = '10000000-0000-0000-0000-000000000001';

await db.exec(`
  create role anon; create role authenticated; create role service_role bypassrls;
  grant usage on schema public to anon, authenticated, service_role;
  create schema private;
  create schema auth;
  create function auth.uid() returns uuid language sql as $$ select nullif(current_setting('test.uid', true), '')::uuid $$;
  create table public.users (id uuid primary key, email varchar not null unique, full_name varchar not null,
    role varchar default 'PATIENT', fcm_token varchar, deleted_at timestamptz);
  create table public.consultation_sessions (id uuid primary key default gen_random_uuid(),
    patient_id uuid not null references public.users(id), pharmacist_id uuid not null references public.users(id),
    status varchar not null default 'PENDING', created_at timestamptz not null default now(),
    ended_at timestamptz, accepted_at timestamptz,
    check (status in ('PENDING','ACTIVE','REJECTED','CANCELLED','EXPIRED','COMPLETED')));
  insert into public.users (id, email, full_name, role, fcm_token) values
    ('${PAT}', 'pat@x', 'Nguyễn Thị Lan', 'PATIENT', 'tok-pat'), ('${PH}', 'ph@x', 'DS Hoàng Mai', 'PHARMACIST', 'tok-ph'),
    ('${OTHER}', 'o@x', 'Người khác', 'PATIENT', null);
  insert into public.consultation_sessions (id, patient_id, pharmacist_id, status) values ('${S1}', '${PAT}', '${PH}', 'ACTIVE');
`);
await db.exec(read('061_call_records.sql'));
await db.exec(read('072_consultation_calls.sql'));
await db.exec(read('074_call_end_notice.sql'));
await db.exec(read('091_multi_device_calls.sql'));
for (const run of [1, 2]) await db.exec(read('097_call_log.sql')); // chạy lại được

const q = async (sql, args = []) => (await db.query(sql, args)).rows;
const call = async (fn, args) => (await q(`select public.${fn}(${args.map((_, i) => `$${i + 1}`).join(', ')}) as r`, args))[0].r;
const fails = async (p, re) => assert.match(await p.then(() => 'no error', e => e.message), re);
const at = s => `now() - interval '${s} seconds'`;

// 1. Gọi xong bình thường (đã kết nối 332 s), do bệnh nhân gọi.
const c1 = (await call('call_start', [PAT, S1, 'VIDEO'])).call_id;
await q(`update call_records set started_at = ${at(1000)}, caller_joined_at = ${at(995)}, callee_joined_at = ${at(990)},
         connected_at = ${at(990)}, ended_at = ${at(658)} where id = $1`, [c1]);
// 2. Người gọi huỷ trước khi bên kia nghe.
const c2 = (await call('call_start', [PH, S1, 'VOICE'])).call_id;
await q(`update call_records set started_at = ${at(10)} where id = $1`, [c2]);
await call('call_end', [PH, c2, null]);
await q(`update call_records set started_at = started_at - interval '590 seconds', ended_at = ended_at - interval '590 seconds' where id = $1`, [c2]); // giữ thứ tự thời gian
// 3. Nhỡ: không ai nghe, quá 90 s (đóng bởi call_start kế tiếp).
const c3 = (await call('call_start', [PAT, S1, 'VOICE'])).call_id;
await q(`update call_records set started_at = ${at(300)} where id = $1`, [c3]);
// 4. Đang gọi.
const c4 = (await call('call_start', [PAT, S1, 'VOICE'])).call_id;

const log = await call('consultation_calls', [PH, S1]);
assert.equal(log.count, 4);
assert.deepEqual(log.calls.map(c => c.callId), [c1, c2, c3, c4]); // theo thời gian
assert.deepEqual(log.calls.map(c => c.outcome), ['COMPLETED', 'CANCELLED', 'MISSED', 'ONGOING']);
assert.deepEqual(log.calls.map(c => c.initiatedBy), ['PATIENT', 'PHARMACIST', 'PATIENT', 'PATIENT']);
assert.equal(log.calls[0].connectedSeconds, 332);
assert.equal(log.totalConnectedSeconds, 332);
assert.equal(log.calls[1].connectedSeconds, 0);

// ended_by: chỉ hàng do call_end đóng mới có; cuộc của máy thua (091) không ghi đè.
assert.equal((await q(`select ended_by from call_records where id = $1`, [c2]))[0].ended_by, PH);

// Quyền: người ngoài 403, phiên không có 404, phiên không có cuộc nào: rỗng.
await fails(call('consultation_calls', [OTHER, S1]), /forbidden: not a participant/);
await fails(call('consultation_calls', [PAT, '10000000-0000-0000-0000-0000000000ff']), /not found: consultation/);
await q(`insert into consultation_sessions (id, patient_id, pharmacist_id, status) values
         ('10000000-0000-0000-0000-000000000002', '${PAT}', '${PH}', 'ACTIVE')`);
const empty = await call('consultation_calls', [PAT, '10000000-0000-0000-0000-000000000002']);
assert.deepEqual([empty.count, empty.totalConnectedSeconds, empty.calls], [0, 0, []]);

// Người gọi tự gác sau 45 s đổ chuông (ringTimeout của app): nhỡ; gác sớm (10 s): huỷ.
const S3 = '10000000-0000-0000-0000-000000000003';
await q(`insert into consultation_sessions (id, patient_id, pharmacist_id, status) values ('${S3}', '${PAT}', '${PH}', 'ACTIVE')`);
const c5 = (await call('call_start', [PAT, S3, 'VOICE'])).call_id;
await q(`update call_records set started_at = ${at(50)} where id = $1`, [c5]);
await call('call_end', [PAT, c5, null]);
const c6 = (await call('call_start', [PAT, S3, 'VOICE'])).call_id;
await q(`update call_records set started_at = ${at(10)} where id = $1`, [c6]);
await call('call_end', [PAT, c6, null]);
const log3 = await call('consultation_calls', [PH, S3]);
assert.deepEqual(log3.calls.map(c => c.outcome), ['MISSED', 'CANCELLED']);

// Nhiều máy (091): máy B không đóng được cuộc mà máy A của người nghe đã chiếm.
const c7 = (await call('call_start', [PAT, S3, 'VOICE'])).call_id;
await q(`update call_records set callee_device = 'A' where id = $1`, [c7]);
const r7 = await call('call_end', [PH, c7, 'B']);
assert.equal(r7.ended, false);
const row7 = (await q(`select ended_at, ended_by from call_records where id = $1`, [c7]))[0];
assert.equal(row7.ended_at, null);
assert.equal(row7.ended_by, null);

// Client không gọi được.
const grants = await q(`select has_function_privilege('authenticated', 'public.consultation_calls(uuid, uuid)', 'execute') as a`);
assert.equal(grants[0].a, false);
console.log('test097: ok');
