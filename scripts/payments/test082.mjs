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

// ================================================================ §3 checkout và xác nhận thanh toán
section('§3 checkout tư vấn, giữ khung 5 phút, confirm_payment');
const P3 = await seedUser('Bệnh nhân P3'), Q3 = await seedUser('Bệnh nhân Q3'), R3 = await seedUser('Bệnh nhân R3');
const DX = await seedPharmacist({ name: 'DS DX', years: 6, token: 'tok-d3' });
const EX = await seedPharmacist({ name: 'DS EX tạm ngưng', years: 6, suspended: true });
// Khung trực của DX: ngày mai 08:00–12:00 giờ VN, khung 30 phút → 8 khung.
const tmr = await pg1(`select extract(isodow from (now() at time zone 'Asia/Ho_Chi_Minh')::date + 1)::int wd`);
await pg(`insert into availability_periods (user_id, weekday, starts_at, ends_at) values ($1, $2, '08:00', '12:00')`,
  [DX, tmr.wd]);
const freeSlots = async () => (await pg(`select starts_at, ends_at from dfoi_consultation.booking_free_slots($1, now())
  order by starts_at`, [DX]));
const SL = (await freeSlots()).map(r => r.starts_at);
assert.equal(SL.length, 8);
const checkout = (user, ph, { startsAt = null, gateway = 'VNPAY', topic = 'Đau đầu', note = null, charge = null } = {}) =>
  svc(`select create_consultation_payment($1, $2, $3, $4, $5, $6, $7) r`, [user, ph, topic, note, startsAt, gateway, charge])
    .then(x => x.r);
const confirm = (ref, amount, txn = 'TX') => svc(`select confirm_payment($1, $2, $3) r`, [ref, amount, txn]).then(x => x.r);
const payRow = id => pg1(`select * from payments where id = $1`, [id]);
const countSessions = async (p, d) => (await pg1(`select count(*)::int n from consultation_sessions
  where patient_id = $1 and pharmacist_id = $2`, [p, d])).n;
const liveHolds = async (p, start) => (await pg1(`select count(*)::int n from consultation_slot_holds
  where patient_id = $1 and starts_at = $2 and released_at is null and expires_at > now()`, [p, start])).n;

await check('quyền: ba hàm §3 chỉ service_role gọi được', async () => {
  for (const f of ['create_consultation_payment(uuid, uuid, text, text, timestamptz, text, integer)',
    'confirm_payment(text, numeric, text)', 'fail_payment(text, text, text)']) {
    for (const role of ['anon', 'authenticated'])
      assert.equal((await pg1(`select has_function_privilege('${role}', 'public.${f}', 'execute') x`)).x, false, `${role} ${f}`);
    assert.equal((await pg1(`select has_function_privilege('service_role', 'public.${f}', 'execute') x`)).x, true, f);
  }
  assert.equal((await pg1(`select has_function_privilege('authenticated',
    'dfoi_consultation.booking_free_slots(uuid, timestamptz)', 'execute') x`)).x, false);
});

await check('1. tức thì khi dược sĩ nghỉ ca: 4004, không có dòng payments', async () => {
  const r = await checkout(P3, DX);
  assert.equal(r.code, 4004); assert.equal(r.httpStatus, 409); assert.equal(r.message, 'CONS_009');
  assert.equal((await pg1(`select count(*)::int n from payments where patient_id = $1`, [P3])).n, 0);
});
await pg(`update pharmacist_profiles set on_duty = true where user_id = $1`, [DX]);

await check('đầu vào sai: 4001; dược sĩ tạm ngưng/không tồn tại: 4009', async () => {
  for (const bad of [{ topic: '  ' }, { topic: 'x'.repeat(201) }, { note: 'x'.repeat(2001) }, { gateway: 'PAYPAL' },
    { gateway: null }, { charge: 0 }]) {
    const r = await checkout(P3, DX, bad);
    assert.equal(r.code, 4001, JSON.stringify(bad).slice(0, 40)); assert.equal(r.httpStatus, 400);
  }
  assert.equal((await checkout(P3, P3)).code, 4001);
  assert.equal((await checkout(P3, EX)).code, 4009);
  assert.equal((await checkout(P3, randomUUID())).code, 4009);
  assert.equal((await pg1(`select count(*)::int n from payments where patient_id = $1`, [P3])).n, 0);
});
await check('14. dược sĩ làm người mua: 4007', async () => {
  const r = await checkout(DX, EX);
  assert.equal(r.code, 4007); assert.equal(r.httpStatus, 403);
  assert.equal((await checkout(randomUUID(), DX)).code, 4007);
});

let inst;
await check('2. tức thì, dược sĩ đang trực: code 0, 60.000₫, hàng CONSULTATION PENDING', async () => {
  const r = await checkout(P3, DX, { topic: ' Đau đầu ', note: 'Ba ngày nay' });
  assert.equal(r.code, 0); assert.equal(r.httpStatus, 201);
  assert.deepEqual(r.data.fee, { tier: 3, multiplier: 2, feeVnd: 60000 });
  assert.equal(r.data.amount, 60000);
  assert.equal(r.data.holdExpiresAt, null);
  assert.match(r.data.reference, /^DFOI\d+$/);
  inst = r.data;
  const row = await payRow(inst.paymentId);
  assert.equal(row.purpose, 'CONSULTATION'); assert.equal(row.status, 'PENDING');
  assert.equal(row.patient_id, P3); assert.equal(row.pharmacist_id, DX);
  assert.equal(row.list_price_vnd, 60000); assert.equal(row.gateway, 'VNPAY'); assert.equal(row.payment_method, 'VNPAY');
  assert.deepEqual(row.request, { topic: 'Đau đầu', requestNote: 'Ba ngày nay', startsAt: null });
  assert.equal((await pg1(`select count(*)::int n from consultation_slot_holds where payment_id = $1`, [inst.paymentId])).n, 0);
});
await check('p_charge_vnd đổi số tiền thu, không đổi giá niêm yết', async () => {
  const r = await checkout(P3, DX, { charge: 10000 });
  assert.equal(r.data.amount, 10000);
  assert.equal((await payRow(r.data.paymentId)).list_price_vnd, 60000);
  await pg(`delete from payments where id = $1`, [r.data.paymentId]);
});
await check('3. confirm sai số tiền: raise amount mismatch, vẫn PENDING', async () => {
  await fails(confirm(inst.reference, 59999), 'amount mismatch');
  assert.equal((await payRow(inst.paymentId)).status, 'PENDING');
  await fails(confirm('DFOI999999999', 60000), 'payment not found');
});
await check('4. confirm đúng số tiền: CONFIRMED, phiên PENDING, payments.session_id, request_events', async () => {
  const ev0 = (await pg1(`select count(*)::int n from dfoi_consultation.request_events`)).n;
  const r = await confirm(inst.reference, 60000, 'GW-1');
  assert.equal(r.outcome, 'CONFIRMED'); assert.equal(r.purpose, 'CONSULTATION');
  assert.equal(r.paymentId, inst.paymentId); assert.equal(r.patientId, P3); assert.equal(r.pharmacistId, DX);
  assert.ok(r.sessionId); assert.equal(r.notifySession, true); assert.equal(r.refundReason, undefined);
  const s = await pg1(`select status, topic, request_note from consultation_sessions where id = $1`, [r.sessionId]);
  assert.deepEqual(s, { status: 'PENDING', topic: 'Đau đầu', request_note: 'Ba ngày nay' });
  const row = await payRow(inst.paymentId);
  assert.equal(row.status, 'PAID'); assert.equal(row.session_id, r.sessionId);
  assert.equal(row.gateway_txn_id, 'GW-1'); assert.ok(row.paid_at);
  assert.equal((await pg1(`select count(*)::int n from dfoi_consultation.request_events`)).n, ev0 + 1);
});
await check('5. confirm lần hai: ALREADY_CONFIRMED, vẫn một phiên', async () => {
  const r = await confirm(inst.reference, 60000, 'GW-1');
  assert.equal(r.outcome, 'ALREADY_CONFIRMED'); assert.equal(r.paymentId, inst.paymentId);
  assert.equal(r.sessionId, (await payRow(inst.paymentId)).session_id); assert.ok(r.sessionId);
  assert.equal(await countSessions(P3, DX), 1);
});
await check('6. dược sĩ nghỉ ca giữa lúc thanh toán: REFUND_PENDING PHARMACIST_UNAVAILABLE, không thêm phiên', async () => {
  const c = await checkout(P3, DX);
  await pg(`update pharmacist_profiles set on_duty = false where user_id = $1`, [DX]);
  const r = await confirm(c.data.reference, 60000);
  await pg(`update pharmacist_profiles set on_duty = true where user_id = $1`, [DX]);
  assert.equal(r.outcome, 'CONFIRMED'); assert.equal(r.refundReason, 'PHARMACIST_UNAVAILABLE'); assert.equal(r.sessionId, undefined);
  const row = await payRow(c.data.paymentId);
  assert.equal(row.status, 'REFUND_PENDING'); assert.equal(row.refund_reason, 'PHARMACIST_UNAVAILABLE');
  assert.equal(row.session_id, null);
  assert.equal(await countSessions(P3, DX), 1);
});

let b1;
await check('7. đặt lịch giữ khung 5 phút: khung biến khỏi danh sách, người khác 4101', async () => {
  const r = await checkout(P3, DX, { startsAt: SL[0] });
  assert.equal(r.code, 0, r.message);
  b1 = r.data;
  const left = (new Date(b1.holdExpiresAt) - Date.now()) / 1000;
  assert.ok(left > 270 && left <= 300, `hold ${left}s`);
  const row = await payRow(b1.paymentId);
  assert.equal(new Date(row.request.startsAt).getTime(), new Date(SL[0]).getTime());
  assert.equal((await freeSlots()).map(x => +x.starts_at).includes(+SL[0]), false);
  assert.equal((await freeSlots()).length, 7);
  const q = await checkout(Q3, DX, { startsAt: SL[0] });
  assert.equal(q.code, 4101); assert.equal(q.httpStatus, 409); assert.equal(q.message, 'slot taken');
  assert.equal((await pg1(`select count(*)::int n from payments where patient_id = $1`, [Q3])).n, 0);
  const off = await checkout(Q3, DX, { startsAt: new Date(+SL[1] + 60000) });
  assert.equal(off.code, 4001); assert.equal(off.message, 'not a bookable slot');
});
await check('8. confirm lịch hẹn: REQUESTED đúng công thức 068, nhả khung, notify BOOKING_REQUESTED', async () => {
  const r = await confirm(b1.reference, 60000, 'GW-B1');
  assert.equal(r.outcome, 'CONFIRMED'); assert.ok(r.bookingId); assert.equal(r.sessionId, undefined);
  assert.equal(r.notify.type, 'BOOKING_REQUESTED'); assert.equal(r.notify.token, 'tok-d3');
  assert.equal(r.notify.patientName, 'Bệnh nhân P3');
  assert.equal(new Date(r.notify.startsAt).getTime(), new Date(SL[0]).getTime());
  const b = await pg1(`select *, abs(extract(epoch from expires_at -
      least(created_at + interval '24 hours', starts_at - interval '1 hour'))) drift from consultation_bookings where id = $1`, [r.bookingId]);
  assert.equal(b.status, 'REQUESTED'); assert.equal(b.patient_id, P3); assert.equal(b.pharmacist_id, DX);
  assert.equal(b.topic, 'Đau đầu'); assert.ok(b.drift < 5);
  assert.equal(+b.ends_at - +b.starts_at, 30 * 60000);
  assert.ok((await pg1(`select released_at from consultation_slot_holds where payment_id = $1`, [b1.paymentId])).released_at);
  assert.equal((await payRow(b1.paymentId)).booking_id, r.bookingId);
  assert.equal((await payRow(b1.paymentId)).status, 'PAID');
  assert.equal((await freeSlots()).length, 7);
  const again = await confirm(b1.reference, 60000);
  assert.equal(again.outcome, 'ALREADY_CONFIRMED'); assert.equal(again.bookingId, r.bookingId);
});
await check('9. giữ khung hết hạn nhưng khung còn trống: vẫn tạo lịch', async () => {
  const c = await checkout(P3, DX, { startsAt: SL[1] });
  await pg(`update consultation_slot_holds set expires_at = now() - interval '1 minute' where payment_id = $1`, [c.data.paymentId]);
  const r = await confirm(c.data.reference, 60000);
  assert.ok(r.bookingId); assert.equal(r.refundReason, undefined);
  assert.equal((await payRow(c.data.paymentId)).status, 'PAID');
});
await check('10. giữ khung hết hạn, người khác đặt trước: REFUND_PENDING SLOT_TAKEN', async () => {
  const p = await checkout(P3, DX, { startsAt: SL[2] });
  await pg(`update consultation_slot_holds set expires_at = now() - interval '1 minute' where payment_id = $1`, [p.data.paymentId]);
  const q = await checkout(Q3, DX, { startsAt: SL[2] });
  assert.equal(q.code, 0, q.message);
  const qc = await confirm(q.data.reference, 60000);
  assert.ok(qc.bookingId);
  const pc = await confirm(p.data.reference, 60000);
  assert.equal(pc.refundReason, 'SLOT_TAKEN'); assert.equal(pc.bookingId, undefined);
  const row = await payRow(p.data.paymentId);
  assert.equal(row.status, 'REFUND_PENDING'); assert.equal(row.refund_reason, 'SLOT_TAKEN'); assert.equal(row.booking_id, null);
  assert.equal((await pg1(`select count(*)::int n from consultation_bookings where patient_id = $1 and starts_at = $2`,
    [P3, SL[2]])).n, 0);
});
await check('11. fail_payment nhả khung: khung hiện lại, trạng thái CANCELLED', async () => {
  const c = await checkout(P3, DX, { startsAt: SL[3] });
  assert.equal((await freeSlots()).map(x => +x.starts_at).includes(+SL[3]), false);
  assert.equal((await svc(`select fail_payment($1, 'CANCELLED', 'x') s`, [c.data.reference])).s, 'CANCELLED');
  assert.ok((await pg1(`select released_at from consultation_slot_holds where payment_id = $1`, [c.data.paymentId])).released_at);
  assert.equal((await freeSlots()).map(x => +x.starts_at).includes(+SL[3]), true);
  assert.equal((await svc(`select fail_payment($1, 'FAILED', 'y') s`, [c.data.reference])).s, 'CANCELLED');
  await fails(svc(`select fail_payment('DFOI999999999', 'FAILED', 'y')`), 'payment not found');
  await fails(svc(`select fail_payment($1, 'PAID', 'y')`, [c.data.reference]), 'status must be');
});
await check('12. thanh toán muộn sau CANCELLED: REFUND_PENDING LATE_PAYMENT, không phiên/lịch', async () => {
  const c = await checkout(P3, DX);
  await svc(`select fail_payment($1, 'CANCELLED', 'x')`, [c.data.reference]);
  const sess0 = await countSessions(P3, DX);
  const r = await confirm(c.data.reference, 60000, 'LATE');
  assert.equal(r.outcome, 'CONFIRMED'); assert.equal(r.refundReason, 'LATE_PAYMENT');
  assert.equal(r.sessionId, undefined); assert.equal(r.bookingId, undefined);
  const row = await payRow(c.data.paymentId);
  assert.equal(row.status, 'REFUND_PENDING'); assert.equal(row.refund_reason, 'LATE_PAYMENT');
  assert.equal(row.gateway_txn_id, 'LATE'); assert.ok(row.paid_at);
  assert.equal(await countSessions(P3, DX), sess0);
  const b = await checkout(Q3, DX, { startsAt: SL[3] });
  await svc(`select fail_payment($1, 'FAILED', 'x')`, [b.data.reference]);
  const rb = await confirm(b.data.reference, 60000);
  assert.equal(rb.refundReason, 'LATE_PAYMENT'); assert.equal(rb.bookingId, undefined);
  assert.equal((await pg1(`select count(*)::int n from consultation_bookings where patient_id = $1 and starts_at = $2`,
    [Q3, SL[3]])).n, 0);
});
await check('13. 2 lịch mở + 1 giữ khung còn hiệu lực: checkout kế là 4102', async () => {
  for (const i of [4, 5])
    await pg(`insert into consultation_bookings (patient_id, pharmacist_id, starts_at, ends_at, topic, expires_at)
      values ($1, $2, $3::timestamptz, $3::timestamptz + interval '30 minutes', 'x', now() + interval '2 hours')`, [R3, DX, SL[i]]);
  const h = await checkout(R3, DX, { startsAt: SL[6] });
  assert.equal(h.code, 0, h.message);
  const r = await checkout(R3, DX, { startsAt: SL[7] });
  assert.equal(r.code, 4102); assert.equal(r.httpStatus, 409); assert.equal(r.message, 'too many open bookings');
  await pg(`update consultation_slot_holds set expires_at = now() - interval '1 second' where payment_id = $1`, [h.data.paymentId]);
  assert.equal((await checkout(R3, DX, { startsAt: SL[7] })).code, 0);
});
await check('17. bấm lại đúng khung của chính mình: giữ cũ bị huỷ, giữ mới thay, code 0', async () => {
  // SL[3] đã trống lại sau ca 11/12 (các giữ khung cũ đã nhả).
  const first = await checkout(Q3, DX, { startsAt: SL[3] });
  assert.equal(first.code, 0, first.message);
  assert.equal(await liveHolds(Q3, SL[3]), 1);
  const second = await checkout(Q3, DX, { startsAt: SL[3] });
  assert.equal(second.code, 0, second.message);
  assert.notEqual(second.data.paymentId, first.data.paymentId);
  const old = await payRow(first.data.paymentId);
  assert.equal(old.status, 'CANCELLED'); assert.equal(old.failure_reason, 'superseded by retry');
  assert.ok((await pg1(`select released_at from consultation_slot_holds where payment_id = $1`, [first.data.paymentId])).released_at);
  assert.equal(await liveHolds(Q3, SL[3]), 1);
  assert.equal((await payRow(second.data.paymentId)).status, 'PENDING');
  // Thanh toán muộn của lần cũ được hoàn tiền, không tạo lịch.
  const late = await confirm(first.data.reference, 60000);
  assert.equal(late.refundReason, 'LATE_PAYMENT');
  await svc(`select fail_payment($1, 'CANCELLED', 'dọn')`, [second.data.reference]);
});
await check('10b. giữ khung hết hạn, người khác đang giữ còn hiệu lực: P hoàn SLOT_TAKEN, Q vẫn tạo được lịch', async () => {
  // SL[3] trống lại sau ca 17.
  const p2 = await checkout(P3, DX, { startsAt: SL[3] });
  assert.equal(p2.code, 0, p2.message);
  await pg(`update consultation_slot_holds set expires_at = now() - interval '1 minute' where payment_id = $1`, [p2.data.paymentId]);
  const q = await checkout(Q3, DX, { startsAt: SL[3] });
  assert.equal(q.code, 0, q.message);
  const pc = await confirm(p2.data.reference, 60000);
  assert.equal(pc.refundReason, 'SLOT_TAKEN'); assert.equal(pc.bookingId, undefined);
  assert.equal((await payRow(p2.data.paymentId)).status, 'REFUND_PENDING');
  const qc = await confirm(q.data.reference, 60000);
  assert.ok(qc.bookingId); assert.equal(qc.refundReason, undefined);
});
await check('16. Gold mở trước lúc cắt, thành công muộn: REFUND_PENDING LATE_PAYMENT, không có kỳ gói mới', async () => {
  const price = (await pg1(`select price_vnd from subscription_packages where code = 'GOLD'`)).price_vnd;
  const g = await pg1(`insert into payments (patient_id, amount, list_price_vnd, package, gateway, payment_method, status)
    values ($1, $2::integer, $2::integer, 'GOLD', 'VNPAY', 'VNPAY', 'PENDING') returning id, reference`, [P3, price]);
  await fails(confirm(g.reference, price + 1), 'amount mismatch');
  const r = await confirm(g.reference, price, 'GOLD-TX');
  assert.equal(r.outcome, 'CONFIRMED'); assert.equal(r.purpose, 'SUBSCRIPTION'); assert.equal(r.refundReason, 'LATE_PAYMENT');
  assert.equal(r.patientId, P3);
  const row = await payRow(g.id);
  assert.equal(row.status, 'REFUND_PENDING'); assert.equal(row.refund_reason, 'LATE_PAYMENT'); assert.equal(row.gateway_txn_id, 'GOLD-TX');
  assert.equal((await pg1(`select count(*)::int n from subscriptions where payment_id = $1`, [g.id])).n, 0);
  assert.equal((await confirm(g.reference, price)).outcome, 'ALREADY_CONFIRMED');
});
await check('15. gói FAMILY: confirm_payment kích hoạt như cũ, lần hai ALREADY_CONFIRMED', async () => {
  const p = await svc(`select * from create_subscription_payment($1, 'FAMILY', 'MOMO')`, [Q3]);
  const r = await confirm(p.reference, p.amount, 'FAM-TX');
  assert.equal(r.outcome, 'CONFIRMED'); assert.equal(r.purpose, 'SUBSCRIPTION'); assert.equal(r.paymentId, p.id);
  assert.equal(r.patientId, Q3); assert.ok(r.subscriptionId);
  assert.equal((await pg1(`select count(*)::int n from subscriptions where payment_id = $1`, [p.id])).n, 1);
  const r2 = await confirm(p.reference, p.amount, 'FAM-TX');
  assert.equal(r2.outcome, 'ALREADY_CONFIRMED'); assert.equal(r2.purpose, 'SUBSCRIPTION');
  assert.equal((await pg1(`select count(*)::int n from subscriptions where payment_id = $1`, [p.id])).n, 1);
});



// ---- nhánh hoàn tiền của lịch hẹn và tức thì, mỗi nhánh một ca (xoá nhánh thì ca đỏ)
const seedBookable = async (opts = {}) => {
  const id = await seedPharmacist({ name: 'DS nhánh', years: 0, token: 'tok-br', ...opts });
  await pg(`insert into availability_periods (user_id, weekday, starts_at, ends_at) values ($1, $2, '08:00', '12:00')`, [id, tmr.wd]);
  const sl = (await pg(`select starts_at from dfoi_consultation.booking_free_slots($1, now()) order by 1`, [id])).map(r => r.starts_at);
  return { id, sl };
};
await check('a. dược sĩ bị tạm ngưng giữa lúc thanh toán lịch hẹn: PHARMACIST_UNAVAILABLE', async () => {
  const f = await seedBookable(); const pat = await seedUser('BN a');
  const c = await checkout(pat, f.id, { startsAt: f.sl[0] });
  assert.equal(c.code, 0, c.message); assert.equal(c.data.amount, 30000);
  await pg(`update pharmacist_profiles set suspended = true where user_id = $1`, [f.id]);
  const r = await confirm(c.data.reference, 30000);
  assert.equal(r.refundReason, 'PHARMACIST_UNAVAILABLE'); assert.equal(r.bookingId, undefined);
  assert.equal((await payRow(c.data.paymentId)).status, 'REFUND_PENDING');
});
await check('b. khung bắt đầu chưa tới 1 giờ lúc xác nhận: SLOT_TAKEN', async () => {
  const f = await seedBookable(); const pat = await seedUser('BN b');
  const c = await checkout(pat, f.id, { startsAt: f.sl[0] });
  await pg(`update consultation_slot_holds set starts_at = now() + interval '30 minutes', ends_at = now() + interval '60 minutes'
    where payment_id = $1`, [c.data.paymentId]);
  const r = await confirm(c.data.reference, 30000);
  assert.equal(r.refundReason, 'SLOT_TAKEN'); assert.equal(r.bookingId, undefined);
});
await check('c. bệnh nhân đã có 3 lịch mở lúc xác nhận: REQUEST_FAILED', async () => {
  const f = await seedBookable(); const other = await seedBookable(); const pat = await seedUser('BN c');
  const c = await checkout(pat, f.id, { startsAt: f.sl[0] });
  for (const i of [1, 2, 3])
    await pg(`insert into consultation_bookings (patient_id, pharmacist_id, starts_at, ends_at, topic, expires_at)
      values ($1, $2, $3::timestamptz, $3::timestamptz + interval '30 minutes', 'x', now() + interval '2 hours')`,
      [pat, other.id, other.sl[i]]);
  const r = await confirm(c.data.reference, 30000);
  assert.equal(r.refundReason, 'REQUEST_FAILED'); assert.equal(r.bookingId, undefined);
});
await check('d. yêu cầu tức thì bị 063 từ chối (mã khác 0/4004): REQUEST_FAILED', async () => {
  const f = await seedPharmacist({ name: 'DS d', years: 0, onDuty: true }); const pat = await seedUser('BN d');
  const c = await checkout(pat, f);
  assert.equal(c.code, 0, c.message);
  await pg(`update users set role = 'PHARMACIST' where id = $1`, [pat]);
  const r = await confirm(c.data.reference, 30000);
  assert.equal(r.refundReason, 'REQUEST_FAILED'); assert.equal(r.sessionId, undefined);
  assert.equal((await payRow(c.data.paymentId)).status, 'REFUND_PENDING');
});
await check('e. confirm quét lịch quá hạn của người khác trước khi tạo lịch', async () => {
  const f = await seedBookable(); const pat = await seedUser('BN e'), old = await seedUser('BN cũ');
  const stale = (await pg1(`insert into consultation_bookings (patient_id, pharmacist_id, starts_at, ends_at, topic, expires_at)
    values ($1, $2, $3::timestamptz, $3::timestamptz + interval '30 minutes', 'x', now() - interval '1 hour') returning id`,
    [old, f.id, f.sl[0]])).id;
  const c = await checkout(pat, f.id, { startsAt: f.sl[0] });
  assert.equal(c.code, 0, c.message);
  const r = await confirm(c.data.reference, 30000);
  assert.ok(r.bookingId);
  assert.equal((await pg1(`select status from consultation_bookings where id = $1`, [stale])).status, 'EXPIRED');
});
await check('trần giá: p_charge_vnd > giá niêm yết bị từ chối; role NULL bị từ chối', async () => {
  assert.equal((await checkout(P3, DX, { charge: 60001 })).code, 4001);
  const n = await seedUser('BN role null'); await pg(`update users set role = null where id = $1`, [n]);
  assert.equal((await checkout(n, DX)).code, 4007);
});

// ================================================================ §4 hoàn tiền và chốt theo trạng thái
section('§4 trigger phiên/lịch hẹn: hoàn tiền, chốt thu nhập, hoá đơn');
const DS4 = await seedPharmacist({ name: 'DS S4', years: 6, onDuty: true });
// Thanh toán tức thì đã xác nhận: phiên PENDING, payments.PAID.
const paidInstant = async () => {
  const pat = await seedUser('BN s4');
  const c = await checkout(pat, DS4);
  assert.equal(c.code, 0, c.message);
  const r = await confirm(c.data.reference, 60000, `S4-${c.data.reference}`);
  return { pat, pay: c.data.paymentId, session: r.sessionId };
};
const setSession = (id, set) => pg(`update consultation_sessions set ${set} where id = $1`, [id]);
const activate = id => setSession(id, `status = 'ACTIVE', accepted_at = now()`);
const endBy = (actor, session) => svc(`select consult_end($1, $2) r`, [actor, session]);
const cnt = async (sql, params) => (await pg1(`select count(*)::int n from ${sql}`, params)).n;
const settledState = async pay => ({
  earn: await cnt(`pharmacist_earnings where payment_id = $1 and kind = 'CONSULTATION'`, [pay]),
  inv: await cnt(`consultation_invoices where payment_id = $1`, [pay]),
  ev: await cnt(`payment_events where payment_id = $1 and type = 'INVOICE_ISSUED'`, [pay]) });
// Lịch hẹn đã thanh toán: payments PAID gắn booking REQUESTED.
const paidBooking = async () => {
  const f = await seedBookable(); const pat = await seedUser('BN s4 lịch');
  const c = await checkout(pat, f.id, { startsAt: f.sl[0] });
  assert.equal(c.code, 0, c.message);
  const r = await confirm(c.data.reference, 30000);
  assert.ok(r.bookingId);
  return { pat, ph: f.id, pay: c.data.paymentId, booking: r.bookingId };
};
const setBooking = (id, set) => pg(`update consultation_bookings set ${set} where id = $1`, [id]);
const joinBooking = async b => {
  await setBooking(b.booking, `status = 'CONFIRMED'`);
  const s = (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, topic, status, accepted_at)
    values ($1, $2, 'Đau đầu', 'ACTIVE', now()) returning id`, [b.pat, b.ph])).id;
  await setBooking(b.booking, `session_id = '${s}'`);
  return s;
};
const refunded = async (pay, reason) => {
  const row = await payRow(pay);
  assert.equal(row.status, 'REFUND_PENDING'); assert.equal(row.refund_reason, reason);
  assert.equal(row.refund_attempts, 0); assert.ok(row.refund_next_attempt_at);
};

await check('quyền: hàm §4 không có grant cho client', async () => {
  for (const f of ['private.request_refund(uuid, text, uuid)', 'private.pharmacist_took_part(uuid)',
    'private.settle_consultation(uuid)', 'private.sessions_money()', 'private.bookings_money()', 'private.refund_no_shows()'])
    for (const role of ['anon', 'authenticated'])
      assert.equal((await pg1(`select has_function_privilege('${role}', '${f}', 'execute') x`)).x, false, `${role} ${f}`);
});
await check('1. dược sĩ từ chối: REFUND_PENDING REJECTED', async () => {
  const x = await paidInstant();
  await setSession(x.session, `status = 'REJECTED'`);
  await refunded(x.pay, 'REJECTED');
});
await check('2. yêu cầu hết 15 phút: EXPIRED', async () => {
  const x = await paidInstant();
  await setSession(x.session, `status = 'EXPIRED'`);
  await refunded(x.pay, 'EXPIRED');
});
await check('3. bệnh nhân huỷ phiên PENDING: CANCELLED_BY_PATIENT', async () => {
  const x = await paidInstant();
  await setSession(x.session, `status = 'CANCELLED'`);
  await refunded(x.pay, 'CANCELLED_BY_PATIENT');
});
let done4;
await check('4. kết thúc phiên tức thì: SETTLED, một thu nhập 60.000, một hoá đơn HD, hai sự kiện', async () => {
  const x = await paidInstant();
  await activate(x.session);
  assert.equal((await payRow(x.pay)).status, 'PAID');
  await endBy(x.pat, x.session);
  done4 = x;
  const row = await payRow(x.pay);
  assert.equal(row.status, 'SETTLED'); assert.ok(row.settled_at);
  const e = await pg1(`select e.pharmacist_id, e.amount_vnd::int a, e.earned_month::text m, e.session_id,
      date_trunc('month', s.ended_at at time zone 'Asia/Ho_Chi_Minh')::date::text want
    from pharmacist_earnings e join consultation_sessions s on s.id = e.session_id
    where e.payment_id = $1 and e.kind = 'CONSULTATION'`, [x.pay]);
  assert.equal(e.pharmacist_id, DS4); assert.equal(e.a, 60000); assert.equal(e.m, e.want); assert.equal(e.session_id, x.session);
  const inv = await pg1(`select id, reference, details, patient_id, pharmacist_id from consultation_invoices where payment_id = $1`, [x.pay]);
  assert.match(inv.reference, /^HD\d{6,}$/);
  assert.equal(inv.patient_id, x.pat); assert.equal(inv.pharmacist_id, DS4);
  const d = inv.details;
  assert.equal(d.feeVnd, 60000); assert.equal(d.commissionVnd, 18000); assert.equal(d.netVnd, 42000);
  assert.equal(d.baseFeeVnd, 30000); assert.equal(d.multiplier, 2); assert.equal(d.tier, 3);
  assert.equal(d.amountPaidVnd, 60000); assert.equal(d.gateway, 'VNPAY'); assert.equal(d.gatewayRef, `S4-${row.reference}`);
  assert.equal(d.sessionId, x.session); assert.equal(d.topic, 'Đau đầu'); assert.equal(d.commissionRate, 0.3);
  assert.equal(d.pharmacistName, 'DS S4'); assert.equal(d.patientName, 'BN s4'); assert.deepEqual(d.channels, []);
  assert.ok(d.startedAt && d.endedAt && d.paidAt);
  const ev = await pg(`select recipient_id, data from payment_events where payment_id = $1 and type = 'INVOICE_ISSUED'`, [x.pay]);
  assert.deepEqual(ev.map(r => r.recipient_id).sort(), [x.pat, DS4].sort());
  for (const r of ev) assert.deepEqual(r.data, { invoiceId: inv.id, reference: inv.reference });
});
await check('5. kết thúc lần hai: vẫn một thu nhập, một hoá đơn, hai sự kiện', async () => {
  await endBy(done4.pat, done4.session);
  await endBy(DS4, done4.session);
  assert.deepEqual(await settledState(done4.pay), { earn: 1, inv: 1, ev: 2 });
  // Gọi thẳng hàm chốt lần nữa cũng vô hại.
  await pg(`select private.settle_consultation($1)`, [done4.session]);
  assert.deepEqual(await settledState(done4.pay), { earn: 1, inv: 1, ev: 2 });
});
await check('6. phiên ngắn 1 giây vẫn SETTLED, không hoàn tiền', async () => {
  const x = await paidInstant();
  await activate(x.session);
  await setSession(x.session, `status = 'COMPLETED', ended_at = accepted_at + interval '1 second'`);
  assert.equal((await payRow(x.pay)).status, 'SETTLED');
  assert.deepEqual(await settledState(x.pay), { earn: 1, inv: 1, ev: 2 });
});
await check('4b. hoá đơn ghi kênh CHAT và VOICE', async () => {
  const x = await paidInstant();
  await activate(x.session);
  await pg(`insert into chat_messages (session_id, sender_id, content) values ($1, $2, 'chào')`, [x.session, x.pat]);
  await pg(`insert into call_records (session_id, pharmacist_id, patient_id, type, connected_at) values ($1, $2, $3, 'VOICE', now())`,
    [x.session, DS4, x.pat]);
  await pg(`insert into call_records (session_id, pharmacist_id, patient_id, type) values ($1, $2, $3, 'VIDEO')`,
    [x.session, DS4, x.pat]);
  await endBy(x.pat, x.session);
  assert.deepEqual((await pg1(`select details->'channels' c from consultation_invoices where payment_id = $1`, [x.pay])).c,
    ['CHAT', 'VOICE']);
});
await check('7. lịch hẹn: REQUESTED→REJECTED, REQUESTED→EXPIRED, CONFIRMED→CANCELLED', async () => {
  const a = await paidBooking(); await setBooking(a.booking, `status = 'REJECTED'`); await refunded(a.pay, 'REJECTED');
  const b = await paidBooking(); await setBooking(b.booking, `status = 'EXPIRED'`); await refunded(b.pay, 'EXPIRED');
  const c = await paidBooking(); await setBooking(c.booking, `status = 'CONFIRMED'`);
  assert.equal((await payRow(c.pay)).status, 'PAID');
  await setBooking(c.booking, `status = 'CANCELLED'`); await refunded(c.pay, 'BOOKING_CANCELLED');
});
await check('8. lịch hẹn xác nhận, hết giờ không có phiên: refund_no_shows trả 1 rồi 0', async () => {
  const b = await paidBooking();
  await setBooking(b.booking, `status = 'CONFIRMED', starts_at = now() - interval '2 hours', ends_at = now() - interval '1 hour'`);
  assert.equal((await payRow(b.pay)).status, 'PAID');
  assert.equal((await pg1(`select private.refund_no_shows() n`)).n, 1);
  await refunded(b.pay, 'NO_SHOW');
  assert.equal((await pg1(`select private.refund_no_shows() n`)).n, 0);
});
await check('9. lịch hẹn có phiên nhưng dược sĩ không tham gia: NO_SHOW, không thu nhập/hoá đơn', async () => {
  const b = await paidBooking();
  const s = await joinBooking(b);
  assert.equal((await payRow(b.pay)).session_id, s);
  await pg(`insert into chat_messages (session_id, sender_id, content) values ($1, $2, 'có ai không')`, [s, b.pat]);
  await endBy(b.pat, s);
  await refunded(b.pay, 'NO_SHOW');
  assert.deepEqual(await settledState(b.pay), { earn: 0, inv: 0, ev: 0 });
});
await check('10. dược sĩ có biên nhận vào phòng: SETTLED', async () => {
  const b = await paidBooking();
  const s = await joinBooking(b);
  await pg(`insert into dfoi_consultation.room_receipts (session_id, user_id) values ($1, $2)`, [s, b.ph]);
  await endBy(b.pat, s);
  assert.equal((await payRow(b.pay)).status, 'SETTLED');
  assert.deepEqual(await settledState(b.pay), { earn: 1, inv: 1, ev: 2 });
});
await check('10b. dược sĩ nhắn tin hoặc vào cuộc gọi cũng tính là có tham gia', async () => {
  const m = await paidBooking(); const sm = await joinBooking(m);
  await pg(`insert into chat_messages (session_id, sender_id, content) values ($1, $2, 'xin chào')`, [sm, m.ph]);
  await endBy(m.pat, sm);
  assert.equal((await payRow(m.pay)).status, 'SETTLED');
  const c = await paidBooking(); const sc = await joinBooking(c);
  await pg(`insert into call_records (session_id, pharmacist_id, patient_id, type, caller_id, callee_joined_at)
    values ($1, $2, $3, 'VOICE', $3, now())`, [sc, c.ph, c.pat]);
  await endBy(c.pat, sc);
  assert.equal((await payRow(c.pay)).status, 'SETTLED');
  // Bệnh nhân gọi mà dược sĩ chưa vào (callee_joined_at null) thì chưa tính.
  const n = await paidBooking(); const sn = await joinBooking(n);
  await pg(`insert into call_records (session_id, pharmacist_id, patient_id, type, caller_id, caller_joined_at)
    values ($1, $2, $3, 'VOICE', $3, now())`, [sn, n.ph, n.pat]);
  await endBy(n.pat, sn);
  await refunded(n.pay, 'NO_SHOW');
});
await check('11. lịch cũ từ thời Gold không có thanh toán: huỷ không lỗi, không ghi gì', async () => {
  const f = await seedBookable(); const pat = await seedUser('BN cũ Gold');
  const id = (await pg1(`insert into consultation_bookings (patient_id, pharmacist_id, starts_at, ends_at, topic, status, expires_at)
    values ($1, $2, $3::timestamptz, $3::timestamptz + interval '30 minutes', 'x', 'CONFIRMED', now() + interval '2 hours') returning id`,
    [pat, f.id, f.sl[0]])).id;
  const before = await cnt(`payments`);
  await setBooking(id, `status = 'CANCELLED'`);
  assert.equal(await cnt(`payments`), before);
  assert.equal((await pg1(`select status from consultation_bookings where id = $1`, [id])).status, 'CANCELLED');
});
await check('12. khiếu nại được chấp nhận: REFUND_PENDING + một REVERSAL −60.000; lần hai trả false', async () => {
  const rep = (await pg1(`insert into reports (reporter_id, session_id, reason, topic) values ($1, $2, 'Dược sĩ tư vấn sai thuốc cho tôi', 'CONSULTATION') returning id`,
    [done4.pat, done4.session])).id;
  assert.equal((await pg1(`select private.request_refund($1, 'COMPLAINT', $2) r`, [done4.pay, rep])).r, true);
  const row = await payRow(done4.pay);
  assert.equal(row.status, 'REFUND_PENDING'); assert.equal(row.refund_reason, 'COMPLAINT'); assert.equal(row.refund_report_id, rep);
  const rv = await pg(`select amount_vnd::int a, earned_month::text m, reason, session_id from pharmacist_earnings
    where payment_id = $1 and kind = 'REVERSAL'`, [done4.pay]);
  assert.equal(rv.length, 1); assert.equal(rv[0].a, -60000); assert.equal(rv[0].reason, 'COMPLAINT');
  assert.equal(rv[0].m, (await pg1(`select date_trunc('month', now() at time zone 'Asia/Ho_Chi_Minh')::date::text m`)).m);
  assert.equal(rv[0].session_id, done4.session);
  assert.equal((await pg1(`select private.request_refund($1, 'COMPLAINT', $2) r`, [done4.pay, rep])).r, false);
  assert.equal((await pg1(`select private.request_refund($1, 'REJECTED', null) r`, [done4.pay])).r, false);
  assert.equal(await cnt(`pharmacist_earnings where payment_id = $1 and kind = 'REVERSAL'`, [done4.pay]), 1);
});
await check('khiếu nại trên thanh toán PAID chưa chốt: hoàn tiền, không có REVERSAL', async () => {
  const x = await paidInstant();
  assert.equal((await pg1(`select private.request_refund($1, 'COMPLAINT', null) r`, [x.pay])).r, true);
  assert.equal(await cnt(`pharmacist_earnings where payment_id = $1`, [x.pay]), 0);
});

// ---- §4 qua hàm chuyển trạng thái thật (063/064/068), không UPDATE trần
const reqApi = (op, actor, args = {}) => svc(`select consultation_request_api($1, $2, $3::jsonb) r`, [op, actor, JSON.stringify(args)]).then(x => x.r);
const bookApi = (op, actor, args = {}) => svc(`select consultation_booking_api($1, $2, $3::jsonb) r`, [op, actor, JSON.stringify(args)]).then(x => x.r);
await check('a1. pharmacist_request_api reject → REJECTED', async () => {
  const x = await paidInstant();
  const r = await reqApi('reject', DS4, { id: x.session });
  assert.equal(r.code, 0, r.message);
  await refunded(x.pay, 'REJECTED');
});
await check('a2. request_api cancel → CANCELLED_BY_PATIENT', async () => {
  const x = await paidInstant();
  const r = await reqApi('cancel', x.pat, { id: x.session });
  assert.equal(r.code, 0, r.message);
  await refunded(x.pay, 'CANCELLED_BY_PATIENT');
});
await check('a3. request_api sweep phiên PENDING quá 15 phút → EXPIRED', async () => {
  const x = await paidInstant();
  await setSession(x.session, `created_at = now() - interval '20 minutes'`);
  assert.equal((await payRow(x.pay)).status, 'PAID');
  const r = await reqApi('sweep', null);
  assert.equal(r.code, 0, r.message);
  await refunded(x.pay, 'EXPIRED');
});
await check('a4. consultation_booking_api reject và sweep', async () => {
  const a = await paidBooking();
  const r = await bookApi('reject', a.ph, { id: a.booking, reason: 'bận' });
  assert.equal(r.code, 0, r.message);
  await refunded(a.pay, 'REJECTED');
  const b = await paidBooking();
  await setBooking(b.booking, `expires_at = now() - interval '1 minute'`);
  assert.equal((await payRow(b.pay)).status, 'PAID');
  const s = await bookApi('sweep', null);
  assert.equal(s.code, 0, s.message);
  await refunded(b.pay, 'EXPIRED');
});
await check('a5. booking accept + join thật: trigger chép session_id sang payments; huỷ sau join không hoàn', async () => {
  const b = await paidBooking();
  assert.equal((await bookApi('accept', b.ph, { id: b.booking })).code, 0);
  await setBooking(b.booking, `starts_at = now() - interval '1 minute', ends_at = now() + interval '29 minutes'`);
  const j = await bookApi('join', b.pat, { id: b.booking });
  assert.equal(j.code, 0, j.message);
  assert.equal((await payRow(b.pay)).session_id, j.data.sessionId);
  assert.equal((await payRow(b.pay)).status, 'PAID');
  // f. đã có phiên rồi lịch bị CANCELLED: kết cục thuộc trigger của phiên, thanh toán không bị hoàn.
  await setBooking(b.booking, `status = 'CANCELLED'`);
  assert.equal((await payRow(b.pay)).status, 'PAID');
});
await check('b. ranh giới tháng giờ VN: 31/10 23:30+07 → 2026-10-01, 01/11 00:30+07 → 2026-11-01', async () => {
  for (const [ended, want] of [['2026-10-31 23:30+07', '2026-10-01'], ['2026-11-01 00:30+07', '2026-11-01']]) {
    const x = await paidInstant();
    await activate(x.session);
    await setSession(x.session, `status = 'COMPLETED', ended_at = '${ended}'`);
    assert.equal((await pg1(`select earned_month::text m from pharmacist_earnings where payment_id = $1`, [x.pay])).m, want);
  }
});
await check('c. dược sĩ là người gọi: caller_joined_at → SETTLED; chỉ callee_joined_at → NO_SHOW', async () => {
  const a = await paidBooking(); const sa = await joinBooking(a);
  await pg(`insert into call_records (session_id, pharmacist_id, patient_id, type, caller_id, caller_joined_at)
    values ($1, $2, $3, 'VOICE', $2, now())`, [sa, a.ph, a.pat]);
  await endBy(a.pat, sa);
  assert.equal((await payRow(a.pay)).status, 'SETTLED');
  const b = await paidBooking(); const sb = await joinBooking(b);
  await pg(`insert into call_records (session_id, pharmacist_id, patient_id, type, caller_id, callee_joined_at)
    values ($1, $2, $3, 'VOICE', $2, now())`, [sb, b.ph, b.pat]);
  await endBy(b.pat, sb);
  await refunded(b.pay, 'NO_SHOW');
});
await check('d. phiên tức thì cũ không có thanh toán: PENDING→EXPIRED và ACTIVE→COMPLETED không lỗi, không ghi gì', async () => {
  const pat = await seedUser('BN cũ phiên');
  const tables = ['payments', 'pharmacist_earnings', 'consultation_invoices', 'payment_events'];
  const before = await Promise.all(tables.map(t => cnt(t)));
  const s1 = (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, topic, status) values ($1, $2, 'x', 'PENDING') returning id`,
    [pat, DS4])).id;
  await setSession(s1, `status = 'EXPIRED'`);
  const s2 = (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, topic, status, accepted_at) values ($1, $2, 'x', 'ACTIVE', now()) returning id`,
    [pat, DS4])).id;
  await setSession(s2, `status = 'COMPLETED', ended_at = now()`);
  assert.deepEqual(await Promise.all(tables.map(t => cnt(t))), before);
});
await check('e. refund_no_shows bỏ qua lịch chưa hết giờ và lịch đã có phiên', async () => {
  const fut = await paidBooking();
  await setBooking(fut.booking, `status = 'CONFIRMED'`);
  const joined = await paidBooking(); await joinBooking(joined);
  await setBooking(joined.booking, `starts_at = now() - interval '2 hours', ends_at = now() - interval '1 hour'`);
  assert.equal((await pg1(`select private.refund_no_shows() n`)).n, 0);
  assert.equal((await payRow(fut.pay)).status, 'PAID');
  assert.equal((await payRow(joined.pay)).status, 'PAID');
});
await check('admin_update_pricing: giá bậc làm tròn dưới 1₫ bị từ chối', async () => {
  await fails(svc(`select admin_update_pricing($1, 1, 0.30, $2)`,
    [ADMIN, JSON.stringify([{ tier: 1, minYears: 0, multiplier: 0.1 }])]), '^invalid: tiers');
});

// ================================================================ §5 hàng đợi hoàn tiền, outbox, khiếu nại
section('§5 claim/complete/fail refund, outbox, hoàn tiền theo khiếu nại, quyền hàm');
// Dọn hàng tồn từ §3/§4: hoãn mọi hoàn tiền đang chờ, coi mọi sự kiện cũ là đã gửi.
const quiet = async () => {
  await pg(`update payments set refund_next_attempt_at = now() + interval '1 day' where status = 'REFUND_PENDING' and refund_escalated_at is null`);
  await pg(`update payment_events set sent_at = coalesce(sent_at, now())`);
};
const pendingRefund = async () => {
  const x = await paidInstant();
  await setSession(x.session, `status = 'REJECTED'`);
  return x;
};
const settledPay = async () => {
  const x = await paidInstant();
  await activate(x.session);
  await endBy(x.pat, x.session);
  assert.equal((await payRow(x.pay)).status, 'SETTLED');
  return x;
};
const mkReport = async (pat, session) => (await pg1(
  `insert into reports (reporter_id, session_id, reason, topic) values ($1, $2, 'Dược sĩ tư vấn sai thuốc cho tôi', 'CONSULTATION') returning id`,
  [pat, session])).id;
const claim = async (n = 10) => (await svc(`select claim_refunds($1) r`, [n])).r.refunds;
await check('1. claim_refunds: nhận 2 hàng đến hạn, gọi lại ngay thì 0 (lease 10 phút)', async () => {
  await quiet();
  const ref1 = await pendingRefund(); await pendingRefund();
  const got = await claim(10);
  assert.equal(got.length, 2);
  const g = got.find(r => r.paymentId === ref1.pay);
  const row = await payRow(ref1.pay);
  assert.deepEqual(Object.keys(g).sort(), ['amount', 'attempt', 'gateway', 'gatewayTxn', 'paymentId', 'reason', 'reference']);
  assert.equal(g.reference, row.reference); assert.equal(g.gateway, 'VNPAY'); assert.equal(Number(g.amount), 60000);
  assert.equal(g.gatewayTxn, row.gateway_txn_id); assert.equal(g.reason, 'REJECTED'); assert.equal(g.attempt, 1);
  assert.equal((await claim(10)).length, 0);
  const lease = await pg1(`select refund_next_attempt_at > now() + interval '9 minutes' ok from payments where id = $1`, [ref1.pay]);
  assert.equal(lease.ok, true);
});
await check('1b. claim_refunds tôn trọng p_limit và tự quét lịch vắng mặt (refund_no_shows)', async () => {
  await quiet();
  const a = await pendingRefund(); const b = await pendingRefund();
  await pg(`update payments set refund_next_attempt_at = now() where id in ($1, $2)`, [a.pay, b.pay]);
  assert.equal((await claim(1)).length, 1);
  const nb = await paidBooking();
  await setBooking(nb.booking, `status = 'CONFIRMED', starts_at = now() - interval '2 hours', ends_at = now() - interval '1 hour'`);
  const got = await claim(50);
  assert.ok(got.some(r => r.paymentId === nb.pay && r.reason === 'NO_SHOW'));
});
await check('2. complete_refund: REFUNDED + một PAYMENT_REFUNDED cho bệnh nhân; lần hai {changed:false}', async () => {
  await quiet();
  const x = await pendingRefund();
  const r = (await svc(`select complete_refund($1, 'SBRF-1') r`, [x.pay])).r;
  assert.equal(r.changed, true);
  const row = await payRow(x.pay);
  assert.equal(row.status, 'REFUNDED'); assert.ok(row.refunded_at);
  assert.equal(row.refund_gateway_ref, 'SBRF-1'); assert.equal(row.refund_failure, null);
  const ev = await pg(`select recipient_id, data from payment_events where payment_id = $1 and type = 'PAYMENT_REFUNDED'`, [x.pay]);
  assert.equal(ev.length, 1); assert.equal(ev[0].recipient_id, x.pat);
  assert.equal(ev[0].data.reason, 'REJECTED'); assert.equal(Number(ev[0].data.amount), 60000);
  assert.deepEqual((await svc(`select complete_refund($1, 'SBRF-2') r`, [x.pay])).r, { changed: false });
  assert.equal((await payRow(x.pay)).refund_gateway_ref, 'SBRF-1');
  assert.equal(await cnt(`payment_events where payment_id = $1 and type = 'PAYMENT_REFUNDED'`, [x.pay]), 1);
  const y = await paidInstant();
  assert.deepEqual((await svc(`select complete_refund($1, 'x') r`, [y.pay])).r, { changed: false }); // PAID: không phải đang hoàn
});
await check('2b. complete_refund kèm khiếu nại ghi reportReference', async () => {
  await quiet();
  const x = await settledPay(); const rep = await mkReport(x.pat, x.session);
  await svc(`select admin_resolve_report_with_refund($1, $2, 'ok')`, [ADMIN, rep]);
  await svc(`select complete_refund($1, 'SBRF-C')`, [x.pay]);
  const ev = await pg1(`select data from payment_events where payment_id = $1 and type = 'PAYMENT_REFUNDED'`, [x.pay]);
  assert.equal(ev.data.reason, 'COMPLAINT');
  assert.equal(ev.data.reportReference, (await pg1(`select reference from reports where id = $1`, [rep])).reference);
});
await check('3. fail_refund 3 lần → escalated, hết claim; admin_retry_refund chỉ admin, rồi claim lại được', async () => {
  await quiet();
  const x = await pendingRefund();
  let r = (await svc(`select fail_refund($1, $2) r`, [x.pay, 'x'.repeat(600)])).r;
  assert.deepEqual(r, { attempts: 1, escalated: false });
  let row = await payRow(x.pay);
  assert.equal(row.refund_failure.length, 500); assert.ok(row.refund_next_attempt_at > new Date(Date.now() + 25 * 60000));
  r = (await svc(`select fail_refund($1, 'e') r`, [x.pay])).r;
  assert.deepEqual(r, { attempts: 2, escalated: false });
  row = await payRow(x.pay);
  assert.ok(row.refund_next_attempt_at > new Date(Date.now() + 55 * 60000));
  r = (await svc(`select fail_refund($1, 'e') r`, [x.pay])).r;
  assert.deepEqual(r, { attempts: 3, escalated: true });
  row = await payRow(x.pay);
  assert.ok(row.refund_escalated_at); assert.equal(row.refund_next_attempt_at, null);
  assert.equal((await claim(50)).some(c => c.paymentId === x.pay), false);
  await fails(svc(`select admin_retry_refund($1, $2)`, [x.pat, x.pay]), '^forbidden');
  const ok = (await svc(`select admin_retry_refund($1, $2) r`, [ADMIN, x.pay])).r;
  assert.equal(ok.status, 'REFUND_PENDING');
  row = await payRow(x.pay);
  assert.equal(row.refund_escalated_at, null); assert.equal(row.refund_attempts, 3);
  const got = await claim(50);
  assert.equal(got.find(c => c.paymentId === x.pay).attempt, 4);
  assert.deepEqual((await svc(`select fail_refund($1, 'e') r`, [x.pay])).r, { attempts: 4, escalated: true });
  const y = await paidInstant();
  await fails(svc(`select admin_retry_refund($1, $2)`, [ADMIN, y.pay]), '^conflict: not an escalated refund');
  await fails(svc(`select admin_retry_refund($1, $2)`, [ADMIN, randomUUID()]), '^conflict: not an escalated refund');
  // Đang hoàn, chưa báo Admin (job có thể đang giữ hàng): không mở lại.
  const z = await pendingRefund();
  await fails(svc(`select admin_retry_refund($1, $2)`, [ADMIN, z.pay]), '^conflict: not an escalated refund');
});
await check('4. admin_resolve_report_with_refund: RESOLVED + REFUND_PENDING COMPLAINT + một REVERSAL; gọi lại không hoàn hai lần', async () => {
  const x = await settledPay(); const rep = await mkReport(x.pat, x.session);
  await fails(svc(`select admin_resolve_report_with_refund($1, $2, 'ok')`, [x.pat, rep]), '^forbidden');
  assert.equal((await payRow(x.pay)).status, 'SETTLED');
  const r = (await svc(`select admin_resolve_report_with_refund($1, $2, 'Đã hoàn tiền') r`, [ADMIN, rep])).r;
  assert.equal(r.report.status, 'RESOLVED'); assert.equal(r.report.id, rep);
  assert.deepEqual(r.payment, { id: x.pay, status: 'REFUND_PENDING', refundReason: 'COMPLAINT' });
  const row = await payRow(x.pay);
  assert.equal(row.status, 'REFUND_PENDING'); assert.equal(row.refund_reason, 'COMPLAINT'); assert.equal(row.refund_report_id, rep);
  assert.equal(await cnt(`pharmacist_earnings where payment_id = $1 and kind = 'REVERSAL'`, [x.pay]), 1);
  const r2 = (await svc(`select admin_resolve_report_with_refund($1, $2, 'lại') r`, [ADMIN, rep])).r;
  assert.equal(r2.payment.status, 'REFUND_PENDING');
  assert.equal(await cnt(`pharmacist_earnings where payment_id = $1 and kind = 'REVERSAL'`, [x.pay]), 1);
  // Đã hoàn xong cho chính khiếu nại này: gọi lại vẫn chạy được, vẫn một REVERSAL.
  await svc(`select complete_refund($1, 'R')`, [x.pay]);
  const r3 = (await svc(`select admin_resolve_report_with_refund($1, $2, 'lại') r`, [ADMIN, rep])).r;
  assert.equal(r3.payment.status, 'REFUNDED');
  assert.equal(await cnt(`pharmacist_earnings where payment_id = $1 and kind = 'REVERSAL'`, [x.pay]), 1);
});
await check('4b. đã hoàn vì lý do khác → conflict (báo cáo không bị đóng); không có phiên → invalid; không có báo cáo → not found', async () => {
  const x = await pendingRefund();
  await svc(`select complete_refund($1, 'R')`, [x.pay]);
  const rep = await mkReport(x.pat, x.session);
  await fails(svc(`select admin_resolve_report_with_refund($1, $2, 'ok')`, [ADMIN, rep]), '^conflict: nothing to refund');
  assert.equal((await pg1(`select status from reports where id = $1`, [rep])).status, 'OPEN');
  // PAID chưa chốt cũng không phải chuyện của khiếu nại.
  const y = await paidInstant(); const rep2 = await mkReport(y.pat, y.session);
  await fails(svc(`select admin_resolve_report_with_refund($1, $2, 'ok')`, [ADMIN, rep2]), '^conflict: nothing to refund');
  // Phiên không có thanh toán (phiên cũ).
  const old = (await pg1(`insert into consultation_sessions (patient_id, pharmacist_id, topic, status) values ($1, $2, 'x', 'COMPLETED') returning id`, [y.pat, DS4])).id;
  const rep3 = await mkReport(y.pat, old);
  await fails(svc(`select admin_resolve_report_with_refund($1, $2, 'ok')`, [ADMIN, rep3]), '^conflict: nothing to refund');
  const none = (await pg1(`insert into reports (reporter_id, reason, topic) values ($1, 'Lỗi thanh toán không rõ nguyên nhân', 'PAYMENT') returning id`, [y.pat])).id;
  await fails(svc(`select admin_resolve_report_with_refund($1, $2, 'ok')`, [ADMIN, none]), '^invalid: report has no session');
  await fails(svc(`select admin_resolve_report_with_refund($1, $2, 'ok')`, [ADMIN, randomUUID()]), '^not found');
});
await check('5. claim_payment_events: INVOICE_ISSUED đúng role + token; ack thì hết; hết lease thì lại ra', async () => {
  await quiet();
  const x = await settledPay();
  await pg(`update users set fcm_token = 'tok-pat' where id = $1`, [x.pat]);
  const got = (await svc(`select claim_payment_events(50) r`)).r.events.filter(e => e.paymentId === x.pay);
  assert.equal(got.length, 2);
  const pat = got.find(e => e.recipientId === x.pat), ph = got.find(e => e.recipientId === DS4);
  assert.equal(pat.role, 'PATIENT'); assert.equal(ph.role, 'PHARMACIST');
  assert.equal(pat.type, 'INVOICE_ISSUED'); assert.equal(pat.token, 'tok-pat');
  assert.equal(typeof pat.id, 'number'); assert.ok(pat.data.invoiceId);
  assert.equal((await svc(`select claim_payment_events(50) r`)).r.events.length, 0); // đang lease
  await svc(`select ack_payment_event($1, true)`, [pat.id]);
  await svc(`select ack_payment_event($1, false)`, [ph.id]);
  assert.ok((await pg1(`select sent_at from payment_events where id = $1`, [pat.id])).sent_at);
  const ph2 = await pg1(`select sent_at, lease_until, attempts from payment_events where id = $1`, [ph.id]);
  assert.equal(ph2.sent_at, null); assert.ok(ph2.lease_until > new Date()); assert.equal(ph2.attempts, 1);
  // Gửi lỗi vẫn giữ lease: claim ngay sau đó không trả lại (không vòng lặp đốt lượt).
  assert.equal((await svc(`select claim_payment_events(50) r`)).r.events.length, 0);
  await pg(`update payment_events set lease_until = now() - interval '1 minute' where id = $1`, [ph.id]);
  assert.deepEqual((await svc(`select claim_payment_events(50) r`)).r.events.map(e => e.id), [ph.id]);
  await pg(`update payment_events set attempts = 5, lease_until = null where id = $1`, [ph.id]);
  assert.equal((await svc(`select claim_payment_events(50) r`)).r.events.length, 0); // quá 5 lần thì thôi
});
await check('6. quyền hàm: authenticated bị từ chối confirm_payment, claim_refunds…; consultation_fee dùng được', async () => {
  const u = await seedUser('BN quyền');
  for (const q of [`confirm_payment('DFOI1', 1, 'x')`, `claim_refunds(1)`, `complete_refund('${randomUUID()}', 'x')`,
    `fail_refund('${randomUUID()}', 'x')`, `admin_retry_refund('${u}', '${randomUUID()}')`,
    `admin_resolve_report_with_refund('${u}', '${randomUUID()}', null)`, `claim_payment_events(1)`, `ack_payment_event(1, true)`])
    await fails(asUser(u, `select ${q}`), 'permission denied');
  assert.equal((await asUser(u, `select fee_vnd from consultation_fee($1)`, [DS4]))[0].fee_vnd, 60000);
  for (const f of ['claim_refunds(integer)', 'complete_refund(uuid, text)', 'fail_refund(uuid, text)', 'admin_retry_refund(uuid, uuid)',
    'admin_resolve_report_with_refund(uuid, uuid, text)', 'claim_payment_events(integer)', 'ack_payment_event(bigint, boolean)'])
    for (const role of ['anon', 'authenticated'])
      assert.equal((await pg1(`select has_function_privilege('${role}', 'public.${f}', 'execute') x`)).x, false, `${role} ${f}`);
});

// ---------------------------------------------------------------- tổng
console.log(`\n${pass} passed, ${failed} failed`);
process.exit(failed ? 1 : 0);
