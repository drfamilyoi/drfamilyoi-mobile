// Kiểm 073 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test073.mjs
// Bảng nền đúng dạng hosted (users, family_*, consultation_bookings của 068 rút gọn), rồi chạy
// nguyên 060, 067 và 073 (hai lần: chạy lại được).
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const mig = f => readFileSync(new URL(`../../migrations/${f}`, import.meta.url), 'utf8');
const db = await PGlite.create();
const id = n => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`;
const H0 = id(1), M0 = id(2), H = id(10), M = [11, 12, 13, 14, 15, 16].map(id), X = id(20),
      U = id(30), V = id(31), PH = id(40);

await db.exec(`
  create role anon; create role authenticated; create role service_role bypassrls;
  create function public.uuid_generate_v4() returns uuid language sql as $$ select gen_random_uuid() $$;
  create schema auth;
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  create schema private;
  grant usage on schema auth, public to anon, authenticated, service_role;
  grant usage on schema private to authenticated; -- như live: service_role không có usage trên private
  grant execute on function auth.uid() to anon, authenticated, service_role;
  create table public.users (id uuid primary key, email varchar not null unique, full_name varchar not null,
    role varchar default 'PATIENT', fcm_token varchar, avatar_url varchar, deleted_at timestamptz);
  create table public.consultation_sessions (id uuid primary key default uuid_generate_v4(),
    patient_id uuid references public.users(id), pharmacist_id uuid references public.users(id),
    status varchar default 'PENDING', created_at timestamptz default now());
  create table public.payments (id uuid primary key default uuid_generate_v4(),
    patient_id uuid references public.users(id), session_id uuid references public.consultation_sessions(id),
    amount numeric not null, currency varchar default 'VND', payment_method varchar, transaction_id varchar,
    status varchar default 'PENDING', created_at timestamptz default now(), paid_at timestamptz);
  create table public.family_relationships (id uuid primary key default uuid_generate_v4(),
    caregiver_id uuid references public.users(id), patient_id uuid references public.users(id),
    relationship varchar, can_edit boolean default false, created_at timestamptz default now(),
    leave_requested boolean default false);
  create table public.family_invites (id uuid primary key default uuid_generate_v4(),
    caregiver_id uuid not null references public.users(id), token varchar not null unique,
    status varchar default 'pending', expires_at timestamptz not null, created_at timestamptz default now(),
    invitee_id uuid references public.users(id));
  create table public.consultation_bookings (id uuid primary key default gen_random_uuid(),
    patient_id uuid not null references public.users(id), pharmacist_id uuid not null references public.users(id),
    starts_at timestamptz not null, ends_at timestamptz not null, expires_at timestamptz not null,
    status text not null default 'REQUESTED', reject_reason text, decided_at timestamptz,
    check (status in ('REQUESTED','CONFIRMED','REJECTED','EXPIRED','CANCELLED')));
  create table public.commercial_drugs (id uuid primary key default gen_random_uuid(), ten_thuoc text);
  create table public.medication_plans (id uuid primary key default gen_random_uuid(), patient_id uuid,
    status text, custom_medicine_name text, commercial_drug_id uuid, dosage text);
  create table public.medication_schedules (id uuid primary key default gen_random_uuid(), plan_id uuid);
  create table public.medication_logs (id uuid primary key default gen_random_uuid(), schedule_id uuid,
    status text, scheduled_date date, scheduled_time time, alerted_at timestamptz);
  alter table public.family_relationships enable row level security;
  alter table public.family_invites enable row level security;
  alter table public.consultation_bookings enable row level security;
  -- Như live (042): policy "groups member read" của 073 đọc family_relationships dưới RLS.
  create policy "family read own side" on public.family_relationships for select to authenticated
    using (auth.uid() = caregiver_id or auth.uid() = patient_id);
  insert into public.users (id, email, full_name, fcm_token) values
    ('${H0}', 'h0@x', 'Chủ cũ', null), ('${M0}', 'm0@x', 'Thành viên cũ', null),
    ('${H}', 'h@x', 'Chủ nhóm', 'tok-h'), ('${X}', 'x@x', 'Người lạ', null),
    ('${U}', 'u@x', 'U', 'tok-u'), ('${V}', 'v@x', 'V', 'tok-v'), ('${PH}', 'ph@x', 'DS Mai', 'tok-ph');
  insert into public.users (id, email, full_name, fcm_token)
    select m, 'm' || i || '@x', 'Thành viên ' || i, 'tok-m' || i
      from unnest(array['${M.join("','")}']::uuid[]) with ordinality as t(m, i);
  -- Có từ trước 073: phải được gắn vào một nhóm khi chạy migration.
  insert into public.family_relationships (caregiver_id, patient_id, relationship, created_at)
    values ('${H0}', '${M0}', 'Con', now() - interval '30 days');
`);
const grantDefaults = () => db.exec(`
  grant all on all tables in schema public to anon, authenticated, service_role;
  grant all on all sequences in schema public to anon, authenticated, service_role;`);
await grantDefaults();
await db.exec(mig('060_subscriptions_payments.sql'));
await db.exec(mig('067_consultation_eligibility.sql'));
for (const run of [1, 2]) await db.exec(mig('073_subscription_downgrade.sql'));

async function as(role, uid, sql) {
  await db.exec(`begin; set local role ${role}; select set_config('request.jwt.claim.sub', '${uid ?? ''}', true);`);
  try { return await db.query(sql); } finally { await db.exec('commit;'); }
}
const rows = async (role, uid, sql) => (await as(role, uid, sql)).rows;
const one = async (role, uid, sql) => (await rows(role, uid, sql))[0];
const svc = sql => one('service_role', null, sql);
const pg = async sql => (await db.query(sql)).rows; // postgres: không RLS, gọi được private.*
const fails = async (role, uid, sql, msg) => {
  await assert.rejects(as(role, uid, sql), { message: new RegExp(msg) }, sql);
  await db.exec('rollback;').catch(() => {});
};
let pass = 0;
const ok = name => { pass++; console.log('ok', name); };

// ---------------------------------------------------------------- §1 nhóm
{
  const g = await pg(`select id, host_id, name from family_groups where host_id = '${H0}'`);
  assert.equal(g.length, 1);
  const r = await pg(`select group_id from family_relationships where patient_id = '${M0}'`);
  assert.equal(r[0].group_id, g[0].id);
  ok('backfill: mỗi chủ nhóm cũ có một nhóm, thành viên cũ gắn vào nhóm đó');
}
// Năm thành viên vào nhóm mặc định của H (trigger tự tạo nhóm đầu tiên), mỗi người sau người trước.
for (let i = 0; i < 5; i++) {
  await db.exec(`insert into family_relationships (caregiver_id, patient_id, relationship, created_at)
    values ('${H}', '${M[i]}', 'Người thân', now() - interval '${10 - i} days')`);
}
const G1 = (await pg(`select id from family_groups where host_id = '${H}'`))[0].id;
assert.equal((await pg(`select count(*)::int n from family_relationships where group_id = '${G1}'`))[0].n, 5);
ok('trigger: thêm thành viên không kèm nhóm thì vào nhóm đầu tiên của chủ nhóm');

await assert.rejects(db.query(`insert into family_relationships (caregiver_id, patient_id, group_id)
  values ('${X}', '${M[5]}', '${G1}')`), /Nhóm không thuộc chủ nhóm này/);
ok('trigger: không gắn được vào nhóm của người khác');

{
  const mine = await rows('authenticated', H, `select * from get_my_family_groups()`);
  assert.deepEqual(mine.map(r => [r.name, r.frozen, r.capacity, r.member_count]), [['Gia đình của tôi', false, 5, 5]]);
  assert.equal((await rows('authenticated', X, `select * from get_my_family_groups()`)).length, 0);
  ok('get_my_family_groups: chỉ nhóm của chính mình');
}
await fails('authenticated', H, `select create_family_group('Nhà Quận 3')`, 'Gói Miễn phí chỉ có một nhóm');
await fails('authenticated', H, `select create_family_group('   ')`, 'Tên nhóm');
ok('create_family_group: gói Miễn phí không tạo được nhóm thứ hai');

{
  const g = await rows('authenticated', M[0], `select name from family_groups`);
  assert.deepEqual(g.map(r => r.name), ['Gia đình của tôi']);
  assert.equal((await rows('authenticated', X, `select * from family_groups`)).length, 0);
  ok('RLS family_groups: thành viên đọc được tên nhóm mình, người lạ không');
}

// ---------------------------------------------------------------- §2 hạn mức
const grantPkg = async (user, pkg) => {
  const p = await svc(`select * from create_subscription_payment('${user}', '${pkg}', 'VNPAY')`);
  await svc(`select activate_subscription('${p.reference}', ${p.amount}, 'T-${p.reference}')`);
};
const active = async (host, member) =>
  (await pg(`select private.member_active('${host}', '${member}') a`))[0].a;

assert.deepEqual(await Promise.all(M.slice(0, 5).map(m => active(H, m))), [true, true, true, true, false]);
ok('Miễn phí: nhóm 5 người kể cả chủ nhóm — thành viên vào sau cùng bị khoá');
{
  const r = await one('authenticated', H, `select private.can_access_patient('${M[4]}') a,
    private.can_access_patient('${M[3]}') b, private.can_edit_patient('${M[4]}') c,
    private.caregiver_of('${M[4]}', false) d`);
  assert.deepEqual(r, { a: false, b: true, c: false, d: false });
  const pts = await rows('authenticated', H, `select patient_id from get_accessible_patients()`);
  assert.equal(pts.length, 5); // bản thân + 4
  const mem = await rows('authenticated', H, `select patient_id, locked, group_id from get_family_group_members('${H}')`);
  assert.deepEqual(mem.filter(r => r.locked).map(r => r.patient_id), [M[4]]);
  assert.ok(mem.every(r => r.group_id === G1));
  ok('chủ nhóm mất quyền xem thành viên bị khoá; danh sách nhóm đánh dấu locked');
}
{
  const r = await one('authenticated', M[4], `select private.can_access_patient('${M[4]}') a`);
  assert.equal(r.a, true);
  ok('thành viên bị khoá vẫn xem được dữ liệu của chính mình');
}
await db.exec(`insert into family_invites (caregiver_id, token, expires_at, group_id)
  values ('${H}', 'T-FULL', now() + interval '1 day', '${G1}')`);
await fails('authenticated', X, `select accept_family_invite('T-FULL', 'Bạn')`, 'đã đủ người');
ok('accept_family_invite: nhóm Miễn phí đủ 5 người thì không nhận thêm');
await fails('authenticated', H, `select invite_family_member_by_email('x@x')`, 'đã đủ người');
ok('invite_family_member_by_email: nhóm Miễn phí đủ 5 người thì không mời thêm');
{
  // Nhắc người chăm sóc về liều trễ 45 phút: chỉ thành viên đang hoạt động (service_role, grant như live).
  for (const m of [M[0], M[4]]) {
    await db.exec(`
      with p as (insert into medication_plans (patient_id, status, custom_medicine_name, dosage)
                 values ('${m}', 'ACTIVE', 'Thuốc ${m.slice(-2)}', '1 viên') returning id),
           s as (insert into medication_schedules (plan_id) select id from p returning id)
      insert into medication_logs (schedule_id, status, scheduled_date, scheduled_time)
        select s.id, 'PENDING', (now() at time zone 'Asia/Ho_Chi_Minh' - interval '45 minutes')::date,
               (now() at time zone 'Asia/Ho_Chi_Minh' - interval '45 minutes')::time from s;`);
  }
  const r = await rows('service_role', null, `select patient_id, caregiver_id from claim_missed_dose_alerts(30)`);
  assert.deepEqual(r.map(x => [x.caregiver_id, x.patient_id]), [[H, M[0]]]);
  ok('claim_missed_dose_alerts (service_role): bỏ qua liều của thành viên bị khoá, báo thành viên hoạt động');
}

await grantPkg(H, 'GOLD');
assert.deepEqual(await Promise.all(M.slice(0, 5).map(m => active(H, m))), [true, true, true, true, true]);
const G2 = (await one('authenticated', H, `select create_family_group('Nhà Quận 3') id`)).id;
await db.exec(`insert into family_relationships (caregiver_id, patient_id, relationship, group_id)
  values ('${H}', '${M[5]}', 'Mẹ', '${G2}')`);
{
  const mine = await rows('authenticated', H, `select name, frozen, capacity, member_count from get_my_family_groups()`);
  assert.deepEqual(mine.map(r => [r.name, r.frozen, r.capacity, r.member_count]),
    [['Gia đình của tôi', false, 7, 5], ['Nhà Quận 3', false, 7, 1]]);
  ok('Gold: mở lại thành viên bị khoá, tạo được nhóm thứ hai, 7 người mỗi nhóm');
}
{
  const G3 = (await one('authenticated', H, `select create_family_group('Nhà Đà Lạt') id`)).id;
  await fails('authenticated', H, `select create_family_group('Nhà thứ tư')`, 'tối đa 3 nhóm');
  await db.exec(`insert into family_groups (host_id, name) values ('${H}', 'Nhóm lách hạn mức')`);
  const mine = await rows('authenticated', H, `select name, frozen from get_my_family_groups()`);
  assert.deepEqual(mine.map(r => [r.name, r.frozen]),
    [['Gia đình của tôi', false], ['Nhà Quận 3', false], ['Nhà Đà Lạt', false], ['Nhóm lách hạn mức', true]]);
  await db.exec(`delete from family_groups where host_id = '${H}' and name = 'Nhóm lách hạn mức'`);
  await db.exec(`delete from family_groups where id = '${G3}'`);
  ok('Gold: tối đa 3 nhóm, nhóm thứ tư bị từ chối (và nếu có thì đóng băng)');
}
assert.deepEqual((await db.query(`select code, max_groups from subscription_packages order by sort`)).rows,
  [{ code: 'FREE', max_groups: 1 }, { code: 'FAMILY', max_groups: 3 }, { code: 'GOLD', max_groups: 3 }]);
ok('hạn mức nhóm: Miễn phí 1, Gia đình 3, Gold 3');
{
  const m = await rows('authenticated', M[5], `select patient_id from get_family_group_members('${H}')`);
  assert.deepEqual(m.map(r => r.patient_id), [M[5]]);
  ok('thành viên chỉ thấy người trong nhóm của mình, không thấy nhóm khác của cùng chủ nhóm');
}
{
  // Email invites follow the selected group.
  const inv = await one('authenticated', H, `select invite_family_member_by_email('x@x', '${G2}') id`);
  const row = (await pg(`select group_id from family_invites where id = '${inv.id}'`))[0];
  assert.equal(row.group_id, G2);
  const dflt = await one('authenticated', H, `select invite_family_member_by_email('u@x') id`);
  assert.equal((await pg(`select group_id from family_invites where id = '${dflt.id}'`))[0].group_id, G1);
  ok('invite_family_member_by_email: theo nhóm được chọn, mặc định nhóm đầu');
}

// ---------------------------------------------------------------- §3 huỷ và hết hạn
{
  const g = await one('authenticated', H, `select has_function_privilege('authenticated', 'public.cancel_subscription(uuid,text,boolean)', 'EXECUTE') a,
    has_function_privilege('authenticated', 'public.claim_subscription_expiries()', 'EXECUTE') b,
    has_function_privilege('service_role', 'public.cancel_subscription(uuid,text,boolean)', 'EXECUTE') c`);
  assert.deepEqual(g, { a: false, b: false, c: true });
  ok('chỉ service_role huỷ gói và chạy job hết hạn');
}
const book = (patient, status, startsIn, expiresIn) => db.exec(`insert into consultation_bookings
  (patient_id, pharmacist_id, starts_at, ends_at, expires_at, status) values ('${patient}', '${PH}',
   now() + interval '${startsIn}', now() + interval '${startsIn}' + interval '30 minutes',
   now() + interval '${expiresIn}', '${status}')`);
await book(M[0], 'CONFIRMED', '2 days', '1 day');   // huỷ
await book(M[0], 'REQUESTED', '3 days', '1 day');   // huỷ
await book(M[0], 'REQUESTED', '4 days', '-1 hour'); // đã hết hạn chờ: để sweep 068 xử lý
await book(M[0], 'CONFIRMED', '-2 days', '-3 days'); // đã qua
await book(X, 'CONFIRMED', '5 days', '1 day');   // người lạ không có gói: cancel của H không được đụng
const statuses = async () => (await pg(`select status from consultation_bookings where patient_id = '${M[0]}'
  order by starts_at`)).map(r => r.status);

{
  const r = (await svc(`select cancel_subscription('${H}', null, true) r`)).r;
  assert.deepEqual(r.lockedMembers, ['Thành viên 5']);
  assert.deepEqual(r.frozenGroups, ['Nhà Quận 3']);
  assert.equal(r.bookings.length, 2);
  assert.equal((await svc(`select active_package('${H}') p`)).p, 'GOLD');
  assert.equal((await pg(`select status from consultation_bookings where patient_id = '${X}'`))[0].status, 'CONFIRMED');
  assert.deepEqual(await statuses(), ['CONFIRMED', 'CONFIRMED', 'REQUESTED', 'REQUESTED']);
  ok('xem trước = đúng việc huỷ sẽ làm, rồi hoàn tác hết');
}
{
  const r = (await svc(`select cancel_subscription('${H}', ' đổi ý ', false) r`)).r;
  assert.equal(r.token, 'tok-h');
  assert.deepEqual(r.subscriptions.map(s => s.packageName), ['Gold Health']);
  assert.equal(r.bookings[0].patientToken, 'tok-m1');
  assert.equal(r.bookings[0].pharmacistToken, 'tok-ph');
  assert.equal((await svc(`select active_package('${H}') p`)).p, 'FREE');
  const s = (await pg(`select cancelled_at, cancel_reason from subscriptions where user_id = '${H}'`))[0];
  assert.ok(s.cancelled_at);
  assert.equal(s.cancel_reason, 'đổi ý');
  assert.deepEqual(await statuses(), ['CONFIRMED', 'CANCELLED', 'CANCELLED', 'REQUESTED']);
  const reason = (await pg(`select distinct reject_reason from consultation_bookings where status = 'CANCELLED'`))[0];
  assert.equal(reason.reject_reason, 'Gói Gold đã kết thúc');
  assert.equal((await pg(`select status from consultation_bookings where patient_id = '${X}'`))[0].status, 'CONFIRMED');
  assert.equal(await active(H, M[5]), false); // Nhà Quận 3 đóng băng
  assert.equal(await active(H, M[4]), false); // vượt 5 người
  ok('huỷ: hết gói ngay, khoá thành viên, đóng băng nhóm thứ hai, huỷ lịch sắp tới và trả khung giờ');
}
await fails('service_role', null, `select cancel_subscription('${H}', null, false)`, '^conflict:');
await fails('service_role', null, `select cancel_subscription('${H}', repeat('x', 501), false)`, '^invalid:');
ok('huỷ lần hai: conflict, không đổi gì; lý do quá dài: invalid');

await db.exec(`insert into family_invites (caregiver_id, token, expires_at, group_id)
  values ('${H}', 'T-FROZEN', now() + interval '1 day', '${G2}')`);
await fails('authenticated', X, `select accept_family_invite('T-FROZEN', 'Bạn')`, 'tạm khoá');
ok('không vào được nhóm đóng băng');
await fails('authenticated', H, `select invite_family_member_by_email('v@x', '${G2}')`, 'tạm khoá');
ok('invite_family_member_by_email: không mời được vào nhóm đóng băng');

{
  await grantPkg(H, 'GOLD');
  const s = (await pg(`select starts_at from subscriptions where user_id = '${H}' and cancelled_at is null`))[0];
  assert.ok(Date.now() - Date.parse(s.starts_at) < 60_000, 'kỳ mới bắt đầu ngay, không nối sau kỳ đã huỷ');
  assert.equal(await active(H, M[4]), true);
  assert.equal(await active(H, M[5]), true);
  assert.deepEqual(await statuses(), ['CONFIRMED', 'CANCELLED', 'CANCELLED', 'REQUESTED']);
  ok('mua lại: mở lại nhóm và thành viên; lịch đã huỷ không quay lại');
}
{
  await grantPkg(U, 'FAMILY');
  await db.exec(`update subscriptions set starts_at = now() - interval '40 days', ends_at = now() - interval '1 hour'
    where user_id = '${U}'`);
  await grantPkg(V, 'GOLD');
  await grantPkg(V, 'GOLD'); // kỳ thứ hai nối tiếp
  await db.exec(`update subscriptions set starts_at = starts_at - interval '32 days', ends_at = ends_at - interval '32 days'
    where user_id = '${V}'`); // kỳ đầu đã hết (1 tháng ≤ 31 ngày), kỳ hai đang chạy
  await book(U, 'CONFIRMED', '1 day', '12 hours');
  const r = (await svc(`select claim_subscription_expiries() r`)).r;
  assert.deepEqual(r.expired.map(e => [e.userId, e.packageName, e.currentName, e.token]),
    [[U, 'Gia đình', 'Miễn phí', 'tok-u']]);
  assert.equal(r.bookings.length, 2); // lịch của U và lịch của X (quét toàn cục)
  const again = (await svc(`select claim_subscription_expiries() r`)).r;
  assert.deepEqual(again, { expired: [], bookings: [] });
  const v = await pg(`select count(*)::int n from subscriptions where user_id = '${V}' and expiry_notified_at is not null`);
  assert.equal(v[0].n, 1);
  ok('job hết hạn: báo một lần; gói nối tiếp không báo; chạy lại không đổi gì');
}
console.log(`\n${pass} checks passed`);
