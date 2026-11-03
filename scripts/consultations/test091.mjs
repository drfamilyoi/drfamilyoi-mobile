// Kiểm 091 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/consultations && npm install --no-save @electric-sql/pglite@0.5.8 && node test091.mjs
// Bảng nền như test074, rồi chạy 061, 072, 074, 091.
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
for (const run of [1, 2]) await db.exec(read('091_multi_device_calls.sql')); // chạy lại được

const call = async (fn, args) => {
  const ph = args.map((_, i) => `$${i + 1}`).join(', ');
  return (await db.query(`select public.${fn}(${ph}) as r`, args)).rows[0].r;
};
const as = async (uid, fn, args) => {
  await db.query(`select set_config('test.uid', $1, false)`, [uid]);
  return call(fn, args);
};
const fails = async (p, re) => assert.match(await p.then(() => 'no error', e => e.message), re);
const sorted = a => [...a].sort();

// 1. Đăng ký máy: hai máy của dược sĩ không ghi đè nhau; token chuyển sang tài khoản khác thì gỡ khỏi người cũ.
await as(PH, 'register_push_device', ['device-ph-A', 'tok-A']);
await as(PH, 'register_push_device', ['device-ph-B', 'tok-B']);
await as(PH, 'register_push_device', ['device-ph-B', 'tok-B2']); // token xoay vòng
await as(OTHER, 'register_push_device', ['device-o-1', 'tok-shared']);
await as(PH, 'register_push_device', ['device-ph-C', 'tok-shared']); // máy dùng chung, người sau đăng nhập
const rows = (await db.query(`select user_id, device_id, fcm_token from public.user_devices order by 2`)).rows;
assert.deepEqual(rows.map(r => `${r.device_id}=${r.fcm_token}`), ['device-ph-A=tok-A', 'device-ph-B=tok-B2', 'device-ph-C=tok-shared']);
await as(OTHER, 'register_push_device', ['device-ph-A', 'tok-other']); // biết id máy của người khác: không gỡ được máy đó
assert.equal((await db.query(`select count(*)::int n from public.user_devices where device_id = 'device-ph-A'`)).rows[0].n, 2);
await as(OTHER, 'unregister_push_device', ['device-ph-A']);
await fails(as(null, 'register_push_device', ['device-x-1', 'tok']), /forbidden/);
await fails(as(PH, 'register_push_device', ['short', 'tok']), /invalid/);
await as(PH, 'unregister_push_device', ['device-ph-C']);
await as(OTHER, 'unregister_push_device', ['device-ph-A']); // không gỡ được máy của người khác
assert.equal((await db.query(`select count(*)::int n from public.user_devices`)).rows[0].n, 2);

// 2. Bệnh nhân gọi: đổ chuông mọi máy của dược sĩ + token cũ (app chưa cập nhật).
const start = await call('call_start', [PAT, S1, 'VIDEO']);
assert.deepEqual(sorted(start.callee_tokens), ['tok-A', 'tok-B2']); // máy đã đăng ký; token cũ đi riêng
assert.equal(start.callee_id, PH);
assert.equal(start.callee_token, 'tok-ph-legacy');
const C1 = start.call_id;

// 3. Máy A nghe trước: thắng, trả token để báo các máy khác. Máy B nghe sau: 409. A xin lại token: được.
const joinA = await call('call_join', [PH, C1, 'device-ph-A']);
assert.equal(joinA.device, 'device-ph-A');
assert.deepEqual(sorted(joinA.answered_tokens), ['tok-A', 'tok-B2', 'tok-ph-legacy']);
await fails(call('call_join', [PH, C1, 'device-ph-B']), /conflict: answered on another device/);
await fails(call('call_join', [PH, C1, null]), /conflict: answered on another device/); // app cũ
assert.deepEqual((await call('call_join', [PH, C1, 'device-ph-A'])).answered_tokens, []);
assert.deepEqual((await call('call_join', [PAT, C1, null])).answered_tokens, []); // người gọi không chiếm

// 4. Máy B (thua) gác / đóng màn: không đóng cuộc của A.
const endB = await call('call_end', [PH, C1, 'device-ph-B']);
assert.equal(endB.ended, false);
assert.equal(endB.end_tokens, undefined);
assert.equal((await db.query(`select ended_at from public.call_records where id = $1`, [C1])).rows[0].ended_at, null);

// 5. A gác máy: kết thúc, báo mọi máy của hai bên đúng một lần.
const endA = await call('call_end', [PH, C1, 'device-ph-A']);
assert.equal(endA.ended, true);
assert.equal(endA.other_token, 'tok-pat');
assert.deepEqual(sorted(endA.end_tokens), ['tok-A', 'tok-B2', 'tok-pat', 'tok-ph-legacy']);
assert.equal((await call('call_end', [PH, C1, 'device-ph-A'])).end_tokens, undefined);

// 6. Không máy nào nghe: từ chối ở bất kỳ máy nào kết thúc cuộc gọi; người gọi huỷ cũng vậy.
const C2 = (await call('call_start', [PAT, S1, 'VOICE'])).call_id;
const decline = await call('call_end', [PH, C2, 'device-ph-B']);
assert.equal(decline.ended, true);
assert.ok(decline.end_tokens.includes('tok-A'));
await fails(call('call_join', [PH, C2, 'device-ph-A']), /conflict: call has ended/);
const C3 = (await call('call_start', [PAT, S1, 'VOICE'])).call_id;
assert.equal((await call('call_end', [PAT, C3, null])).ended, true);

// 7. Logout của ZegoCloud cũng báo mọi máy.
const C4 = (await call('call_start', [PH, S1, 'VOICE'])).call_id; // dược sĩ gọi bệnh nhân
await call('call_join', [PAT, C4, 'device-pat-1']);
const out = await call('call_event', [C4, PAT, 'logout', new Date().toISOString()]);
assert.deepEqual(sorted(out.end_tokens), ['tok-A', 'tok-B2', 'tok-pat', 'tok-ph-legacy']);

// 8. Client không đọc thẳng user_devices, không gọi hàm của service_role.
const priv = (await db.query(`select has_table_privilege('authenticated', 'public.user_devices', 'select') s,
  has_function_privilege('authenticated', 'public.call_join(uuid, uuid, text)', 'execute') j,
  has_function_privilege('authenticated', 'public.register_push_device(text, text)', 'execute') r`)).rows[0];
assert.deepEqual(priv, { s: false, j: false, r: true });

// 9. Đăng xuất: users.fcm_token chỉ bị gỡ khi đang là token của chính máy đăng xuất.
const userToken = async () => (await db.query(`select fcm_token from public.users where id = $1`, [PH])).rows[0].fcm_token;
await db.query(`update public.users set fcm_token = 'tok-A' where id = $1`, [PH]);
await as(PH, 'unregister_push_device', ['device-ph-B']);
assert.equal(await userToken(), 'tok-A');
await as(PH, 'unregister_push_device', ['device-ph-A']);
assert.equal(await userToken(), null);
assert.equal((await db.query(`select count(*)::int n from public.user_devices`)).rows[0].n, 0);

console.log('091 OK');
