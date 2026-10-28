// Nền PGlite chung cho test082/083/084: bảng nền dựng đúng dạng hosted, nạp thật các migration phụ thuộc,
// công cụ truy vấn theo vai, section()/check(), seedUser/seedPharmacist.
// (Chi tiết nền: xem phần đầu test082.mjs cũ — cột lấy từ information_schema ngày 27/10/2026.)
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
export function done() {
  console.log(`\n${pass} passed, ${failed} failed`);
  process.exit(failed ? 1 : 0);
}
export { db, mig, as, rows, one, svc, asUser, pg, pg1, fails, invisible, section, check, seedUser, seedPharmacist };
