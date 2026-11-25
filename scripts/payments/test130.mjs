// Kiểm 130 trên PGlite: harness + chuỗi của test110 + 112 + 113, rồi 130 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test130.mjs
import { db, mig, svc, asUser, pg, pg1, fails, section, check, seedUser, seedPharmacist, done } from './harness.mjs';
import assert from 'node:assert/strict';

await db.exec(mig('082_consultation_payments.sql'));
await db.exec(mig('083_pharmacist_payouts.sql'));
await db.exec(mig('084_consultation_history.sql'));
await db.exec(mig('096_subscription_plans.sql'));
const m097 = mig('097_call_log.sql');
await db.exec(`alter table public.call_records add column if not exists ended_by uuid;`);
await db.exec(m097.slice(m097.indexOf('create or replace function private.call_outcome'),
                         m097.indexOf('create or replace function public.consultation_calls')));
await db.exec(`create or replace function private.user_push_tokens(p_user uuid) returns jsonb language sql stable as $$
  select coalesce(jsonb_agg(u.fcm_token), '[]'::jsonb) from public.users u where u.id = p_user and u.fcm_token is not null $$;`);
await db.exec(mig('098_call_quota_ledger.sql'));
await db.exec(mig('099_plan_call_rules.sql'));
await db.exec(mig('102_ai_chat_quota.sql'));
await db.exec(mig('103_plan_quick_match.sql'));
await db.exec(mig('104_family_feature_switches.sql'));
await db.exec(`alter table public.pharmacist_applications
  add column if not exists proposed_fee_vnd integer, add column if not exists rejection_reason text,
  add column if not exists reviewed_by uuid, add column if not exists reviewed_at timestamptz;
  alter table public.pharmacist_applications drop constraint if exists pharmacist_applications_status_check;
  alter table public.pharmacist_applications add constraint pharmacist_applications_status_check
    check (status in ('PENDING','APPROVED','REJECTED','CHANGES_REQUESTED'));`);
await db.exec(mig('106_free_calls_fixed_price.sql'));
await db.exec(`create schema if not exists storage;
  create table storage.buckets (id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
  create table storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text, name text);
  alter table storage.objects enable row level security;
  create function storage.foldername(name text) returns text[] language sql immutable as
    $$ select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1) - 1] $$;
  grant usage on schema storage to authenticated;
  grant select on storage.objects to authenticated;`);
const m085 = mig('085_consultation_attachments.sql');
await db.exec(m085.slice(0, m085.indexOf('-- ---- Chat: tin ATTACHMENT')) + '\ncommit;');
await db.exec(mig('110_quota_rules_and_plan_request_note.sql'));
await db.exec(mig('112_plan_wait_keepalive_one_session.sql'));
await db.exec(mig('113_pharmacist_multiple_sessions.sql'));
for (const run of [1, 2]) {
  try { await db.exec(mig('130_paid_quick_match.sql')); }
  catch (e) { console.log(`130 lần chạy ${run} lỗi: ${e.message}`); process.exit(1); }
}
console.log('130 chạy hai lần: ok');

const checkout = (u, pharmacist = null, startsAt = null) => svc(
  `select public.create_consultation_payment($1, $2, $3, $4, $5, $6) as r`,
  [u, pharmacist, 'Đau đầu', 'Từ sáng', startsAt, 'VNPAY']).then(r => r.r);
const confirm = (ref, amount) => svc(`select public.confirm_payment($1, $2, 'txn-' || $1) as r`, [ref, amount]).then(r => r.r);
const accept = (ph, id) => svc(`select public.plan_call_accept($1, $2) as r`, [ph, id]).then(r => r.r);
const cancel = (u, id) => svc(`select public.plan_call_cancel($1, $2) as r`, [u, id]).then(r => r.r);
const detail = (u, id) => svc(`select public.plan_call_detail($1, $2) as r`, [u, id]).then(r => r.r);
const pending = ph => svc(`select public.plan_call_pending($1) as r`, [ph]).then(r => r.r.items);
const payment = id => pg1(`select * from payments where id = $1`, [id]);
/** Mở + trả một lần tìm nhanh; trả về [paymentId, planRequestId]. */
const paidQuick = async u => {
  const c = await checkout(u);
  assert.equal(c.code, 0, JSON.stringify(c));
  const out = await confirm(c.data.reference, c.data.amount);
  return [c.data.paymentId, out.planRequestId, out];
};

const price = Number((await pg1(`select consultation_price_vnd from platform_settings`)).consultation_price_vnd);

section('checkout không có dược sĩ');
await check('không ai trực → 4004, không tạo thanh toán', async () => {
  const U = await seedUser('Bệnh nhân A');
  const r = await checkout(U);
  assert.equal(r.code, 4004);
  assert.equal((await pg1(`select count(*)::int n from payments where patient_id = $1`, [U])).n, 0);
});

const PH = await seedPharmacist({ name: 'DS Một', onDuty: true, token: 'tok-ph1' });
const PH2 = await seedPharmacist({ name: 'DS Hai', onDuty: true, token: 'tok-ph2' });

await check('có người trực → thanh toán PENDING giá chung, chưa có dược sĩ, đánh dấu quick', async () => {
  const U = await seedUser('Bệnh nhân B');
  const r = await checkout(U);
  assert.equal(r.code, 0, JSON.stringify(r));
  assert.equal(Number(r.data.amount), price);
  const p = await payment(r.data.paymentId);
  assert.equal(p.pharmacist_id, null);
  assert.equal(p.status, 'PENDING');
  assert.equal(p.request.quick, true);
  assert.equal(p.request.topic, 'Đau đầu');
});
await check('đang có phiên ACTIVE → 4016', async () => {
  const U = await seedUser('Bệnh nhân C');
  await pg(`insert into consultation_sessions (patient_id, pharmacist_id, status) values ($1, $2, 'ACTIVE')`, [U, PH]);
  assert.equal((await checkout(U)).code, 4016);
});
await check('có dược sĩ thì như cũ (yêu cầu tức thì)', async () => {
  const U = await seedUser('Bệnh nhân D');
  const r = await checkout(U, PH);
  assert.equal(r.code, 0, JSON.stringify(r));
  assert.equal((await payment(r.data.paymentId)).pharmacist_id, PH);
});
await check('lịch hẹn vẫn bắt buộc có dược sĩ', async () => {
  const U = await seedUser('Bệnh nhân E');
  assert.equal((await checkout(U, null, new Date(Date.now() + 864e5).toISOString())).code, 4001);
});

section('trả xong → yêu cầu phát cho mọi dược sĩ đang trực');
await check('confirm mở yêu cầu 5 phút, trả token của cả hai dược sĩ, nối payment', async () => {
  const U = await seedUser('Bệnh nhân F');
  const [pay, req, out] = await paidQuick(U);
  assert.ok(req);
  assert.deepEqual([...out.pharmacistTokens].sort(), ['tok-ph1', 'tok-ph2']);
  assert.equal(out.refundReason, undefined);
  assert.equal((await payment(pay)).plan_request_id, req);
  const r = await pg1(`select status, extract(epoch from expires_at - created_at)::int s, topic, request_note
    from plan_call_requests where id = $1`, [req]);
  assert.deepEqual(r, { status: 'OPEN', s: 300, topic: 'Đau đầu', request_note: 'Từ sáng' });
  const d = await detail(U, req);
  assert.equal(d.paid, true);
  assert.equal((await pending(PH)).filter(i => i.id === req).length, 1);
});
await check('callback lặp → ALREADY_CONFIRMED kèm planRequestId, không mở yêu cầu thứ hai', async () => {
  const U = await seedUser('Bệnh nhân G');
  const c = await checkout(U);
  const first = await confirm(c.data.reference, c.data.amount);
  const again = await confirm(c.data.reference, c.data.amount);
  assert.equal(again.outcome, 'ALREADY_CONFIRMED');
  assert.equal(again.planRequestId, first.planRequestId);
  assert.equal((await pg1(`select count(*)::int n from plan_call_requests where patient_id = $1`, [U])).n, 1);
});
await check('mọi dược sĩ rời ca trong lúc trả → hoàn PHARMACIST_UNAVAILABLE', async () => {
  const U = await seedUser('Bệnh nhân H');
  const c = await checkout(U);
  await pg(`update pharmacist_profiles set on_duty = false where user_id in ($1, $2)`, [PH, PH2]);
  try {
    const out = await confirm(c.data.reference, c.data.amount);
    assert.equal(out.refundReason, 'PHARMACIST_UNAVAILABLE');
    assert.equal((await payment(c.data.paymentId)).status, 'REFUND_PENDING');
  } finally {
    await pg(`update pharmacist_profiles set on_duty = true where user_id in ($1, $2)`, [PH, PH2]);
  }
});

section('nhận đầu tiên thắng, tiền theo người nhận');
await check('nhận → phiên ACTIVE không call_source, thanh toán gắn dược sĩ + phiên, không trừ lượt', async () => {
  const U = await seedUser('Bệnh nhân I');
  const [pay, req] = await paidQuick(U);
  const a = await accept(PH, req);
  assert.equal(a.accepted, true);
  assert.equal(a.source, 'PAID');
  const s = await pg1(`select status, call_source, pharmacist_id from consultation_sessions where id = $1`, [a.sessionId]);
  assert.deepEqual(s, { status: 'ACTIVE', call_source: null, pharmacist_id: PH });
  const p = await payment(pay);
  assert.equal(p.pharmacist_id, PH);
  assert.equal(p.session_id, a.sessionId);
  assert.equal(p.status, 'PAID');
  assert.equal((await pg1(`select count(*)::int n from call_quota_ledger where session_id = $1`, [a.sessionId])).n, 0);
  await fails(accept(PH2, req), 'already taken');
});
await check('kết thúc phiên → SETTLED, thu nhập CONSULTATION cho người nhận, có hoá đơn', async () => {
  const U = await seedUser('Bệnh nhân J');
  const [pay, req] = await paidQuick(U);
  const a = await accept(PH2, req);
  await pg(`update consultation_sessions set status = 'COMPLETED', ended_at = now() where id = $1`, [a.sessionId]);
  assert.equal((await payment(pay)).status, 'SETTLED');
  const e = await pg(`select pharmacist_id, kind, amount_vnd from pharmacist_earnings where payment_id = $1`, [pay]);
  assert.deepEqual(e, [{ pharmacist_id: PH2, kind: 'CONSULTATION', amount_vnd: price }]);
  assert.equal((await pg1(`select count(*)::int n from consultation_invoices where payment_id = $1`, [pay])).n, 1);
});

section('không ai nhận → hoàn tiền');
await check('bệnh nhân huỷ → REFUND_PENDING CANCELLED_BY_PATIENT', async () => {
  const U = await seedUser('Bệnh nhân K');
  const [pay, req] = await paidQuick(U);
  const after = await cancel(U, req);
  assert.equal(after.status, 'CANCELLED');
  const p = await payment(pay);
  assert.deepEqual([p.status, p.refund_reason], ['REFUND_PENDING', 'CANCELLED_BY_PATIENT']);
});
await check('hết hạn (cron plan-calls) → REFUND_PENDING EXPIRED', async () => {
  const U = await seedUser('Bệnh nhân L');
  const [pay, req] = await paidQuick(U);
  await pg(`update plan_call_requests set expires_at = now() - interval '1 second' where id = $1`, [req]);
  await svc(`select public.claim_plan_call_timeouts() as r`);
  assert.equal((await pg1(`select status from plan_call_requests where id = $1`, [req])).status, 'EXPIRED');
  const p = await payment(pay);
  assert.deepEqual([p.status, p.refund_reason], ['REFUND_PENDING', 'EXPIRED']);
  await fails(accept(PH, req), 'no longer available');
});
await check('yêu cầu dùng lượt đóng → không đụng thanh toán nào', async () => {
  const U = await seedUser('Bệnh nhân M');
  const r = await pg1(`insert into plan_call_requests (patient_id, expires_at) values ($1, now() + interval '1 minute')
    returning id`, [U]);
  await cancel(U, r.id);
  assert.equal((await pg1(`select count(*)::int n from payments where patient_id = $1`, [U])).n, 0);
});

section('quyền');
await check('client không gọi được hàm trigger hoàn tiền', async () => {
  const U = await seedUser('Bệnh nhân N');
  await fails(asUser(U, `select private.plan_request_refund()`), 'permission denied|trigger functions');
});

done();
