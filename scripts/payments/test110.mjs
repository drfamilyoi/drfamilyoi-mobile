// Kiểm 110 trên PGlite: harness + 082/083/084/096/098/099/102/103/104/106 + phần bảng của 085, rồi 110 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test110.mjs
import { db, mig, svc, asUser, as, pg, pg1, fails, section, check, seedUser, seedPharmacist, done } from './harness.mjs';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';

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
// 085: chỉ phần bucket + bảng + quyền đọc tệp + ghi chú (phần chat cần 066, harness không có). Storage dựng tối thiểu.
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
for (const run of [1, 2]) {
  try { await db.exec(mig('110_quota_rules_and_plan_request_note.sql')); }
  catch (e) { console.log(`110 lần chạy ${run} lỗi: ${e.message}`); process.exit(1); }
}
console.log('110 chạy hai lần: ok');

const sub = async (u, pkg, cancelled = false) => {
  const pay = await pg1(`insert into payments (patient_id, amount, status) values ($1, 0, 'PAID') returning id`, [u]);
  return pg1(`insert into subscriptions (user_id, package, starts_at, ends_at, period, payment_id, cancelled_at)
    values ($1, $2, now() - interval '1 minute', now() + interval '1 month', 'MONTHLY', $3, $4) returning id`,
    [u, pkg, pay.id, cancelled ? new Date().toISOString() : null]);
};
const group = async (host, ...members) => {
  const g = (await pg1(`insert into family_groups (host_id, name) values ($1, 'Nhà') returning id`, [host])).id;
  for (const m of members) await pg(`insert into family_relationships (caregiver_id, patient_id, relationship, group_id)
    values ($1, $2, 'Con', $3)`, [host, m, g]);
  return g;
};
let phone = 500;
const verify = u => pg(`update users set phone = $2 where id = $1`, [u, `84900000${phone++}`]);
const source = u => svc(`select public.consultation_call_source($1) as r`, [u]).then(r => r.r);
const ai = (u, at) => pg1(`select private.ai_quota_reserve_at($1, $2::timestamptz) as r`, [u, at]).then(r => r.r);
const aiView = (u, at) => pg1(`select private.ai_quota_view($1, $2::timestamptz) as r`, [u, at]).then(r => r.r);
const create = (u, args = {}) => svc(`select public.plan_call_create($1, $2, $3, $4, $5::uuid[]) as r`,
  [u, args.pharmacist ?? null, args.topic ?? null, args.note ?? null, args.files ?? null]).then(r => r.r);
const accept = (ph, id) => svc(`select public.plan_call_accept($1, $2) as r`, [ph, id]).then(r => r.r);
const cancel = (u, id) => svc(`select public.plan_call_cancel($1, $2) as r`, [u, id]).then(r => r.r);
const pending = ph => svc(`select public.plan_call_pending($1) as r`, [ph]).then(r => r.r.items);
const PH = await seedPharmacist({ name: 'DS', onDuty: true, token: 'tok-ph' });
const T0 = '2026-11-12T02:15:00Z';
const plus = (h) => new Date(Date.parse(T0) + h * 3600e3).toISOString();

section('1. AI gói trả phí: 24 giờ cuộn từ tin đầu tiên');
await check('người Vàng không nhóm: tin đầu lúc 09:15 mở cửa sổ tới 09:15 hôm sau', async () => {
  const U = await seedUser('Vàng một mình'); await sub(U, 'GOLD');
  assert.equal((await aiView(U, T0)).own.resetsAt, null, 'chưa nhắn: chưa có mốc');
  const r = await ai(U, T0);
  assert.deepEqual([r.allowed, r.used, r.limit, r.period], [true, 1, 30, 'DAY']);
  assert.equal(new Date(r.resetsAt).toISOString(), plus(24));
  assert.equal((await ai(U, plus(23.9))).used, 2, 'qua 00:00 VN vẫn cùng cửa sổ');
  const next = await ai(U, plus(24));
  assert.deepEqual([next.used, new Date(next.resetsAt).toISOString()], [1, plus(48)]);
});
await check('nhóm Gia đình: ai nhắn trước mở cửa sổ cho cả nhóm', async () => {
  const H = await seedUser('Chủ Gia đình'), M = await seedUser('Thành viên Miễn phí'), M2 = await seedUser('Thành viên 2');
  await sub(H, 'FAMILY'); await group(H, M, M2);
  const a = await ai(M, T0);
  assert.deepEqual([a.pool, a.used, a.limit], ['GROUP', 1, 15]);
  const b = await ai(H, plus(5));
  const c = await ai(M2, plus(10));
  assert.deepEqual([b.used, c.used], [2, 3]);
  assert.equal(new Date(c.resetsAt).toISOString(), plus(24), 'mốc là tin đầu tiên của nhóm, không phải của người nhắn sau');
  const v = await aiView(H, plus(12));
  assert.deepEqual([v.group.used, new Date(v.group.resetsAt).toISOString()], [3, plus(24)]);
});
await check('hết 15 tin: chặn tới đúng mốc 24 giờ, rồi mở lại', async () => {
  const H = await seedUser('Chủ hết lượt'); await sub(H, 'FAMILY');
  for (let i = 0; i < 15; i++) await ai(H, plus(i * 0.1));
  const blocked = await ai(H, plus(20));
  assert.deepEqual([blocked.allowed, new Date(blocked.resetsAt).toISOString()], [false, plus(24)]);
  assert.equal((await ai(H, plus(24))).allowed, true);
});
await check('cửa sổ ngày cũ (00:00 → 00:00) đang chạy vẫn được dùng tới hết', async () => {
  const U = await seedUser('Cửa sổ cũ'); await sub(U, 'GOLD');
  const start = '2026-11-11T17:00:00Z', end = '2026-11-12T17:00:00Z'; // 00:00 VN 12/11 → 00:00 VN 13/11
  await pg(`insert into ai_quota_windows (owner_id, pool, starts_at, ends_at, used) values ($1, 'OWN', $2, $3, 4)`, [U, start, end]);
  const r = await ai(U, T0);
  assert.deepEqual([r.used, new Date(r.resetsAt).toISOString()], [5, new Date(end).toISOString()]);
});
await check('Miễn phí không nhóm: vẫn 5 tin / 7 ngày cuộn', async () => {
  const U = await seedUser('Miễn phí');
  const r = await ai(U, T0);
  assert.deepEqual([r.pool, r.limit, r.period, new Date(r.resetsAt).toISOString()], ['FREE', 5, 'WEEK', plus(24 * 7)]);
});
await check('nhóm của chủ Miễn phí: mỗi người dùng túi Miễn phí của mình', async () => {
  const H = await seedUser('Chủ Miễn phí'), M = await seedUser('Thành viên nhóm miễn phí');
  await group(H, M);
  const a = await ai(M, T0), b = await ai(H, T0);
  assert.deepEqual([a.pool, a.used, b.pool, b.used], ['FREE', 1, 'FREE', 1]);
});
await check('S62: aiToday đếm tin trong cửa sổ đang chạy của túi nhóm', async () => {
  const H = await seedUser('Chủ xem S62'), M = await seedUser('Con S62');
  await sub(H, 'GOLD'); await group(H, M);
  await pg1(`select private.ai_quota_reserve_at($1, now() - interval '2 hours')`, [M]);
  await pg1(`select private.ai_quota_reserve_at($1, now() - interval '1 hour')`, [M]);
  const o = (await asUser(H, `select public.family_plan_overview() as r`))[0].r;
  assert.equal(o.members.find(m => m.id === M).aiToday, 2);
  assert.equal(o.aiPool.used, 2);
});

section('2. Lượt thử chỉ cho Miễn phí');
await check('người Vàng có số đã xác minh: không dùng lượt thử, dùng túi gói', async () => {
  const U = await seedUser('Vàng có số'); await verify(U); await sub(U, 'GOLD');
  const s = await source(U);
  assert.deepEqual([s.source, s.trialEligible, s.trialRemaining, s.groupRemaining], ['GROUP_QUOTA', false, 3, 6]);
  const a = await accept(PH, (await create(U, { topic: 'Liều dùng' })).id);
  const d = await pg1(`select source from call_quota_ledger where session_id = $1 and entry_type = 'DEDUCT'`, [a.sessionId]);
  assert.equal(d.source, 'GROUP');
});
await check('người Vàng hết túi, không nhóm: NONE (lượt thử không bù)', async () => {
  const U = await seedUser('Vàng hết túi'); await verify(U); await sub(U, 'GOLD');
  const pot = await pg1(`select id from call_quota_ledger where owner_id = $1 and entry_type = 'GRANT' and source = 'GROUP'`, [U]);
  await pg(`insert into call_quota_ledger (owner_id, source, entry_type, amount, grant_id, member_id, reason)
            values ($1, 'GROUP', 'ADJUST', -6, $2, $1, 'test')`, [U, pot.id]);
  assert.equal((await source(U)).source, 'NONE');
  await fails(create(U, { topic: 'x' }), 'no plan calls left');
});
await check('người Miễn phí không nhóm: lượt thử', async () => {
  const U = await seedUser('Miễn phí có số'); await verify(U);
  const s = await source(U);
  assert.deepEqual([s.source, s.trialEligible, s.maxCallMinutes], ['TRIAL', true, 5]);
});
await check('thành viên Miễn phí trong nhóm Vàng: túi nhóm trước, giữ lượt thử', async () => {
  const H = await seedUser('Chủ Vàng'), M = await seedUser('Con có số');
  await sub(H, 'GOLD'); await group(H, M); await verify(M);
  assert.equal((await source(M)).source, 'GROUP_QUOTA');
  const a = await accept(PH, (await create(M, { topic: 'Tác dụng phụ' })).id);
  const d = await pg1(`select owner_id, source from call_quota_ledger where session_id = $1 and entry_type = 'DEDUCT'`, [a.sessionId]);
  assert.deepEqual([d.owner_id, d.source], [H, 'GROUP']);
  // phiên < 60 s trả lượt khi kết thúc; rồi túi nhóm hết → lượt thử
  await pg(`update consultation_sessions set status = 'COMPLETED', ended_at = now() where id = $1`, [a.sessionId]);
  const pot = await pg1(`select id from call_quota_ledger where owner_id = $1 and entry_type = 'GRANT' and source = 'GROUP'`, [H]);
  await pg(`insert into call_quota_ledger (owner_id, source, entry_type, amount, grant_id, member_id, reason)
            values ($1, 'GROUP', 'ADJUST', -6, $2, $1, 'test')`, [H, pot.id]);
  assert.equal((await source(M)).source, 'TRIAL');
});
await check('chủ nhóm tắt quyền gọi của thành viên Miễn phí: dùng lượt thử của mình', async () => {
  const H = await seedUser('Chủ tắt quyền'), M = await seedUser('Con bị tắt');
  await sub(H, 'FAMILY'); await group(H, M); await verify(M);
  await asUser(H, `select public.set_family_feature($1, 'PLAN_CALLS', false)`, [M]);
  const s = await source(M);
  assert.deepEqual([s.source, s.memberAllowed], ['TRIAL', false]);
});
await check('gói đã huỷ (về Miễn phí): lượt thử dùng lại được', async () => {
  const U = await seedUser('Huỷ gói'); await verify(U);
  await sub(U, 'FAMILY', true);
  const pot = await pg1(`select id from call_quota_ledger where owner_id = $1 and entry_type = 'GRANT' and source = 'GROUP'`, [U]);
  if (pot) await pg(`insert into call_quota_ledger (owner_id, source, entry_type, amount, grant_id, member_id, reason)
            values ($1, 'GROUP', 'ADJUST', -4, $2, $1, 'test')`, [U, pot.id]);
  const s = await source(U);
  assert.deepEqual([s.source, s.trialEligible], ['TRIAL', true]);
});

section('3. Chủ đề, ghi chú, tệp của yêu cầu dùng lượt');
const PAT = await seedUser('Bệnh nhân có tệp'); await verify(PAT);
const file = async (owner, name = 'a.jpg') => {
  const id = randomUUID(), path = `${owner}/${id}/${name}`;
  await pg(`insert into storage.objects (bucket_id, name) values ('consultation-attachments', $1)`, [path]);
  await as('authenticated', owner, `insert into consultation_attachments (id, storage_path, file_name, mime_type, size_bytes)
    values ($1, $2, $3, 'image/jpeg', 100)`, [id, path, name]);
  return { id, path };
};
let req, f1, f2;
await check('gửi kèm chủ đề, ghi chú, 2 tệp → lưu trên yêu cầu, p15 thấy chủ đề + ghi chú + số tệp', async () => {
  f1 = await file(PAT); f2 = await file(PAT, 'b.pdf');
  req = await create(PAT, { topic: '  Tương tác thuốc  ', note: 'Đang uống Warfarin', files: [f1.id, f2.id] });
  assert.deepEqual([req.topic, req.requestNote], ['Tương tác thuốc', 'Đang uống Warfarin']);
  const item = (await pending(PH)).find(i => i.id === req.id);
  assert.deepEqual([item.topic, item.requestNote, item.attachmentCount], ['Tương tác thuốc', 'Đang uống Warfarin', 2]);
});
await check('dược sĩ chưa nhận thì không đọc được tệp; nhận rồi thì đọc được, phiên có chủ đề + ghi chú', async () => {
  const readable = (u, p) => as('authenticated', u, `select private.consultation_attachment_readable($1) as ok`, [p]).then(r => r.rows[0].ok);
  assert.equal(await readable(PH, f1.path), false);
  assert.equal(await readable(PAT, f1.path), true);
  const a = await accept(PH, req.id);
  assert.equal(await readable(PH, f1.path), true);
  const s = await pg1(`select topic, request_note from consultation_sessions where id = $1`, [a.sessionId]);
  assert.deepEqual([s.topic, s.request_note], ['Tương tác thuốc', 'Đang uống Warfarin']);
  const notes = (await asUser(PH, `select public.consultation_note_attachments($1) as r`, [a.sessionId]))[0].r;
  assert.deepEqual(notes.map(n => n.name).sort(), ['a.jpg', 'b.pdf']);
  const OTHER = await seedUser('Người lạ');
  assert.deepEqual((await asUser(OTHER, `select public.consultation_note_attachments($1) as r`, [a.sessionId]))[0].r, []);
  assert.equal(await readable(OTHER, f1.path), false);
  await pg(`update consultation_sessions set status = 'COMPLETED', ended_at = now() where id = $1`, [a.sessionId]);
});
await check('"Thử lại" gửi lại cùng tệp: tệp chuyển từ yêu cầu cũ chưa thành phiên', async () => {
  const g = await file(PAT, 'c.jpg');
  const r1 = await create(PAT, { topic: 'Liều dùng', files: [g.id] });
  await cancel(PAT, r1.id);
  const r2 = await create(PAT, { topic: 'Liều dùng', files: [g.id] });
  const a = await pg1(`select plan_request_id from consultation_attachments where id = $1`, [g.id]);
  assert.equal(a.plan_request_id, r2.id);
  await cancel(PAT, r2.id);
});
await check('tệp đã thành phiên, tệp của người khác, chủ đề > 200, > 5 tệp: từ chối', async () => {
  await fails(create(PAT, { topic: 'x', files: [f1.id] }), 'already used attachment');
  const OTHER = await seedUser('Chủ tệp khác'); const o = await file(OTHER);
  await fails(create(PAT, { topic: 'x', files: [o.id] }), 'already used attachment');
  await fails(create(PAT, { topic: 'x'.repeat(201) }), 'topic must be 1 to 200');
  const many = []; for (let i = 0; i < 6; i++) many.push((await file(PAT, `m${i}.jpg`)).id);
  await fails(create(PAT, { topic: 'x', files: many }), 'at most 5 attachments');
});
await check('BE cũ (không gửi chủ đề) vẫn chạy: yêu cầu không chủ đề', async () => {
  const U = await seedUser('BE cũ'); await verify(U);
  const r = (await svc(`select public.plan_call_create($1, null) as r`, [U])).r;
  assert.deepEqual([r.status, r.topic], ['OPEN', null]);
  assert.equal(Number((await pg1(`select count(*) n from pg_proc where proname = 'plan_call_create'`)).n), 1, 'chỉ một bản hàm');
});
await check('client không tự gắn tệp vào yêu cầu', async () => {
  const id = randomUUID(), path = `${PAT}/${id}/x.jpg`;
  await pg(`insert into storage.objects (bucket_id, name) values ('consultation-attachments', $1)`, [path]);
  await fails(as('authenticated', PAT, `insert into consultation_attachments (id, storage_path, file_name, mime_type, size_bytes, plan_request_id)
    values ($1, $2, 'x.jpg', 'image/jpeg', 1, $3)`, [id, path, req.id]), 'permission denied|row-level security');
});

done();
