// Kiểm 060 → 061 → 062 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test060.mjs
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const mig = f => readFileSync(new URL(`../../migrations/${f}`, import.meta.url), 'utf8');
const db = await PGlite.create();
const A = '00000000-0000-0000-0000-00000000000a', B = '00000000-0000-0000-0000-00000000000b',
      P = '00000000-0000-0000-0000-0000000000a1', Q = '00000000-0000-0000-0000-0000000000a2',
      ADM = '00000000-0000-0000-0000-0000000000ad';

// Những gì Supabase có sẵn + các bảng 060–062 dựa vào, đúng dạng trên hosted (RLS bật, 0 policy).
await db.exec(`
  create role anon; create role authenticated; create role service_role bypassrls;
  create function public.uuid_generate_v4() returns uuid language sql as $$ select gen_random_uuid() $$;
  create schema auth;
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant usage on schema auth, public to anon, authenticated, service_role;
  grant execute on function auth.uid() to anon, authenticated, service_role;
  create table public.users (id uuid primary key, email varchar not null unique, full_name varchar not null,
    role varchar default 'PATIENT', fcm_token varchar);
  create table public.consultation_sessions (id uuid primary key default uuid_generate_v4(),
    patient_id uuid references public.users(id), pharmacist_id uuid references public.users(id),
    topic varchar, status varchar default 'WAITING', created_at timestamptz default now(), ended_at timestamptz);
  create table public.payments (id uuid primary key default uuid_generate_v4(),
    patient_id uuid references public.users(id), session_id uuid references public.consultation_sessions(id),
    amount numeric not null, currency varchar default 'VND', payment_method varchar, transaction_id varchar,
    status varchar default 'PENDING', created_at timestamptz default now(), paid_at timestamptz);
  create table public.payout_accounts (id uuid primary key default uuid_generate_v4(),
    user_id uuid not null references public.users(id), bank_name text not null, account_number text not null,
    account_holder_name text not null, payment_qr_path text, bank_bin text,
    status text not null default 'PENDING', verified_by uuid, verified_at timestamptz,
    created_at timestamptz not null default now());
  alter table public.consultation_sessions enable row level security;
  alter table public.payments enable row level security;
  alter table public.payout_accounts enable row level security;
  insert into public.users (id, email, full_name, role) values
    ('${A}', 'a@x', 'A', 'PATIENT'), ('${B}', 'b@x', 'B', 'PATIENT'),
    ('${P}', 'p@x', 'DS P', 'PHARMACIST'), ('${Q}', 'q@x', 'DS Q', 'PHARMACIST'), ('${ADM}', 'ad@x', 'Admin', 'ADMIN');
  -- Hàng của luồng cũ (30.000₫ một phiên) phải sống sót qua 060, kể cả trạng thái lạ.
  insert into public.payments (patient_id, amount, status) values ('${A}', 30000, 'PAID'), ('${A}', 30000, 'SUCCESS');
`);
const grantDefaults = () => db.exec(`
  grant all on all tables in schema public to anon, authenticated, service_role;
  grant all on all sequences in schema public to anon, authenticated, service_role;`); // mặc định của Supabase cho bảng mới

async function as(role, uid, sql) {
  await db.exec(`begin; set local role ${role}; select set_config('request.jwt.claim.sub', '${uid ?? ''}', true);`);
  try { return await db.query(sql); } finally { await db.exec('commit;'); }
}
const one = async (role, uid, sql) => (await as(role, uid, sql)).rows[0];
const fails = async (role, uid, sql, why, msg) => {
  await assert.rejects(as(role, uid, sql), msg ? { message: new RegExp(msg) } : undefined, why);
  await db.exec('rollback;').catch(() => {});
};
const svc = sql => one('service_role', null, sql);

// ---------------------------------------------------------------- 060
await db.exec(mig('060_subscriptions_payments.sql'));
await db.exec(mig('060_subscriptions_payments.sql')); // chạy lại được
await grantDefaults();

assert.equal((await as('authenticated', A, `select * from subscription_packages order by sort`)).rows.map(r => r.price_vnd).join(),
  '0,199999,399999', 'giá gói');
assert.equal((await as('authenticated', A, `update subscription_packages set price_vnd = 1 returning code`)).rows.length, 0, 'client sửa giá');
assert.equal((await db.query(`select count(*)::int n from payments where status in ('PAID','SUCCESS')`)).rows[0].n, 2, 'hàng cũ còn');

await fails('authenticated', A, `select * from create_subscription_payment('${A}', 'GOLD', 'VNPAY')`, 'client tự mở thanh toán');
await fails('service_role', null, `select * from create_subscription_payment('${A}', 'FREE', 'VNPAY')`, 'mua gói FREE', 'package');
await fails('service_role', null, `select * from create_subscription_payment('${A}', 'GOLD', 'PAYPAL')`, 'cổng lạ', 'gateway');

const g1 = await svc(`select * from create_subscription_payment('${A}', 'GOLD', 'VNPAY')`);
assert.equal(Number(g1.amount), 399999, 'giá lấy từ bảng');
assert.match(g1.reference, /^DFOI\d+$/, 'mã tham chiếu');
const cheap = await svc(`select * from create_subscription_payment('${A}', 'GOLD', 'PAYOS', 2000)`);
assert.equal(Number(cheap.amount), 2000, 'số tiền thử của PayOS');
assert.equal(Number((await db.query(`select list_price_vnd from payments where id = '${cheap.id}'`)).rows[0].list_price_vnd), 399999, 'giữ giá niêm yết');

await fails('service_role', null, `select activate_subscription('${g1.reference}', 1000, 'T1')`, 'sai số tiền', 'amount');
assert.equal((await db.query(`select status from payments where id = '${g1.id}'`)).rows[0].status, 'PENDING', 'sai tiền không đổi gì');
await fails('authenticated', A, `select activate_subscription('${g1.reference}', 399999, 'T1')`, 'client tự kích hoạt');

const s1 = (await svc(`select activate_subscription('${g1.reference}', 399999, 'T1') id`)).id;
const s1again = (await svc(`select activate_subscription('${g1.reference}', 399999, 'T1') id`)).id;
assert.equal(s1again, s1, 'callback lặp trả lại đúng gói cũ');
assert.equal((await db.query(`select count(*)::int n from subscriptions`)).rows[0].n, 1, 'không gia hạn hai lần');
const sub1 = (await db.query(`select starts_at, ends_at from subscriptions where id = '${s1}'`)).rows[0];
assert.equal(sub1.ends_at - sub1.starts_at >= 28 * 864e5, true, 'một tháng');

// Gia hạn sớm cùng gói: nối tiếp. Gói khác: bắt đầu ngay.
const g2 = await svc(`select * from create_subscription_payment('${A}', 'GOLD', 'MOMO')`);
const s2 = (await svc(`select activate_subscription('${g2.reference}', 399999, 'T2') id`)).id;
const sub2 = (await db.query(`select starts_at from subscriptions where id = '${s2}'`)).rows[0];
assert.equal(sub2.starts_at.getTime(), sub1.ends_at.getTime(), 'gia hạn nối tiếp');
const f1 = await svc(`select * from create_subscription_payment('${A}', 'FAMILY', 'VNPAY')`);
const sf = (await svc(`select activate_subscription('${f1.reference}', 199999, 'T3') id`)).id;
const subF = (await db.query(`select starts_at from subscriptions where id = '${sf}'`)).rows[0];
assert.ok(subF.starts_at < sub1.ends_at, 'gói khác bắt đầu ngay');
assert.equal((await svc(`select active_package('${A}') p`)).p, 'GOLD', 'gói cao nhất đang hiệu lực');
assert.equal((await svc(`select active_package('${B}') p`)).p, 'FREE', 'chưa mua');
await fails('authenticated', A, `select active_package('${B}')`, 'dò gói người khác');

// Thất bại / huỷ: chỉ đổi khi đang chờ; báo thành công trễ sau thất bại vẫn kích hoạt (tiền đã trừ).
assert.equal((await svc(`select fail_payment('${cheap.reference}', 'CANCELLED', 'user cancel') s`)).s, 'CANCELLED');
assert.equal((await svc(`select fail_payment('${g1.reference}', 'FAILED', 'late') s`)).s, 'PAID', 'không hạ PAID');
await svc(`select activate_subscription('${cheap.reference}', 2000, 'T4')`);
assert.equal((await db.query(`select status from payments where id = '${cheap.id}'`)).rows[0].status, 'PAID', 'thành công trễ');
await fails('service_role', null, `select fail_payment('${g2.reference}', 'PAID', 'x')`, 'fail_payment ghi PAID', 'status');
await fails('service_role', null, `insert into payments (patient_id, amount, status) values ('${A}', 1, 'WEIRD')`, 'trạng thái lạ mới', 'check');

// RLS: chỉ đọc của mình, không ghi gì.
assert.equal((await as('authenticated', A, `select * from subscriptions`)).rows.length, 4);
assert.equal((await as('authenticated', B, `select * from subscriptions`)).rows.length, 0, 'B thấy gói của A');
assert.equal((await as('authenticated', B, `select * from payments`)).rows.length, 0, 'B thấy thanh toán của A');
assert.ok((await as('authenticated', A, `select * from payments`)).rows.length >= 4, 'A thấy thanh toán của mình');
await fails('authenticated', A, `insert into subscriptions (user_id, package, starts_at, ends_at, payment_id)
  values ('${A}', 'GOLD', now(), now() + interval '1 year', '${g1.id}')`, 'tự tạo gói');
assert.equal((await as('authenticated', A, `update payments set status = 'PAID' returning id`)).rows.length, 0, 'tự sửa thanh toán');
console.log('060 OK');

// ---------------------------------------------------------------- 061
await db.exec(mig('061_call_records.sql'));
await db.exec(mig('061_call_records.sql'));
await grantDefaults();

const VN = `'Asia/Ho_Chi_Minh'`;
// Tháng trước (giờ VN) — để chạy được bất kể hôm nay là ngày nào.
const prev = (await db.query(`select (date_trunc('month', now() at time zone ${VN}) - interval '1 month')::date m`)).rows[0].m;
const prevStr = prev.toISOString().slice(0, 10);
const at = (day, hh = 10) => `('${prevStr}'::date + ${day - 1} + time '${hh}:00') at time zone ${VN}`;
const sess = async (pharm, pat) => (await db.query(
  `insert into consultation_sessions (patient_id, pharmacist_id, status) values ('${pat}', '${pharm}', 'ACTIVE') returning id`)).rows[0].id;
const call = (s, start, secs, type = 'VIDEO') => svc(`insert into call_records (session_id, type, started_at, connected_at, ended_at)
  values ('${s}', '${type}', ${start}, ${start}, ${start} + interval '${secs} seconds') returning *`);

const S1 = await sess(P, A), S2 = await sess(P, B), S3 = await sess(P, A), S4 = await sess(Q, B);
const c1 = await call(S1, at(3), 31 * 60 + 25);
assert.equal(c1.connected_seconds, 1885, '31:25');
assert.equal(c1.pharmacist_id, P, 'điền dược sĩ từ phiên');
assert.equal(c1.patient_id, A, 'điền bệnh nhân từ phiên');
await call(S1, at(3, 11), 90, 'VOICE');   // gọi lại trong cùng phiên — không tính thêm
await call(S2, at(5), 59);                // dưới 60 s
await call(S3, at(7), 60);                // đúng 60 s
const missed = await svc(`insert into call_records (session_id, type, started_at) values ('${S4}', 'VOICE', ${at(9)}) returning *`);
assert.equal(missed.connected_seconds, 0, 'không kết nối');
await fails('service_role', null, `insert into call_records (session_id, type, started_at, connected_at, ended_at)
  values ('${S4}', 'VOICE', now(), now(), now() - interval '1 minute')`, 'kết thúc trước khi nối', 'check');
await fails('service_role', null, `insert into call_records (session_id, type, pharmacist_id, patient_id)
  values ('${S4}', 'FAX', '${P}', '${A}')`, 'loại lạ', 'check');
// Ghi đè người tham gia bằng tay không được: trigger lấy từ phiên.
const spoof = await svc(`insert into call_records (session_id, type, pharmacist_id, patient_id) values ('${S4}', 'VOICE', '${P}', '${A}') returning *`);
assert.equal(spoof.pharmacist_id, Q, 'không giả được dược sĩ');
await db.exec(`delete from call_records where id = '${spoof.id}'`);

assert.deepEqual((await db.query(`select session_id from payable_calls order by session_id`)).rows.map(r => r.session_id).sort(),
  [S1, S3].sort(), 'mỗi phiên tối đa một cuộc, từ 60 s');

assert.equal((await as('authenticated', P, `select * from call_records`)).rows.length, 4, 'dược sĩ thấy cuộc của mình');
assert.equal((await as('authenticated', Q, `select * from call_records`)).rows.length, 1, 'Q chỉ thấy của Q');
assert.equal((await as('authenticated', B, `select * from call_records`)).rows.length, 2, 'bệnh nhân thấy cuộc của mình');
await fails('authenticated', P, `insert into call_records (session_id, type, started_at, connected_at, ended_at)
  values ('${S1}', 'VIDEO', now() - interval '2 hours', now() - interval '2 hours', now())`, 'dược sĩ tự ghi cuộc gọi');
assert.equal((await as('authenticated', P, `update call_records set ended_at = ended_at + interval '1 hour' returning id`)).rows.length, 0,
  'dược sĩ kéo dài cuộc gọi');
console.log('061 OK');

// ---------------------------------------------------------------- 062
await db.exec(mig('062_pharmacist_payouts.sql'));
await db.exec(mig('062_pharmacist_payouts.sql'));
await grantDefaults();

assert.equal((await one('authenticated', P, `select payout_rate_per_call() r`)).r, 30000, 'đơn giá');
// Ranh giới tháng theo giờ VN: 00:30 ngày 1 tháng này (giờ VN) là tháng này, không phải tháng trước.
const thisMonthStart = `(date_trunc('month', now() at time zone ${VN})::date + time '00:30') at time zone ${VN}`;
const S5 = await sess(Q, A);
await call(S5, thisMonthStart, 120);

const earn = (await as('authenticated', P, `select * from pharmacist_month_earnings where month = '${prevStr}'`)).rows;
assert.equal(earn.length, 1);
assert.equal(Number(earn[0].payable_calls), 2);
assert.equal(Number(earn[0].amount_vnd), 60000, 'tạm tính tháng');
assert.equal((await as('authenticated', Q, `select * from pharmacist_month_earnings where pharmacist_id = '${P}'`)).rows.length, 0, 'Q đọc thu nhập của P');

await fails('authenticated', ADM, `select compute_monthly_payouts(null)`, 'client chạy chốt kỳ');
await fails('service_role', null, `select compute_monthly_payouts(current_date)`, 'chốt tháng chưa hết', 'not closed');
assert.equal((await svc(`select compute_monthly_payouts(null) n`)).n, 1, 'mặc định là tháng trước, chỉ P có cuộc');
assert.equal((await svc(`select compute_monthly_payouts('${prevStr}') n`)).n, 0, 'chạy lại không nhân đôi');
const pay = (await db.query(`select * from pharmacist_payouts`)).rows;
assert.equal(pay.length, 1, 'Q không có cuộc tính tiền tháng trước → không có dòng');
const row = pay[0];
assert.equal(row.pharmacist_id, P);
assert.equal(row.payable_calls, 2);
assert.equal(row.rate_vnd, 30000);
assert.equal(Number(row.amount_vnd), 60000);
const due = new Date(prev); due.setUTCMonth(due.getUTCMonth() + 1); due.setUTCDate(5);
assert.equal(row.due_date.toISOString().slice(0, 10), due.toISOString().slice(0, 10), 'hạn ngày 5 tháng sau');

// Quá hạn là suy ra, không lưu. Tháng trước → hạn là ngày 5 tháng này.
const today = (await db.query(`select (now() at time zone ${VN})::date d`)).rows[0].d;
const expected = today > row.due_date ? 'OVERDUE' : 'PENDING';
assert.equal((await one('authenticated', P, `select display_status from pharmacist_payout_status`)).display_status, expected);
assert.equal((await as('authenticated', Q, `select * from pharmacist_payout_status`)).rows.length, 0, 'Q thấy kỳ của P');
assert.equal((await as('authenticated', P, `update pharmacist_payouts set payable_calls = 99 returning id`)).rows.length, 0, 'dược sĩ tự sửa');

// Ghi nhận đã trả.
await fails('service_role', null, `select record_payout_paid('${row.id}', '${P}')`, 'không phải admin', 'not an admin');
await fails('service_role', null, `select record_payout_paid('${row.id}', '${ADM}')`, 'chưa có tài khoản đã duyệt', 'verified');
await db.exec(`insert into payout_accounts (user_id, bank_name, bank_bin, account_number, account_holder_name, status, verified_at)
  values ('${P}', 'Vietcombank', '970436', '0011', 'NGUYEN P', 'VERIFIED', now() - interval '10 days'),
         ('${P}', 'MB', '970422', '9999', 'NGUYEN P', 'PENDING', null);`);
await fails('authenticated', ADM, `select record_payout_paid('${row.id}', '${ADM}')`, 'gọi thẳng từ client');
const paid = await svc(`select * from record_payout_paid('${row.id}', '${ADM}')`);
assert.equal(paid.status, 'PAID');
assert.equal(paid.recorded_by, ADM);
assert.equal(paid.bank_snapshot.account_number, '0011', 'dùng tài khoản đã duyệt, không dùng đề nghị đang chờ');
await fails('service_role', null, `select record_payout_paid('${row.id}', '${ADM}')`, 'trả hai lần', 'already paid');
await fails('service_role', null, `update pharmacist_payouts set payable_calls = 3 where id = '${row.id}'`, 'sửa kỳ đã trả', 'already paid');
await fails('service_role', null, `delete from pharmacist_payouts where id = '${row.id}'`, 'xoá kỳ đã trả', 'already paid');
assert.equal((await one('authenticated', P, `select display_status from pharmacist_payout_status`)).display_status, 'PAID');
console.log('062 OK');

// ---------------------------------------------------------------- seed demo (scripts/payouts/seed_calls.sql)
await db.exec(`insert into public.users (id, email, full_name, role) values
  ('00000000-0000-0000-0000-0000000000d1', 'duocsi@example.com', 'DS demo', 'PHARMACIST'),
  ('00000000-0000-0000-0000-0000000000d2', 'benhnhan@example.com', 'BN demo', 'PATIENT');`);
await db.exec(readFileSync(new URL('../payouts/seed_calls.sql', import.meta.url), 'utf8'));
const demo = (await db.query(`select month, payable_calls, amount_vnd::int amount from pharmacist_month_earnings
  where pharmacist_id = '00000000-0000-0000-0000-0000000000d1' order by month`)).rows;
assert.deepEqual(demo.map(r => [r.payable_calls, r.amount]), [[3, 90000], [2, 60000]], 'seed: 3 phiên tháng trước, 2 tháng này');
await svc(`select compute_monthly_payouts(null)`);
assert.equal((await db.query(`select amount_vnd::int a from pharmacist_payouts
  where pharmacist_id = '00000000-0000-0000-0000-0000000000d1'`)).rows[0].a, 90000, 'seed: chốt 90.000₫');
console.log('seed OK');
