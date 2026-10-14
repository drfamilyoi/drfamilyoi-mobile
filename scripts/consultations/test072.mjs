// Kiểm 072 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/consultations && npm install --no-save @electric-sql/pglite@0.5.8 && node test072.mjs
// Bảng nền: users / consultation_sessions dạng hosted sau 063–065, rồi chạy nguyên 061 và 072.
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const sql061 = readFileSync(new URL('../../migrations/061_call_records.sql', import.meta.url), 'utf8');
const sql072 = readFileSync(new URL('../../migrations/072_consultation_calls.sql', import.meta.url), 'utf8');
const db = await PGlite.create();
const PAT = '00000000-0000-0000-0000-00000000000a', OTHER = '00000000-0000-0000-0000-00000000000b',
      PH = '00000000-0000-0000-0000-0000000000a1',
      S1 = '10000000-0000-0000-0000-000000000001', S2 = '10000000-0000-0000-0000-000000000002',
      S3 = '10000000-0000-0000-0000-000000000003', NOPE = '99999999-0000-0000-0000-000000000000';

await db.exec(`
  create role anon; create role authenticated; create role service_role bypassrls;
  grant usage on schema public to anon, authenticated, service_role;
  create schema auth; create function auth.uid() returns uuid language sql as $$ select null::uuid $$;
  create table public.users (id uuid primary key, email varchar not null unique, full_name varchar not null,
    role varchar default 'PATIENT', fcm_token varchar, deleted_at timestamptz);
  create table public.consultation_sessions (id uuid primary key default gen_random_uuid(),
    patient_id uuid not null references public.users(id), pharmacist_id uuid not null references public.users(id),
    status varchar not null default 'PENDING', created_at timestamptz not null default now(),
    ended_at timestamptz, accepted_at timestamptz,
    check (status in ('PENDING','ACTIVE','REJECTED','CANCELLED','EXPIRED','COMPLETED')));
  insert into public.users (id, email, full_name, role, fcm_token) values
    ('${PAT}', 'pat@x', 'Nguyễn Thị Lan', 'PATIENT', 'tok-pat'), ('${OTHER}', 'o@x', 'Trần B', 'PATIENT', null),
    ('${PH}', 'ph@x', 'DS Hoàng Mai', 'PHARMACIST', 'tok-ph');
  insert into public.consultation_sessions (id, patient_id, pharmacist_id, status) values
    ('${S1}', '${PAT}', '${PH}', 'ACTIVE'), ('${S2}', '${PAT}', '${PH}', 'PENDING'),
    ('${S3}', '${PAT}', '${PH}', 'ACTIVE');
`);
await db.exec(sql061);
for (const run of [1, 2]) await db.exec(sql072); // chạy lại được

const one = async (q, p = []) => (await db.query(q, p)).rows[0];
const call = async (fn, args) => {
  const ph = args.map((_, i) => `$${i + 1}`).join(', ');
  return (await one(`select public.${fn}(${ph}) as r`, args)).r;
};
const fails = async (fn, args, prefix) => {
  await assert.rejects(call(fn, args), e => {
    assert.ok(e.message.startsWith(prefix), `${fn}: "${e.message}" should start with "${prefix}"`);
    return true;
  });
};
const row = id => one(`select *, connected_seconds from call_records where id = $1`, [id]);
const at = (base, sec) => new Date(Date.parse(base) + sec * 1000).toISOString();
let pass = 0;
const ok = name => { pass++; console.log('ok', name); };

// --- quyền ---
const grants = await one(`select has_function_privilege('authenticated', 'public.call_start(uuid,uuid,text)', 'EXECUTE') a,
  has_function_privilege('anon', 'public.call_event(uuid,uuid,text,timestamptz)', 'EXECUTE') b,
  has_function_privilege('service_role', 'public.call_end(uuid,uuid)', 'EXECUTE') c`);
assert.deepEqual(grants, { a: false, b: false, c: true });
ok('only service_role executes');

// --- bắt đầu ---
await fails('call_start', [PAT, S1, 'FAX'], 'invalid:');
await fails('call_start', [PAT, NOPE, 'VOICE'], 'not found:');
await fails('call_start', [OTHER, S1, 'VOICE'], 'forbidden: not a participant');
await fails('call_start', [PAT, S2, 'VOICE'], 'forbidden: session is not active');
ok('start refusals');
let r = await call('call_start', [PAT, S1, 'VIDEO']);
const C1 = r.call_id;
assert.equal(r.session_id, S1);
assert.equal(r.type, 'VIDEO');
assert.equal(r.caller_id, undefined); // không trả trường Java không đọc
assert.equal(r.callee_id, undefined);
assert.equal(r.caller_name, 'Nguyễn Thị Lan');
assert.equal(r.callee_token, 'tok-ph');
// call_event kẹp giờ về now(): lùi started_at 10 phút để các mốc t0 + n giây đều ở quá khứ.
const backdate = id => db.query(`update call_records set started_at = started_at - interval '10 minutes',
  created_at = created_at - interval '10 minutes' where id = $1`, [id]);
let c = await row(C1);
assert.equal(c.caller_id, PAT);
assert.equal(c.pharmacist_id, PH); // trigger 061
await fails('call_start', [PH, S1, 'VOICE'], 'conflict: a call is already in progress');
ok('start + concurrent call conflict');

// --- vào phòng ---
await fails('call_join', [OTHER, C1], 'forbidden:');
await fails('call_join', [PH, NOPE], 'not found:');
r = await call('call_join', [PH, C1]);
assert.deepEqual(r, { call_id: C1, session_id: S1, type: 'VIDEO' });
ok('join');

// --- sự kiện ZegoCloud ---
await backdate(C1); // sau kiểm tra trùng: cuộc đổ chuông quá 90 giây không còn chặn
c = await row(C1);
const t0 = c.started_at.toISOString();
await call('call_event', [C1, PAT, 'login', at(t0, 1)]); // người gọi vào: không kết nối
assert.equal((await row(C1)).connected_at, null);
await call('call_event', [NOPE, PH, 'login', at(t0, 2)]); // cuộc lạ: bỏ qua, không lỗi
await call('call_event', [C1, OTHER, 'login', at(t0, 2)]); // người lạ: bỏ qua
assert.equal((await row(C1)).connected_at, null);
await call('call_event', [C1, PH, 'login', at(t0, -30)]); // giờ trước started_at: kẹp về started_at
assert.equal((await row(C1)).connected_at.toISOString(), t0);
await call('call_event', [C1, PH, 'login', at(t0, 10)]); // gửi lại: không dời connected_at
assert.equal((await row(C1)).connected_at.toISOString(), t0);
ok('callee login connects, caller login does not');
await call('call_event', [C1, PAT, 'logout', at(t0, 75)]);
c = await row(C1);
assert.equal(c.ended_at.toISOString(), at(t0, 75));
assert.equal(c.connected_seconds, 75);
await call('call_event', [C1, PH, 'logout', at(t0, 90)]); // bên kia ra sau: không kéo dài
assert.equal((await row(C1)).ended_at.toISOString(), at(t0, 75));
await call('call_event', [C1, PH, 'login', at(t0, 95)]); // vào lại cuộc đã xong: không mở lại
assert.equal((await row(C1)).connected_seconds, 75);
ok('logout ends, never extends');
await fails('call_join', [PH, C1], 'conflict: call has ended');
r = await call('call_end', [PH, C1]); // bấm gác máy sau khi đã xong
assert.equal(r.ended, false);
assert.equal(r.other_token, null);
assert.equal(new Date(r.ended_at).toISOString(), at(t0, 75));
let p = await one(`select * from payable_calls where session_id = $1`, [S1]);
assert.equal(p.call_id, C1);
assert.equal(p.connected_seconds, 75);
ok('payable_calls shows the >=60 s call');

// --- gác máy trước khi kết nối (AC5) ---
r = await call('call_start', [PH, S1, 'VOICE']);
const C2 = r.call_id;
assert.equal(r.callee_token, 'tok-pat');
await fails('call_end', [OTHER, C2], 'forbidden:');
r = await call('call_end', [PH, C2]);
assert.equal(r.ended, true);
assert.equal(r.other_user_id, undefined);
assert.equal(r.other_token, 'tok-pat');
await call('call_event', [C2, PAT, 'login', new Date().toISOString()]); // callback tới muộn
c = await row(C2);
assert.equal(c.connected_at, null);
assert.equal(c.connected_seconds, 0);
ok('end before connect -> 0 s');

// --- cuộc ngắn: không vào payable_calls ---
r = await call('call_start', [PAT, S1, 'VOICE']);
const C3 = r.call_id;
await backdate(C3);
const t3 = (await row(C3)).started_at.toISOString();
await call('call_event', [C3, PH, 'login', at(t3, 2)]);
await call('call_event', [C3, PH, 'logout', at(t3, 40)]);
assert.equal((await row(C3)).connected_seconds, 38);
p = await one(`select call_id from payable_calls where session_id = $1`, [S1]);
assert.equal(p.call_id, C1); // vẫn một dòng mỗi phiên
ok('short call not payable');

// --- cuộc đổ chuông bị bỏ quên không chặn mãi ---
r = await call('call_start', [PAT, S1, 'VOICE']);
const C4 = r.call_id;
await db.query(`update call_records set started_at = started_at - interval '2 minutes', created_at = created_at - interval '2 minutes' where id = $1`, [C4]);
r = await call('call_start', [PH, S1, 'VIDEO']);
const C5 = r.call_id;
assert.notEqual((await row(C4)).ended_at, null);
assert.equal((await row(C4)).connected_seconds, 0);
ok('stale ringing call is closed by the next start');

// --- phiên kết thúc đóng cuộc đang mở (AC6) ---
await call('call_event', [C5, PAT, 'login', new Date().toISOString()]);
assert.notEqual((await row(C5)).connected_at, null);
await db.query(`update consultation_sessions set status = 'COMPLETED', ended_at = now() where id = $1`, [S1]);
c = await row(C5);
assert.notEqual(c.ended_at, null);
assert.ok(c.ended_at >= c.connected_at);
await fails('call_join', [PAT, C5], 'forbidden: session is not active');
await fails('call_start', [PAT, S1, 'VOICE'], 'forbidden: session is not active');
ok('session COMPLETED closes the open call');

// --- cập nhật phiên mà không đổi sang trạng thái khác ACTIVE: không đụng cuộc gọi ---
r = await call('call_start', [PH, S3, 'VOICE']);
await db.query(`update consultation_sessions set accepted_at = now() where id = $1`, [S3]);
await db.query(`update consultation_sessions set status = 'ACTIVE' where id = $1`, [S3]);
assert.equal((await row(r.call_id)).ended_at, null);
await db.query(`update consultation_sessions set status = 'CANCELLED' where id = $1`, [S3]);
assert.notEqual((await row(r.call_id)).ended_at, null);
ok('only leaving ACTIVE closes calls');

// --- callback có giờ ở tương lai (phát lại một callback đã ký): kẹp về now() ---
const S4 = '10000000-0000-0000-0000-000000000004';
await db.query(`insert into consultation_sessions (id, patient_id, pharmacist_id, status) values ($1, $2, $3, 'ACTIVE')`,
  [S4, PAT, PH]);
r = await call('call_start', [PAT, S4, 'VOICE']);
const C6 = r.call_id;
await call('call_event', [C6, PH, 'login', new Date(Date.now() + 3600_000).toISOString()]);
c = await row(C6);
assert.ok(c.connected_at.getTime() <= Date.now(), 'connected_at clamped to now');
await call('call_event', [C6, PAT, 'logout', new Date(Date.now() + 7200_000).toISOString()]);
c = await row(C6);
assert.ok(c.ended_at.getTime() <= Date.now(), 'ended_at clamped to now');
assert.ok(c.connected_seconds < 5, `connected_seconds ${c.connected_seconds}`);
ok('future callback times are clamped to now()');

// --- logout đã ký có mốc sớm hơn /end của app: ended_at lùi về mốc đó ---
const S5 = '10000000-0000-0000-0000-000000000005';
await db.query(`insert into consultation_sessions (id, patient_id, pharmacist_id, status) values ($1, $2, $3, 'ACTIVE')`,
  [S5, PAT, PH]);
r = await call('call_start', [PAT, S5, 'VIDEO']);
const C7 = r.call_id;
await backdate(C7);
const t7 = (await row(C7)).started_at.toISOString();
await call('call_event', [C7, PH, 'login', at(t7, 1)]);
await call('call_end', [PAT, C7]); // app gác máy lúc now() ≈ t7 + 600 s
assert.ok((await row(C7)).connected_seconds >= 590);
await call('call_event', [C7, PH, 'logout', at(t7, 70)]); // callback tới muộn, sự kiện xảy ra sớm hơn
c = await row(C7);
assert.equal(c.ended_at.toISOString(), at(t7, 70));
assert.equal(c.connected_seconds, 69);
await call('call_event', [C7, PAT, 'logout', at(t7, 300)]); // logout muộn hơn: không kéo dài
assert.equal((await row(C7)).ended_at.toISOString(), at(t7, 70));
ok('earlier signed logout pulls ended_at back after /end');

// --- login gửi lại tới sau khi cuộc đã đóng, nhưng xảy ra trước lúc đóng: vẫn kết nối ---
r = await call('call_start', [PH, S5, 'VOICE']);
const C8 = r.call_id;
await backdate(C8);
const t8 = (await row(C8)).started_at.toISOString();
await call('call_end', [PH, C8]); // ended_at = now() ≈ t8 + 600 s
assert.equal((await row(C8)).connected_at, null);
await call('call_event', [C8, PAT, 'login', at(t8, 5)]);
c = await row(C8);
assert.equal(c.connected_at.toISOString(), at(t8, 5));
await call('call_event', [C8, PAT, 'logout', at(t8, 80)]);
assert.equal((await row(C8)).connected_seconds, 75);
ok('late retried login before the end still connects');

// --- trigger chỉ khi RỜI ACTIVE: PENDING → CANCELLED không đóng cuộc nào ---
r = await call('call_start', [PAT, S5, 'VOICE']); // một cuộc đang mở ở phiên khác
await db.query(`update consultation_sessions set status = 'CANCELLED' where id = $1`, [S2]); // S2 đang PENDING
assert.equal((await row(r.call_id)).ended_at, null);
assert.equal((await one(`select count(*)::int n from pg_trigger where tgname = 'call_records_close_on_session_end'
  and pg_get_triggerdef(oid) like '%old.status%ACTIVE%'`)).n, 1);
ok('trigger fires only on leaving ACTIVE');

console.log(`\n${pass} checks passed`);
