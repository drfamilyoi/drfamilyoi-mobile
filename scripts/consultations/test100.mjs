// Kiểm 100 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/consultations && npm install --no-save @electric-sql/pglite@0.5.8 && node test100.mjs
// Bảng nền như test091, rồi chạy 061, 072, 074, 091, 100.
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
    ('${PAT}', 'pat@x', 'Nguyễn Thị Lan', 'PATIENT', 'tok-pat'), ('${PH}', 'ph@x', 'DS Hoàng Mai', 'PHARMACIST', 'tok-ph-legacy'),
    ('${OTHER}', 'o@x', 'Người khác', 'PATIENT', null);
  insert into public.consultation_sessions (id, patient_id, pharmacist_id, status) values ('${S1}', '${PAT}', '${PH}', 'ACTIVE');
`);
await db.exec(read('061_call_records.sql'));
await db.exec(read('072_consultation_calls.sql'));
await db.exec(read('074_call_end_notice.sql'));
for (const run of [1, 2]) await db.exec(read('091_multi_device_calls.sql'));
for (const run of [1, 2]) await db.exec(read('100_callee_busy.sql')); // chạy lại được

const call = async (fn, args) => {
  const ph = args.map((_, i) => `$${i + 1}`).join(', ');
  return (await db.query(`select public.${fn}(${ph}) as r`, args)).rows[0].r;
};
const fails = async (p, re) => assert.match(await p.then(() => 'no error', e => e.message), re);

const S2 = '10000000-0000-0000-0000-000000000002';
const PAT2 = '00000000-0000-0000-0000-00000000000b';
await db.exec(`insert into public.users (id, email, full_name, role, fcm_token) values ('${PAT2}', 'p2@x', 'Bệnh nhân 2', 'PATIENT', 'tok-p2');
  insert into public.consultation_sessions (id, patient_id, pharmacist_id, status) values ('${S2}', '${PAT2}', '${PH}', 'ACTIVE');`);

// Dược sĩ đang nói ở phiên S1 → bệnh nhân 2 gọi ở S2: bận, không có dòng mới.
const c1 = (await call('call_start', [PAT, S1, 'VOICE'])).call_id;
await db.query(`update call_records set connected_at = now() where id = $1`, [c1]);
const before = (await db.query(`select count(*)::int n from call_records`)).rows[0].n;
await fails(call('call_start', [PAT2, S2, 'VIDEO']), /conflict: callee busy PHARMACIST/);
assert.equal((await db.query(`select count(*)::int n from call_records`)).rows[0].n, before);

// Dược sĩ đang bận ở S1 không chặn chính dược sĩ gọi đi (chỉ xét người được gọi).
// Phiên S1 vẫn chặn như cũ (409 cùng phiên).
await fails(call('call_start', [PH, S1, 'VOICE']), /conflict: a call is already in progress/);

// Đang đổ chuông (chưa kết nối, < 90 s) cũng là bận.
await call('call_end', [PAT, c1, null]);
const ringing = (await call('call_start', [PAT, S1, 'VOICE'])).call_id;
await fails(call('call_start', [PAT2, S2, 'VOICE']), /callee busy PHARMACIST/);
// Đổ chuông quá 90 s không ai nghe: không còn bận.
await db.query(`update call_records set started_at = now() - interval '100 seconds' where id = $1`, [ringing]);
const ok = await call('call_start', [PAT2, S2, 'VOICE']);
assert.equal(ok.callee_role, 'PHARMACIST');
assert.ok(ok.call_id);

// Bệnh nhân là người được gọi: vai PATIENT.
await call('call_end', [PAT2, ok.call_id, null]);
const back = await call('call_start', [PH, S2, 'VOICE']);
assert.equal(back.callee_role, 'PATIENT');
console.log('test100: ok');
