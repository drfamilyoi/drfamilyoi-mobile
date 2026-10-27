// Kiểm 082 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test082.mjs
//
// Bảng nền dựng đúng dạng hosted (cột lấy từ information_schema ngày 27/10/2026), dạng TRƯỚC các
// migration được nạp thật: 060, 063, 064, 065, 067, 068, 018 (khoá cột), 073. Rồi 082 chạy HAI lần
// (chạy lại được). 063/064 cho dfoi_consultation.request_api('create'), 065 cho consult_end và
// admin_update_report — nạp thật, không stub.
// Ngoài bộ đó, dựng tay theo dạng live (không nạp migration của chúng):
//   call_records (061 + 072 + 074), dfoi_consultation.room_receipts (074_consultation_attention),
//   availability_periods, payout_accounts, family_*, medication_* (chỉ để 073 nạp được).
// Như Supabase: default privileges của schema public cấp mọi bảng/hàm mới cho anon/authenticated,
// nên hàm nào của 082 quên revoke là test quyền bắt được.
//
// Thêm ca cho các mục sau: dùng section() + check(); seed bằng seedUser/seedPharmacist; đổi người
// bằng asUser(uid, sql) hoặc as(role, uid, sql).
import { PGlite } from '@electric-sql/pglite';
import { btree_gist } from '@electric-sql/pglite/contrib/btree_gist';
import { readFileSync } from 'node:fs';
import { randomUUID } from 'node:crypto';
import assert from 'node:assert/strict';

const mig = f => readFileSync(new URL(`../../migrations/${f}`, import.meta.url), 'utf8');
const db = await PGlite.create({ extensions: { btree_gist } });

await db.exec(`
  create role anon; create role authenticated; create role service_role bypassrls;
  create schema extensions;
  create function public.uuid_generate_v4() returns uuid language sql as $$ select gen_random_uuid() $$;
  create schema auth;
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  create schema private;
  grant usage on schema auth, public to anon, authenticated, service_role;
  grant usage on schema private to authenticated; -- như live: service_role không có usage trên private
  grant execute on function auth.uid() to anon, authenticated, service_role;
  -- Như Supabase: đối tượng mới trong public tự cấp cho cả ba role.
  alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
  alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
  alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;

  create table public.users (id uuid primary key, email varchar not null unique, full_name varchar not null,
    role varchar default 'PATIENT', fcm_token varchar, avatar_url text,
    created_at timestamptz default current_timestamp, updated_at timestamptz default current_timestamp,
    phone varchar, address varchar, deleted_at timestamptz, rating_avg numeric default 0.0,
    rating_count integer default 0, banned_at timestamptz, ban_reason text);
  -- Rút gọn: live còn nhiều cột NOT NULL (giấy tờ, ngân hàng) mà 082 không đọc.
  create table public.pharmacist_applications (id uuid primary key default uuid_generate_v4(),
    user_id uuid not null references public.users(id) on delete cascade,
    status text not null default 'PENDING' check (status in ('PENDING','APPROVED','REJECTED')),
    years_experience integer, created_at timestamptz not null default now());
  create table public.pharmacist_profiles (user_id uuid primary key references public.users(id) on delete cascade,
    application_id uuid references public.pharmacist_applications(id), licence_number text not null,
    licence_issuer text, licence_expires_on date, workplace text, years_experience integer, bio text,
    specialties text[] not null default '{}', languages text[] not null default '{Tiếng Việt}',
    on_duty boolean not null default false, suspended boolean not null default false, suspension_reason text,
    booking_slot_minutes integer not null default 30 check (booking_slot_minutes in (20, 30, 45)),
    created_at timestamptz not null default now(), updated_at timestamptz not null default now());
  alter table public.pharmacist_profiles enable row level security;
  create policy profiles_read on public.pharmacist_profiles for select using (auth.uid() is not null);
  create policy profiles_own_update on public.pharmacist_profiles
    for update using (user_id = auth.uid()) with check (user_id = auth.uid());
  create table public.availability_periods (id uuid primary key default uuid_generate_v4(),
    user_id uuid not null references public.users(id), weekday smallint not null,
    starts_at time not null, ends_at time not null, created_at timestamptz not null default now());
  create table public.payout_accounts (id uuid primary key default uuid_generate_v4(),
    user_id uuid not null references public.users(id), bank_name text not null, account_number text not null,
    account_holder_name text not null, payment_qr_path text, status text not null default 'PENDING',
    verified_by uuid, verified_at timestamptz, created_at timestamptz not null default now(),
    rejection_reason text, bank_bin text);
  -- Dạng trước 063 (063 thêm accepted_at, ended_by, request_note; 065 thêm rated_at).
  create table public.consultation_sessions (id uuid primary key default uuid_generate_v4(),
    patient_id uuid references public.users(id), pharmacist_id uuid references public.users(id),
    topic varchar, status varchar default 'PENDING', rating integer, feedback text,
    created_at timestamptz default current_timestamp, ended_at timestamptz, cancelled_by uuid,
    cancellation_reason text);
  -- Dạng trước 065; message_sequence (066) không cần ở đây.
  create table public.chat_messages (id uuid primary key default uuid_generate_v4(),
    session_id uuid references public.consultation_sessions(id) on delete cascade,
    sender_id uuid references public.users(id) on delete cascade, message_type varchar default 'TEXT',
    content text not null, is_read boolean default false, created_at timestamptz default current_timestamp);
  create table public.reports (id uuid primary key default uuid_generate_v4(),
    reporter_id uuid references public.users(id) on delete cascade,
    session_id uuid references public.consultation_sessions(id) on delete set null,
    reason text not null, status varchar default 'PENDING', admin_notes text,
    created_at timestamptz default current_timestamp, topic text, reference text);
  -- Dạng live sau 061 + 072 + 074 (không nạp các file đó).
  create table public.call_records (id uuid primary key default gen_random_uuid(),
    session_id uuid not null references public.consultation_sessions(id),
    pharmacist_id uuid not null references public.users(id), patient_id uuid not null references public.users(id),
    type text not null check (type in ('VOICE','VIDEO')), started_at timestamptz not null default now(),
    connected_at timestamptz, ended_at timestamptz,
    connected_seconds integer generated always as (extract(epoch from (ended_at - connected_at))::integer) stored,
    created_at timestamptz not null default now(), caller_id uuid references public.users(id),
    caller_joined_at timestamptz, callee_joined_at timestamptz, end_notified_at timestamptz);
  create table public.payments (id uuid primary key default uuid_generate_v4(),
    patient_id uuid references public.users(id), session_id uuid references public.consultation_sessions(id),
    amount numeric not null, currency varchar default 'VND', payment_method varchar, transaction_id varchar,
    status varchar default 'PENDING', created_at timestamptz default now(), paid_at timestamptz);
  -- Chỉ để 073 nạp được.
  create table public.family_relationships (id uuid primary key default uuid_generate_v4(),
    caregiver_id uuid references public.users(id), patient_id uuid references public.users(id),
    relationship varchar, can_edit boolean default false, created_at timestamptz default now(),
    leave_requested boolean default false);
  create table public.family_invites (id uuid primary key default uuid_generate_v4(),
    caregiver_id uuid not null references public.users(id), token varchar not null unique,
    status varchar default 'pending', expires_at timestamptz not null, created_at timestamptz default now(),
    invitee_id uuid references public.users(id));
  alter table public.family_relationships enable row level security;
  alter table public.family_invites enable row level security;
  create table public.commercial_drugs (id uuid primary key default gen_random_uuid(), ten_thuoc text);
  create table public.medication_plans (id uuid primary key default gen_random_uuid(), patient_id uuid,
    status text, custom_medicine_name text, commercial_drug_id uuid, dosage text);
  create table public.medication_schedules (id uuid primary key default gen_random_uuid(), plan_id uuid);
  create table public.medication_logs (id uuid primary key default gen_random_uuid(), schedule_id uuid,
    status text, scheduled_date date, scheduled_time time, alerted_at timestamptz);
`);

for (const f of ['060_subscriptions_payments.sql', '063_consultation_request_api.sql',
  '064_consultation_pharmacist_decisions.sql', '065_consultation_workspace.sql',
  '067_consultation_eligibility.sql', '068_consultation_bookings.sql',
  '018_pharmacist_profiles_columns.sql', '073_subscription_downgrade.sql']) await db.exec(mig(f));
// 074_consultation_attention: ai đã vào phòng của phiên (dạng live).
await db.exec(`create table dfoi_consultation.room_receipts (
  session_id uuid not null references public.consultation_sessions(id), user_id uuid not null references public.users(id),
  seen_sequence bigint not null default 0, entered_at timestamptz not null default now(),
  primary key (session_id, user_id))`);

// ---------------------------------------------------------------- công cụ
async function as(role, uid, sql, params) {
  await db.exec(`begin; set local role ${role}; select set_config('request.jwt.claim.sub', '${uid ?? ''}', true);`);
  try { return await db.query(sql, params); } finally { await db.exec('commit;'); }
}
const rows = async (role, uid, sql, params) => (await as(role, uid, sql, params)).rows;
const one = async (role, uid, sql, params) => (await rows(role, uid, sql, params))[0];
const svc = (sql, params) => one('service_role', null, sql, params);
const asUser = (uid, sql, params) => rows('authenticated', uid, sql, params);
const pg = async (sql, params) => (await db.query(sql, params)).rows; // postgres: bỏ qua RLS, gọi được private.*
const pg1 = async (sql, params) => (await pg(sql, params))[0];
const fails = async (promise, msg) => {
  await assert.rejects(promise, e => { assert.match(e.message, new RegExp(msg)); return true; });
  await db.exec('rollback;').catch(() => {});
};
// Bảng mà client không được thấy: hoặc bị từ chối quyền, hoặc 0 dòng.
const invisible = async (uid, table) => {
  try { assert.equal((await asUser(uid, `select count(*)::int n from ${table}`))[0].n, 0, table); }
  catch (e) { if (!/permission denied/.test(e.message)) throw e; }
};

let pass = 0, failed = 0;
const section = name => console.log(`\n-- ${name}`);
async function check(name, fn) {
  try { await fn(); pass++; console.log('ok   ', name); }
  catch (e) {
    failed++; console.log('FAIL ', name, '\n       ', String(e.message).split('\n')[0]);
    await db.exec('rollback;').catch(() => {});
  }
}

let seq = 0;
async function seedUser(name, role = 'PATIENT', token = null) {
  const id = randomUUID();
  await pg(`insert into users (id, email, full_name, role, fcm_token) values ($1, $2, $3, $4, $5)`,
    [id, `u${++seq}@x`, name, role, token]);
  return id;
}
// app: trạng thái hồ sơ đăng ký; chỉ APPROVED mới có users.role = PHARMACIST (như trigger 013).
async function seedPharmacist({ name = 'DS', years = null, onDuty = false, suspended = false, app = 'APPROVED',
  slotMinutes = 30, token = null } = {}) {
  const id = await seedUser(name, app === 'APPROVED' ? 'PHARMACIST' : 'PATIENT', token);
  const a = await pg1(`insert into pharmacist_applications (user_id, status, years_experience) values ($1, $2, $3)
    returning id`, [id, app, years]);
  await pg(`insert into pharmacist_profiles (user_id, application_id, licence_number, years_experience, on_duty,
    suspended, booking_slot_minutes) values ($1, $2, 'CCHN-' || $3, $4, $5, $6, $7)`,
    [id, a.id, seq, years, onDuty, suspended, slotMinutes]);
  return id;
}
const fee = async uid => {
  const r = await svc(`select tier::int, multiplier::float8 m, fee_vnd from consultation_fee($1)`, [uid]);
  return r && [r.tier, r.m, r.fee_vnd];
};

// ---------------------------------------------------------------- trước 082
const SUB_U = await seedUser('Người mua Gia đình');
const GOLD_U = await seedUser('Người có Gold');
const buy = async (user, pkg) => {
  const p = await svc(`select * from create_subscription_payment($1, $2, 'VNPAY')`, [user, pkg]);
  await svc(`select activate_subscription($1, $2, $3)`, [p.reference, p.amount, `T-${p.reference}`]);
  return p;
};
const OLD_PAY = await buy(SUB_U, 'FAMILY');
await buy(GOLD_U, 'GOLD');
await buy(GOLD_U, 'GOLD'); // gia hạn sớm: kỳ thứ hai bắt đầu trong tương lai

for (const run of [1, 2]) {
  try { await db.exec(mig('082_consultation_payments.sql')); }
  catch (e) { console.log(`082 lần chạy ${run} lỗi: ${e.message}`); process.exit(1); }
}
console.log('082 chạy hai lần: ok');

// ================================================================ §1 giá theo kinh nghiệm
section('§1 giá tư vấn, bậc kinh nghiệm');
const ADMIN = await seedUser('Admin', 'ADMIN');
const D0 = await seedPharmacist({ name: 'DS 0 năm', years: 0 });
const D3 = await seedPharmacist({ name: 'DS 3 năm', years: 3 });
const D6 = await seedPharmacist({ name: 'DS 6 năm', years: 6 });
const D10 = await seedPharmacist({ name: 'DS 10 năm', years: 10 });
const DNULL = await seedPharmacist({ name: 'DS chưa khai' });
const DNEG = await seedPharmacist({ name: 'DS âm', years: -2 });
const DSUS = await seedPharmacist({ name: 'DS tạm ngưng', years: 6, suspended: true });
const DPEND = await seedPharmacist({ name: 'DS chờ duyệt', years: 6, app: 'PENDING' });

await check('seed: 30.000₫, hoa hồng 0.30, 4 bậc', async () => {
  const s = await pg1(`select base_fee_vnd, commission_rate::text r from platform_settings`);
  assert.deepEqual(s, { base_fee_vnd: 30000, r: '0.3000' });
  const t = await pg(`select tier::int, min_years, multiplier::text m from consultation_price_tiers order by tier`);
  assert.deepEqual(t.map(x => [x.tier, x.min_years, x.m]), [[1, 0, '1.0'], [2, 3, '1.5'], [3, 5, '2.0'], [4, 10, '3.0']]);
});
await check('consultation_fee: 0/3/6/10 năm, chưa khai và số âm là bậc 1', async () => {
  assert.deepEqual(await fee(D0), [1, 1.0, 30000]);
  assert.deepEqual(await fee(D3), [2, 1.5, 45000]);
  assert.deepEqual(await fee(D6), [3, 2.0, 60000]);
  assert.deepEqual(await fee(D10), [4, 3.0, 90000]);
  assert.deepEqual(await fee(DNULL), [1, 1.0, 30000]);
  assert.deepEqual(await fee(DNEG), [1, 1.0, 30000]);
});
await check('consultation_fee: tạm ngưng, hồ sơ chờ duyệt, người thường → không có dòng', async () => {
  assert.equal(await fee(DSUS), undefined);
  assert.equal(await fee(DPEND), undefined);
  assert.equal(await fee(SUB_U), undefined);
});
await check('consultation_fees: nhiều dược sĩ một lần, bỏ người không đủ điều kiện', async () => {
  const r = await pg(`select pharmacist_id, tier::int, fee_vnd from consultation_fees($1::uuid[]) order by fee_vnd`,
    [[D0, D6, D10, DSUS]]);
  assert.deepEqual(r.map(x => [x.pharmacist_id, x.tier, x.fee_vnd]), [[D0, 1, 30000], [D6, 3, 60000], [D10, 4, 90000]]);
});
await check('consultation_fee: dược sĩ tự đọc giá của mình (authenticated)', async () => {
  const r = (await asUser(D6, `select fee_vnd from consultation_fee($1)`, [D6]))[0];
  assert.equal(r.fee_vnd, 60000);
});
await check('admin_set_years_experience: chỉ Admin, 0–80 năm', async () => {
  await fails(svc(`select admin_set_years_experience($1, $2, 11)`, [D0, D0]), '^forbidden:');
  await fails(svc(`select admin_set_years_experience($1, $2, 81)`, [ADMIN, D0]), '^invalid: years');
  await fails(svc(`select admin_set_years_experience($1, $2, null)`, [ADMIN, D0]), '^invalid: years');
  const r = (await svc(`select admin_set_years_experience($1, $2, 11) r`, [ADMIN, D0])).r;
  assert.deepEqual(r, { pharmacistId: D0, years: 11, tier: 4, feeVnd: 90000 });
  await svc(`select admin_set_years_experience($1, $2, 0)`, [ADMIN, D0]);
  assert.deepEqual(await fee(D0), [1, 1.0, 30000]);
});
const TIERS = JSON.stringify([{ tier: 1, minYears: 0, multiplier: 1.0 }, { tier: 2, minYears: 3, multiplier: 1.5 },
  { tier: 3, minYears: 5, multiplier: 2.0 }, { tier: 4, minYears: 10, multiplier: 3.0 }]);
await check('admin_update_pricing: bậc phải có minYears 0; giá mới áp ngay', async () => {
  await fails(svc(`select admin_update_pricing($1, 40000, 0.25, $2)`,
    [ADMIN, JSON.stringify([{ tier: 1, minYears: 1, multiplier: 1 }])]), '^invalid: tiers');
  await fails(svc(`select admin_update_pricing($1, 40000, 0.25, $2)`,
    [ADMIN, JSON.stringify([{ tier: 1, minYears: 0, multiplier: 1 }, { tier: 1, minYears: 3, multiplier: 2 }])]), '^invalid: tiers');
  await fails(svc(`select admin_update_pricing($1, 40000, 0.25, $2)`,
    [ADMIN, JSON.stringify([{ tier: 'a', minYears: 0, multiplier: 1 }])]), '^invalid: tiers');
  await fails(svc(`select admin_update_pricing($1, 40000, 1.5, $2)`, [ADMIN, TIERS]), '^invalid:');
  await fails(svc(`select admin_update_pricing($1, 40000, 0.25, $2)`, [D0, TIERS]), '^forbidden:');
  const r = (await svc(`select admin_update_pricing($1, 40000, 0.25, $2) r`, [ADMIN,
    JSON.stringify([{ tier: 1, minYears: 0, multiplier: 1 }, { tier: 2, minYears: 4, multiplier: 2.5 }])])).r;
  assert.equal(r.baseFeeVnd, 40000);
  assert.equal(r.commissionRate, 0.25);
  assert.equal(r.tiers.length, 2);
  assert.equal(r.updatedBy, ADMIN);
  assert.deepEqual(await fee(D0), [1, 1.0, 40000]);
  assert.deepEqual(await fee(D6), [2, 2.5, 100000]);
  // Trả về giá mặc định cho các mục sau.
  await svc(`select admin_update_pricing($1, 30000, 0.30, $2)`, [ADMIN, TIERS]);
  assert.deepEqual(await fee(D6), [3, 2.0, 60000]);
});
await check('admin_update_pricing: hệ số quá một chữ số thập phân bị từ chối', async () => {
  await fails(svc(`select admin_update_pricing($1, 30000, 0.30, $2)`,
    [ADMIN, JSON.stringify([{ tier: 1, minYears: 0, multiplier: 1.25 }])]), '^invalid: tiers');
});
await check('chạy lại 082 sau khi Admin sửa giá: bậc giá giữ nguyên, không lỗi', async () => {
  const custom = JSON.stringify([{ tier: 1, minYears: 0, multiplier: 1 }, { tier: 2, minYears: 2, multiplier: 1.5 },
    { tier: 3, minYears: 10, multiplier: 5 }]);
  await svc(`select admin_update_pricing($1, 35000, 0.20, $2)`, [ADMIN, custom]);
  const snap = async () => ({
    t: await pg(`select tier::int, min_years, multiplier::text m from consultation_price_tiers order by tier`),
    s: await pg1(`select base_fee_vnd, commission_rate::text r from platform_settings`) });
  const before = await snap();
  await db.exec(mig('082_consultation_payments.sql'));
  assert.deepEqual(await snap(), before);
  assert.equal(before.t.length, 3);
  await svc(`select admin_update_pricing($1, 30000, 0.30, $2)`, [ADMIN, TIERS]);
});
await check('quyền: anon không đọc platform_settings, không gọi consultation_fee', async () => {
  await fails(as('anon', null, `select * from platform_settings`), 'permission denied');
  await fails(as('anon', null, `select * from consultation_fee(gen_random_uuid())`), 'permission denied');
});
await check('quyền: client đọc bảng giá, không gọi được hàm của BE/Admin', async () => {
  assert.equal((await asUser(D0, `select count(*)::int n from consultation_price_tiers`))[0].n, 4);
  assert.equal((await asUser(D0, `select count(*)::int n from platform_settings`))[0].n, 1);
  for (const f of ['consultation_fees(array[gen_random_uuid()])',
    `admin_set_years_experience('${ADMIN}', '${D0}', 3)`, `admin_update_pricing('${ADMIN}', 1, 0.1, '[]')`]) {
    await fails(asUser(ADMIN, `select ${f}`), 'permission denied');
  }
  await fails(asUser(ADMIN, `update platform_settings set base_fee_vnd = 1`), 'permission denied');
});
await check('dược sĩ không tự sửa được số năm kinh nghiệm, vẫn sửa được bio', async () => {
  await fails(asUser(D6, `update pharmacist_profiles set years_experience = 20 where user_id = '${D6}'`), 'permission denied');
  await asUser(D6, `update pharmacist_profiles set bio = 'x' where user_id = '${D6}'`);
  assert.deepEqual(await pg1(`select bio, years_experience from pharmacist_profiles where user_id = $1`, [D6]),
    { bio: 'x', years_experience: 6 });
});

// ================================================================ §2 sổ tiền, giữ khung, hoá đơn, Gold
section('§2 cột thanh toán, giữ khung, thu nhập, hoá đơn, outbox, bỏ Gold');
const P2 = await seedUser('Bệnh nhân P2'), Q2 = await seedUser('Bệnh nhân Q2');
const H2 = await seedPharmacist({ name: 'DS H2', years: 6 }), H3 = await seedPharmacist({ name: 'DS H3', years: 0 });
// Thanh toán tư vấn ghi thẳng (hàm mở checkout là việc của §3).
const consultPayment = async ({ patient, pharmacist, amount = 60000, status = 'PENDING', session = null }) =>
  (await pg1(`insert into payments (patient_id, pharmacist_id, purpose, amount, list_price_vnd, tier, multiplier,
      gateway, payment_method, status, request, session_id)
    values ($1, $2, 'CONSULTATION', $3::integer, $3::integer, 3, 2.0, 'VNPAY', 'VNPAY', $4, '{"topic":"Huyết áp"}', $5)
    returning id`,
    [patient, pharmacist, amount, status, session])).id;
const newSession = async (patient, pharmacist, status = 'COMPLETED') =>
  (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, topic, status, accepted_at, ended_at)
    values ($1, $2, 'Huyết áp', $3, now() - interval '20 minutes', now()) returning id`, [patient, pharmacist, status])).id;

await check('chạy lại không nhân đôi ràng buộc/chỉ mục của payments', async () => {
  const r = await pg1(`select count(*) filter (where contype = 'u')::int u, count(*) filter (where contype = 'f')::int f
    from pg_constraint where conrelid = 'public.payments'::regclass`);
  // u: chỉ booking_id (order_code/reference là unique index của 060); f: patient, session, package,
  // pharmacist, booking, refund_report
  assert.deepEqual(r, { u: 1, f: 6 });
});
await check('hàng cũ còn nguyên, purpose = SUBSCRIPTION', async () => {
  const r = await pg1(`select purpose, status, package from payments where id = $1`, [OLD_PAY.id]);
  assert.deepEqual(r, { purpose: 'SUBSCRIPTION', status: 'PAID', package: 'FAMILY' });
});
await check('ràng buộc: thanh toán tư vấn phải đủ dược sĩ/yêu cầu/giá; trạng thái và lý do hoàn tiền hợp lệ', async () => {
  await fails(pg(`insert into payments (patient_id, purpose, amount, list_price_vnd, tier, multiplier, gateway, request)
    values ($1, 'CONSULTATION', 60000, 60000, 3, 2.0, 'VNPAY', '{}')`, [P2]), 'payments_consultation_shape');
  await fails(pg(`insert into payments (patient_id, purpose, amount) values ($1, 'GIFT', 1)`, [P2]), 'payments_purpose_check');
  await fails(pg(`insert into payments (patient_id, amount, status) values ($1, 1, 'BOGUS')`, [P2]), 'payments_status_check');
  const id = await consultPayment({ patient: P2, pharmacist: H2, status: 'PAID' });
  await fails(pg(`update payments set status = 'REFUND_PENDING', refund_reason = 'WHATEVER' where id = $1`, [id]),
    'payments_refund_reason_check');
  await pg(`update payments set status = 'REFUND_PENDING', refund_reason = 'REJECTED' where id = $1`, [id]);
});
await check('chỉ mục và policy: có index mới; policy dùng (select auth.uid())', async () => {
  const ix = (await pg(`select indexname from pg_indexes where schemaname = 'public'`)).map(r => r.indexname);
  const has = (t, col) => ix.some(n => n.startsWith(t) && n.includes(col));
  assert.ok(has('payments_', 'pharmacist'), 'payments(pharmacist_id)');
  assert.ok(has('consultation_invoices_', 'patient'), 'invoices(patient_id)');
  assert.ok(has('consultation_invoices_', 'pharmacist'), 'invoices(pharmacist_id)');
  const pol = await pg(`select policyname, qual from pg_policies where policyname in
    ('payments read as pharmacist', 'earnings read own', 'invoices read own', 'settings read', 'tiers read')`);
  assert.equal(pol.length, 5);
  for (const p of pol) if (p.qual !== 'true') assert.match(p.qual, /SELECT auth\.uid\(\)/i, p.policyname);
});
await check('một phiên chỉ có một thanh toán tư vấn', async () => {
  const s = await newSession(P2, H2, 'PENDING');
  await consultPayment({ patient: P2, pharmacist: H2, session: s });
  await fails(consultPayment({ patient: P2, pharmacist: H2, session: s }), 'duplicate key');
});
await check('giữ khung: ends_at phải sau starts_at', async () => {
  const pay = await consultPayment({ patient: P2, pharmacist: H3 });
  await fails(pg(`insert into consultation_slot_holds (payment_id, patient_id, pharmacist_id, starts_at, ends_at, expires_at)
    values ($1, $2, $3, now() + interval '5 days', now() + interval '5 days', now() + interval '5 minutes')`, [pay, P2, H3]),
    'consultation_slot_holds_window');
});
await check('giữ khung: hai khung còn hiệu lực không chồng nhau; nhả khung đầu thì khung sau vào được', async () => {
  const hold = async (patient, startMin, endMin) => (await pg1(`insert into consultation_slot_holds
      (payment_id, patient_id, pharmacist_id, starts_at, ends_at, expires_at)
    values ($1, $2, $3, date_trunc('hour', now()) + interval '3 days' + make_interval(mins => $4),
            date_trunc('hour', now()) + interval '3 days' + make_interval(mins => $5), now() + interval '5 minutes')
    returning id`, [await consultPayment({ patient, pharmacist: H3 }), patient, H3, startMin, endMin])).id;
  const first = await hold(P2, 0, 30);
  await fails(hold(Q2, 15, 45), 'consultation_slot_holds_no_overlap');
  await hold(P2, 30, 60); // liền kề, không chồng
  await pg(`update consultation_slot_holds set released_at = now() where id = $1`, [first]);
  await hold(Q2, 0, 30);
  await pg(`update consultation_slot_holds set released_at = now() where pharmacist_id = $1`, [H3]);
});
await check('thu nhập chỉ ghi thêm: chỉ payout_id đổi được, không xoá được', async () => {
  const s = await newSession(P2, H2);
  const pay = await consultPayment({ patient: P2, pharmacist: H2, status: 'SETTLED', session: null });
  const e = (await pg1(`insert into pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, session_id, payment_id)
    values ($1, 'CONSULTATION', 60000, '2026-10-01', $2, $3) returning id`, [H2, s, pay])).id;
  await fails(pg(`update pharmacist_earnings set amount_vnd = 1 where id = $1`, [e]), 'append-only');
  await pg(`update pharmacist_earnings set payout_id = gen_random_uuid() where id = $1`, [e]);
  await fails(pg(`update pharmacist_earnings set payout_id = gen_random_uuid() where id = $1`, [e]), 'append-only');
  await fails(pg(`update pharmacist_earnings set payout_id = null where id = $1`, [e]), 'append-only');
  await fails(pg(`delete from pharmacist_earnings where id = $1`, [e]), 'append-only');
  await fails(pg(`insert into pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, session_id, payment_id)
    values ($1, 'CONSULTATION', 60000, '2026-10-01', $2, $3)`, [H2, s, pay]), 'duplicate key');
  // Dòng CONSULTATION phải có cả phiên lẫn thanh toán; REVERSAL phải có thanh toán.
  const s2 = await newSession(P2, H2);
  await fails(pg(`insert into pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, session_id)
    values ($1, 'CONSULTATION', 60000, '2026-10-01', $2)`, [H2, s2]), 'pharmacist_earnings_consultation_refs');
  await fails(pg(`insert into pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, payment_id)
    values ($1, 'CONSULTATION', 60000, '2026-10-01', $2)`, [H2, pay]), 'pharmacist_earnings_consultation_refs');
  await fails(pg(`insert into pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month)
    values ($1, 'REVERSAL', -1000, '2026-10-01')`, [H2]), 'pharmacist_earnings_reversal_refs');
  await fails(pg(`insert into pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month)
    values ($1, 'REVERSAL', 60000, '2026-10-01')`, [H2]), 'pharmacist_earnings_(reversal_refs|sign)');
  await fails(pg(`insert into pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month)
    values ($1, 'ADJUSTMENT', 1000, '2026-10-02')`, [H2]), 'pharmacist_earnings_earned_month_check');
  await pg(`insert into pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, payment_id, reason)
    values ($1, 'REVERSAL', -60000, '2026-10-01', $2, 'COMPLAINT')`, [H2, pay]);
  await fails(pg(`insert into pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month, payment_id)
    values ($1, 'REVERSAL', -60000, '2026-10-01', $2)`, [H2, pay]), 'duplicate key');
});
await check('hoá đơn: mã HD000001, HD000002; không sửa, không xoá được', async () => {
  const add = async () => {
    const s = await newSession(P2, H2);
    const pay = await consultPayment({ patient: P2, pharmacist: H2, status: 'SETTLED', session: s });
    return pg1(`insert into consultation_invoices (payment_id, session_id, patient_id, pharmacist_id, details)
      values ($1, $2, $3, $4, '{"feeVnd":60000}') returning id, reference`, [pay, s, P2, H2]);
  };
  const a = await add(), b = await add();
  assert.deepEqual([a.reference, b.reference], ['HD000001', 'HD000002']);
  await fails(pg(`update consultation_invoices set details = '{}' where id = $1`, [a.id]), 'immutable');
  // Quá 6 chữ số thì mã dài ra, không cắt.
  await pg(`alter table consultation_invoices alter column number restart with 1234567`);
  assert.equal((await add()).reference, 'HD1234567');
  await fails(pg(`delete from consultation_invoices where id = $1`, [a.id]), 'immutable');
});
await check('Gold: kỳ đang chạy bị huỷ ngay, không bán nữa; Gia đình vẫn bán', async () => {
  const s = await pg1(`select cancelled_at from subscriptions where user_id = $1 and package = 'GOLD' order by starts_at limit 1`, [GOLD_U]);
  assert.ok(s.cancelled_at);
  const g = await pg(`select starts_at > now() future, cancelled_at is not null c, cancel_reason r from subscriptions
    where user_id = $1 and package = 'GOLD' order by starts_at`, [GOLD_U]);
  assert.deepEqual(g, [{ future: false, c: true, r: 'Gói Gold ngừng kinh doanh' },
    { future: true, c: true, r: 'Gói Gold ngừng kinh doanh' }]);
  assert.equal((await svc(`select active_package($1) p`, [GOLD_U])).p, 'FREE');
  assert.deepEqual(await pg1(`select sellable, includes_consultation from subscription_packages where code = 'GOLD'`),
    { sellable: false, includes_consultation: false });
  await fails(svc(`select * from create_subscription_payment($1, 'GOLD', 'VNPAY')`, [GOLD_U]), 'package not purchasable: GOLD');
  await fails(svc(`select * from create_subscription_payment($1, 'FREE', 'VNPAY')`, [GOLD_U]), 'package not purchasable: FREE');
  await buy(GOLD_U, 'FAMILY');
  assert.equal((await svc(`select active_package($1) p`, [GOLD_U])).p, 'FAMILY');
});
await check('consultation_covered: luôn true (D3), vẫn chỉ service_role', async () => {
  assert.equal((await svc(`select consultation_covered(gen_random_uuid()) c`)).c, true);
  assert.equal((await svc(`select consultation_covered($1) c`, [P2])).c, true);
  await fails(asUser(P2, `select consultation_covered(gen_random_uuid())`), 'permission denied');
});
await check('RLS: bệnh nhân thấy thanh toán của mình, dược sĩ thấy thanh toán tư vấn của mình; outbox/giữ khung ẩn', async () => {
  const mine = await asUser(P2, `select distinct patient_id from payments`);
  assert.deepEqual(mine.map(r => r.patient_id), [P2]);
  const other = await consultPayment({ patient: Q2, pharmacist: H3 });
  const ph = await asUser(H2, `select distinct purpose, pharmacist_id, patient_id from payments`);
  assert.deepEqual(ph, [{ purpose: 'CONSULTATION', pharmacist_id: H2, patient_id: P2 }]);
  // Chưa có phiên/lịch (PENDING/CANCELLED) thì dược sĩ chưa thấy; có session_id thì thấy.
  assert.equal((await asUser(H3, `select id from payments`)).map(r => r.id).includes(other), false);
  const cancelled = await consultPayment({ patient: Q2, pharmacist: H3, status: 'CANCELLED' });
  assert.equal((await asUser(H3, `select id from payments`)).map(r => r.id).includes(cancelled), false);
  const withSession = await consultPayment({ patient: Q2, pharmacist: H3, session: await newSession(Q2, H3) });
  assert.equal((await asUser(H3, `select id from payments`)).map(r => r.id).includes(withSession), true);
  assert.equal((await asUser(Q2, `select count(*)::int n from payments where pharmacist_id = $1 and patient_id <> $2`,
    [H2, Q2]))[0].n, 0);
  await pg(`insert into payment_events (payment_id, type, recipient_id) values ($1, 'INVOICE_ISSUED', $2)`, [other, Q2]);
  for (const u of [P2, Q2, H2, H3]) {
    await invisible(u, 'payment_events');
    await invisible(u, 'consultation_slot_holds');
  }
  await pg(`delete from payment_events`);
});
await check('RLS: hoá đơn và thu nhập chỉ người trong cuộc đọc, không ai ghi được', async () => {
  assert.ok((await asUser(P2, `select count(*)::int n from consultation_invoices`))[0].n >= 2);
  assert.ok((await asUser(H2, `select count(*)::int n from consultation_invoices`))[0].n >= 2);
  assert.equal((await asUser(Q2, `select count(*)::int n from consultation_invoices`))[0].n, 0);
  assert.ok((await asUser(H2, `select count(*)::int n from pharmacist_earnings`))[0].n >= 1);
  assert.equal((await asUser(P2, `select count(*)::int n from pharmacist_earnings`))[0].n, 0);
  await fails(asUser(H2, `insert into pharmacist_earnings (pharmacist_id, kind, amount_vnd, earned_month)
    values ('${H2}', 'ADJUSTMENT', 1, '2026-10-01')`), 'permission denied|row-level security');
});

// ---------------------------------------------------------------- tổng
console.log(`\n${pass} passed, ${failed} failed`);
process.exit(failed ? 1 : 0);
