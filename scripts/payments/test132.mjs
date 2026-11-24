// Kiểm 132 trên PGlite: chuỗi của test130 + 130, rồi 132 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test132.mjs
import { db, mig, svc, pg, pg1, fails, section, check, seedUser, seedPharmacist, done } from './harness.mjs';
import assert from 'node:assert/strict';

// ---- Prelude: identical to test130.mjs lines 6-41 ----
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
await db.exec(mig('130_paid_quick_match.sql'));
// ---- 132 ----
// session_dto gọi dfoi_consultation.request_expired, harness không có; như pg_dump, bỏ kiểm thân hàm SQL lúc tạo.
await db.exec(`set check_function_bodies = off;
  alter table public.pharmacist_profiles add column if not exists consultation_fee_vnd integer not null default 50000;`);
for (const run of [1, 2]) {
  try { await db.exec(mig('132_free_consultation.sql')); }
  catch (e) { console.log(`132 lần chạy ${run} lỗi: ${e.message}`); process.exit(1); }
}
console.log('132 chạy hai lần: ok');

const create = u => svc(`select public.free_consult_create($1, 'Đau đầu', 'Từ sáng', null) as r`, [u]).then(r => r.r);
const accept = (ph, id) => svc(`select public.plan_call_accept($1, $2) as r`, [ph, id]).then(r => r.r);
const pending = ph => svc(`select public.plan_call_pending($1) as r`, [ph]).then(r => r.r.items);
const end = s => pg(`update consultation_sessions set status = 'COMPLETED', ended_at = now() where id = $1`, [s]);

const P = await seedUser('Bệnh nhân Miễn phí', 'PATIENT', 'tok-p');
const PH1 = await seedPharmacist({ name: 'DS Một', onDuty: true, token: 'tok-ph1' });
const PH2 = await seedPharmacist({ name: 'DS Hai', onDuty: true, token: 'tok-ph2' });

section('AC5: không ai nhận phiên miễn phí');
await check('dược sĩ 50.000₫ chưa bật "Nhận khách hàng mới" → conflict, không tạo yêu cầu', async () => {
  await fails(create(P), /no free pharmacist/);
  assert.equal(Number((await pg1(`select count(*) n from plan_call_requests where patient_id = $1`, [P])).n), 0);
});

section('AC1/AC3: dược sĩ bật "Nhận khách hàng mới"');
await pg(`update pharmacist_profiles set accepts_free_sessions = true where user_id = $1`, [PH1]);
let req;
await check('tạo được; chỉ đẩy tới dược sĩ đủ điều kiện', async () => {
  req = await create(P);
  assert.equal(req.free, true);
  assert.equal(req.source, 'FREE');
  assert.deepEqual(req.pharmacistTokens, ['tok-ph1']);
});
await check('hộp p15: PH1 thấy (free = true), PH2 không thấy', async () => {
  const mine = await pending(PH1);
  assert.equal(mine.length, 1);
  assert.equal(mine[0].free, true);
  assert.deepEqual(await pending(PH2), []);
});
await check('PH2 bấm Nhận → conflict', async () => {
  await fails(accept(PH2, req.id), /request no longer available/);
});
let session;
await check('PH1 nhận → phiên ACTIVE free, không call_source, không chạm sổ lượt', async () => {
  const a = await accept(PH1, req.id);
  assert.equal(a.accepted, true);
  assert.equal(a.source, 'FREE');
  session = a.sessionId;
  const s = await pg1(`select free, call_source, status from consultation_sessions where id = $1`, [session]);
  assert.deepEqual([s.free, s.call_source, s.status], [true, null, 'ACTIVE']);
  assert.equal(Number((await pg1(`select count(*) n from call_quota_ledger where session_id = $1`, [session])).n), 0);
});
await check('AC4: gọi video trong phiên miễn phí bị từ chối', async () => {
  await fails(svc(`select public.call_start($1, $2, 'VIDEO') as r`, [P, session]), /video is not available/);
});
await check('AC3: kết thúc phiên → không có dòng thu nhập nào', async () => {
  await end(session);
  assert.equal(Number((await pg1(`select count(*) n from pharmacist_earnings where session_id = $1`, [session])).n), 0);
});

section('AC2: không giới hạn');
await check('20 phiên miễn phí liên tiếp đều được', async () => {
  for (let i = 0; i < 20; i++) {
    const r = await create(P);
    const a = await accept(PH1, r.id);
    assert.equal(a.accepted, true, `lần ${i + 1}`);
    await end(a.sessionId);
  }
});

section('dược sĩ 0₫ (DFOI-443) cũng đủ điều kiện, không cần bật công tắc');
await check('PH1 tắt công tắc, PH2 giá 0₫ → yêu cầu đi tới PH2', async () => {
  await pg(`update pharmacist_profiles set accepts_free_sessions = false where user_id = $1`, [PH1]);
  // 443 sẽ gỡ trigger sàn 50.000₫; ở đây gỡ tạm cho dòng test.
  await pg(`alter table pharmacist_profiles disable trigger user`);
  await pg(`update pharmacist_profiles set consultation_fee_vnd = 0 where user_id = $1`, [PH2]);
  await pg(`alter table pharmacist_profiles enable trigger user`);
  const r = await create(P);
  assert.deepEqual(r.pharmacistTokens, ['tok-ph2']);
});

section('yêu cầu theo gói không đổi');
await check('dược sĩ không đủ điều kiện miễn phí vẫn thấy yêu cầu thường', async () => {
  await pg(`update plan_call_requests set status = 'CANCELLED', closed_at = now() where status = 'OPEN'`);
  await pg(`insert into plan_call_requests (patient_id, expires_at) values ($1, now() + interval '1 minute')`, [P]);
  assert.equal((await pending(PH1)).length, 1);
  assert.equal((await pending(PH1))[0].free, false);
});

done();
