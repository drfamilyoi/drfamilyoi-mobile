// Kiểm 074 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/consultations && npm install --no-save @electric-sql/pglite@0.5.8 && node test074.mjs
// Bảng nền như test072, rồi chạy 061, 072, 074.
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const read = f => readFileSync(new URL(`../../migrations/${f}`, import.meta.url), 'utf8');
const db = await PGlite.create();
const PAT = '00000000-0000-0000-0000-00000000000a', PH = '00000000-0000-0000-0000-0000000000a1',
      S1 = '10000000-0000-0000-0000-000000000001';

await db.exec(`
  create role anon; create role authenticated; create role service_role bypassrls;
  grant usage on schema public to anon, authenticated, service_role;
  create schema private;
  create schema auth; create function auth.uid() returns uuid language sql as $$ select null::uuid $$;
  create table public.users (id uuid primary key, email varchar not null unique, full_name varchar not null,
    role varchar default 'PATIENT', fcm_token varchar, deleted_at timestamptz);
  create table public.consultation_sessions (id uuid primary key default gen_random_uuid(),
    patient_id uuid not null references public.users(id), pharmacist_id uuid not null references public.users(id),
    status varchar not null default 'PENDING', created_at timestamptz not null default now(),
    ended_at timestamptz, accepted_at timestamptz,
    check (status in ('PENDING','ACTIVE','REJECTED','CANCELLED','EXPIRED','COMPLETED')));
  insert into public.users (id, email, full_name, role, fcm_token) values
    ('${PAT}', 'pat@x', 'Nguyễn Thị Lan', 'PATIENT', 'tok-pat'), ('${PH}', 'ph@x', 'DS Hoàng Mai', 'PHARMACIST', 'tok-ph');
  insert into public.consultation_sessions (id, patient_id, pharmacist_id, status) values ('${S1}', '${PAT}', '${PH}', 'ACTIVE');
`);
await db.exec(read('061_call_records.sql'));
await db.exec(read('072_consultation_calls.sql'));
// Một cuộc đã đóng trước 074: backfill coi như đã báo.
const OLD = (await db.query(`select (public.call_start($1, $2, 'VOICE')->>'call_id')::uuid id`, [PAT, S1])).rows[0].id;
await db.query(`select public.call_end($1, $2)`, [PAT, OLD]);
for (const run of [1, 2]) await db.exec(read('074_call_end_notice.sql')); // chạy lại được

const call = async (fn, args) => {
  const ph = args.map((_, i) => `$${i + 1}`).join(', ');
  return (await db.query(`select public.${fn}(${ph}) as r`, args)).rows[0].r;
};
const now = () => new Date().toISOString();
const start = async (actor, type = 'VOICE') => (await call('call_start', [actor, S1, type])).call_id;
let pass = 0;
const ok = name => { pass++; console.log('ok', name); };

const g = (await db.query(`select has_function_privilege('authenticated', 'public.call_event(uuid,uuid,text,timestamptz)', 'EXECUTE') a,
  has_function_privilege('service_role', 'public.call_event(uuid,uuid,text,timestamptz)', 'EXECUTE') b,
  has_function_privilege('authenticated', 'private.call_claim_end_notice(uuid,uuid)', 'EXECUTE') c`)).rows[0];
assert.deepEqual(g, { a: false, b: true, c: false });
ok('only service_role executes');

assert.deepEqual(await call('call_event', [OLD, PAT, 'logout', now()]), { other_token: null });
ok('calls closed before 074 never push again');

// DFOI-306: callback logout của người gọi tới trước /end → logout báo, /end không báo lại.
let C = await start(PAT);
await call('call_event', [C, PAT, 'login', now()]);
assert.deepEqual(await call('call_event', [C, PAT, 'logout', now()]), { other_token: 'tok-ph' });
let r = await call('call_end', [PAT, C]);
assert.equal(r.ended, false);
assert.equal(r.other_token, null);
ok('logout before /end: logout notifies the callee once');

// Thứ tự ngược: /end trước → /end báo, logout tới sau không báo lại.
C = await start(PAT);
await call('call_event', [C, PAT, 'login', now()]);
r = await call('call_end', [PAT, C]);
assert.equal(r.ended, true);
assert.equal(r.other_token, 'tok-ph');
assert.deepEqual(await call('call_event', [C, PAT, 'logout', now()]), { other_token: null });
ok('/end before logout: /end notifies the callee once');

// Dược sĩ gọi, app bị tắt: chỉ có logout → bệnh nhân vẫn được báo.
C = await start(PH, 'VIDEO');
await call('call_event', [C, PH, 'login', now()]);
assert.deepEqual(await call('call_event', [C, PH, 'logout', now()]), { other_token: 'tok-pat' });
assert.deepEqual(await call('call_event', [C, PH, 'logout', now()]), { other_token: null }); // ZegoCloud gửi lại
ok('caller killed: logout alone notifies, retries do not');

// Người nhận từ chối: báo người gọi; logout của người gọi sau đó không báo ai.
C = await start(PAT);
await call('call_event', [C, PAT, 'login', now()]);
r = await call('call_end', [PH, C]);
assert.equal(r.other_token, 'tok-pat');
assert.deepEqual(await call('call_event', [C, PAT, 'logout', now()]), { other_token: null });
ok('decline notifies the caller');

// Login, người lạ, cuộc lạ: {} như cũ, không raise.
C = await start(PAT);
assert.deepEqual(await call('call_event', [C, PAT, 'login', now()]), {});
assert.deepEqual(await call('call_event', ['99999999-0000-0000-0000-000000000000', PAT, 'logout', now()]), {});
await call('call_end', [PAT, C]);
ok('login and unknown calls return {}');

console.log(`\n${pass} checks passed`);
