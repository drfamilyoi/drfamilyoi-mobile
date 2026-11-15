// Kiểm 106 trên PGlite: harness + 082/083/084/096/098/099/103, rồi 106 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test106.mjs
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
await db.exec(mig('103_plan_quick_match.sql'));
// Harness rút gọn: thêm cột/giá trị của 086 mà 106 và resubmit cần.
await db.exec(`alter table public.pharmacist_applications
  add column if not exists proposed_fee_vnd integer,
  add column if not exists rejection_reason text,
  add column if not exists reviewed_by uuid,
  add column if not exists reviewed_at timestamptz;
  alter table public.pharmacist_applications drop constraint if exists pharmacist_applications_status_check;
  alter table public.pharmacist_applications add constraint pharmacist_applications_status_check
    check (status in ('PENDING','APPROVED','REJECTED','CHANGES_REQUESTED'));`);
for (const run of [1, 2]) {
  try { await db.exec(mig('106_free_calls_fixed_price.sql')); }
  catch (e) { console.log(`106 lần chạy ${run} lỗi: ${e.message}`); process.exit(1); }
}
console.log('106 chạy hai lần: ok');

const sub = async (u, pkg) => {
  const pay = await pg1(`insert into payments (patient_id, amount, status) values ($1, 0, 'PAID') returning id`, [u]);
  return pg(`insert into subscriptions (user_id, package, starts_at, ends_at, period, payment_id)
    values ($1, $2, now(), now() + interval '1 month', 'MONTHLY', $3)`, [u, pkg, pay.id]);
};
const PH1 = await seedPharmacist({ name: 'DS 1', onDuty: true, token: 'tok-ph1' });
const PH2 = await seedPharmacist({ name: 'DS 2', onDuty: true, token: 'tok-ph2' });
const OFF = await seedPharmacist({ name: 'DS ngoài ca', onDuty: false, token: 'tok-off' });
const FAM = await seedUser('Gói gia đình', 'PATIENT', 'tok-fam');
const TRI = await seedUser('Lượt thử');
await pg(`update users set phone = '84900000777' where id = $1`, [TRI]);
const SOLO = await seedUser('Không lượt');
await sub(FAM, 'FAMILY');

const create = (u, ph = null) => svc(`select public.plan_call_create($1, $2) as r`, [u, ph]).then(r => r.r);
const pending = ph => svc(`select public.plan_call_pending($1) as r`, [ph]).then(r => r.r.items);
const accept = (ph, id) => svc(`select public.plan_call_accept($1, $2) as r`, [ph, id]).then(r => r.r);
const reject = (ph, id) => svc(`select public.plan_call_reject($1, $2) as r`, [ph, id]).then(r => r.r);
const cancel = (u, id) => svc(`select public.plan_call_cancel($1, $2) as r`, [u, id]).then(r => r.r);
const balance = async owner => Number((await pg1(`select coalesce(sum(remaining), 0) n from private.quota_pots($1, 'GROUP', now())`, [owner])).n);
const book = (u, ph, startsAt) => svc(`select public.plan_booking_create($1, $2::jsonb) as r`,
  [u, JSON.stringify({ pharmacistId: ph, startsAt, topic: 'Đau đầu' })]).then(r => r.r);
const bookApi = (op, actor, args = {}) => svc(`select consultation_booking_api($1, $2, $3::jsonb) r`,
  [op, actor, JSON.stringify(args)]).then(x => x.r);

section('giá cố định');
await check('consultation_fees trả 50.000 cho mọi dược sĩ, đổi theo platform_settings', async () => {
  const f = await pg(`select pharmacist_id, fee_vnd from public.consultation_fees(array[$1, $2]::uuid[])`, [PH1, PH2]);
  assert.deepEqual(f.map(r => r.fee_vnd), [50000, 50000]);
  await pg(`update platform_settings set consultation_price_vnd = 55000`);
  assert.equal((await pg1(`select fee_vnd from public.consultation_fee($1)`, [PH1])).fee_vnd, 55000);
  await pg(`update platform_settings set consultation_price_vnd = 50000`);
});

section('yêu cầu gửi thẳng một dược sĩ');
let directId;
await check('dược sĩ khác không thấy, không nhận được; token chỉ của dược sĩ được chọn', async () => {
  const r = await create(FAM, PH1);
  directId = r.id;
  assert.deepEqual(r.pharmacistTokens, ['tok-ph1']);
  assert.equal((await pending(PH2)).some(i => i.id === directId), false);
  const mine = (await pending(PH1)).find(i => i.id === directId);
  assert.equal(mine.direct, true);
  await fails(accept(PH2, directId), 'request no longer available');
});
await check('dược sĩ được chọn từ chối → yêu cầu đóng ngay (không chờ 3 phút), không chạm sổ lượt', async () => {
  const before = await balance(FAM);
  await reject(PH1, directId);
  const s = await pg1(`select status, close_reason from plan_call_requests where id = $1`, [directId]);
  assert.deepEqual([s.status, s.close_reason], ['CANCELLED', 'REJECTED']);
  const dto = (await svc(`select public.plan_call_detail($1, $2) as r`, [FAM, directId])).r;
  assert.equal(dto.closeReason, 'REJECTED');
  assert.equal(dto.pharmacistId, PH1);
  assert.equal(await balance(FAM), before);
});
await check('dược sĩ được chọn nhận → trừ 1 lượt', async () => {
  const before = await balance(FAM);
  const r = await create(FAM, PH1);
  const a = await accept(PH1, r.id);
  assert.equal(a.accepted, true);
  assert.equal(await balance(FAM), before - 1);
  await pg(`update consultation_sessions set status = 'COMPLETED', ended_at = now() where id = $1`, [a.sessionId]);
});
await check('dược sĩ ngoài ca → conflict: pharmacist not on duty; không lượt → no plan calls left', async () => {
  await fails(create(FAM, OFF), 'pharmacist not on duty');
  await fails(create(SOLO, PH1), 'no plan calls left');
});
await check('yêu cầu không chọn dược sĩ (376) vẫn tới mọi dược sĩ trong ca', async () => {
  const r = await create(FAM);
  assert.deepEqual([...r.pharmacistTokens].sort(), ['tok-ph1', 'tok-ph2']);
  assert.equal((await pending(PH1)).some(i => i.id === r.id), true);
  assert.equal((await pending(PH2)).some(i => i.id === r.id), true);
  await cancel(FAM, r.id);
});

section('đặt lịch bằng lượt');
const tmr = await pg1(`select extract(isodow from (now() at time zone 'Asia/Ho_Chi_Minh')::date + 1)::int wd`);
for (const ph of [PH1, PH2]) await pg(`insert into availability_periods (user_id, weekday, starts_at, ends_at)
  values ($1, $2, '08:00', '12:00')`, [ph, tmr.wd]);
const slots = async ph => (await pg(`select starts_at from dfoi_consultation.booking_free_slots($1, now()) order by 1`, [ph]))
  .map(r => r.starts_at.toISOString());

let bookingId;
await check('có lượt → tạo lịch, trừ 1 lượt, dòng DEDUCT gắn booking_id', async () => {
  const before = await balance(FAM);
  const r = await book(FAM, PH1, (await slots(PH1))[0]);
  assert.equal(r.code, 0, JSON.stringify(r));
  bookingId = r.data.booking.id;
  assert.equal(r.data.quota.source, 'GROUP_QUOTA');
  assert.equal(await balance(FAM), before - 1);
  const d = await pg1(`select session_id, unit from call_quota_ledger where booking_id = $1 and entry_type = 'DEDUCT'`, [bookingId]);
  assert.deepEqual([d.session_id, d.unit], [null, 1]);
});
await check('không lượt → 403/4002, không có lịch nào được tạo', async () => {
  const r = await book(SOLO, PH2, (await slots(PH2))[0]);
  assert.equal(r.code, 4002);
  assert.equal(Number((await pg1(`select count(*) n from consultation_bookings where patient_id = $1`, [SOLO])).n), 0);
});
await check('hold thất bại giữa chừng → 4002 và không còn lịch nào (savepoint)', async () => {
  const n0 = Number((await pg1(`select count(*) n from consultation_bookings`)).n);
  await pg(`alter function private.quota_hold_booking(uuid, uuid) rename to qhb_real`);
  await pg(`create function private.quota_hold_booking(p_user uuid, p_booking uuid) returns jsonb language plpgsql as $$
    begin raise exception 'conflict: no quota left'; end $$`);
  try {
    const r = await book(FAM, PH2, (await slots(PH2))[0]);
    assert.equal(r.code, 4002, JSON.stringify(r));
  } finally {
    await pg(`drop function private.quota_hold_booking(uuid, uuid)`);
    await pg(`alter function private.qhb_real(uuid, uuid) rename to quota_hold_booking`);
  }
  assert.equal(Number((await pg1(`select count(*) n from consultation_bookings`)).n), n0);
});
await check('dược sĩ từ chối → trả lượt', async () => {
  const before = await balance(FAM);
  const r = await bookApi('reject', PH1, { id: bookingId, reason: 'Bận' });
  assert.equal(r.code, 0, JSON.stringify(r));
  assert.equal(await balance(FAM), before + 1);
});
await check('xác nhận rồi vào phiên → phiên có call_source GROUP_QUOTA, DEDUCT mang session_id', async () => {
  const s = (await slots(PH2))[0];
  const r = await book(FAM, PH2, s);
  const id = r.data.booking.id;
  assert.equal((await bookApi('accept', PH2, { id })).code, 0);
  await pg(`update consultation_bookings set starts_at = now() - interval '1 minute', ends_at = now() + interval '29 minutes' where id = $1`, [id]);
  const j = await bookApi('join', FAM, { id });
  assert.equal(j.code, 0, JSON.stringify(j));
  const sess = await pg1(`select call_source, call_minutes from consultation_sessions where id = $1`, [j.data.sessionId]);
  assert.deepEqual([sess.call_source, sess.call_minutes], ['GROUP_QUOTA', 5]);
  const d = await pg1(`select session_id from call_quota_ledger where booking_id = $1 and entry_type = 'DEDUCT'`, [id]);
  assert.equal(d.session_id, j.data.sessionId);
});
await check('phiên từ lịch hẹn không bị đóng vì rảnh trước giờ hẹn + 2 phút', async () => {
  const r = await pg1(`select public.claim_plan_call_timeouts(now()) as r`);
  assert.equal(r.r.endedSessions.length, 0);
});
const freeMin = (await pg1(`select max_call_minutes m from subscription_packages where code = 'FREE'`)).m;
const triBal = async () => Number((await pg1(`select coalesce(sum(remaining), 0) n from private.quota_pots($1, 'TRIAL', now())`, [TRI])).n);
await check('vào phiên 4 phút trước giờ hẹn: giữ mở tới ends_at - 2 phút, rồi đóng và trả lượt (<60 giây); lượt thử dùng phút của FREE', async () => {
  const t0 = await triBal();
  assert.ok(t0 > 0, 'trial granted ' + t0);
  const r = await book(TRI, PH1, (await slots(PH1))[1]);
  assert.equal(r.code, 0, JSON.stringify(r));
  assert.equal(r.data.quota.source, 'TRIAL');
  assert.equal(await triBal(), t0 - 1);
  const id = r.data.booking.id;
  assert.equal((await bookApi('accept', PH1, { id })).code, 0);
  await pg(`update consultation_bookings set starts_at = now() + interval '4 minutes', ends_at = now() + interval '34 minutes' where id = $1`, [id]);
  const j = await bookApi('join', TRI, { id });
  assert.equal(j.code, 0, JSON.stringify(j));
  const s = await pg1(`select call_source, call_minutes from consultation_sessions where id = $1`, [j.data.sessionId]);
  assert.deepEqual([s.call_source, s.call_minutes], ['TRIAL', freeMin]);
  const c1 = await pg1(`select public.claim_plan_call_timeouts(now() + interval '3 minutes') as r`);
  assert.equal(c1.r.endedSessions.length, 0);
  const c2 = await pg1(`select public.claim_plan_call_timeouts(now() + interval '33 minutes') as r`);
  assert.equal(c2.r.endedSessions.some(x => x.sessionId === j.data.sessionId), false, 'ends_at - 5 phút + 5 phút rảnh = ends_at (115; trước đó 2 + 2)');
  const c3 = await pg1(`select public.claim_plan_call_timeouts(now() + interval '35 minutes') as r`);
  assert.equal(c3.r.endedSessions.some(x => x.sessionId === j.data.sessionId), true);
  assert.equal(await triBal(), t0, 'dưới 60 giây → trả lượt');
});
await check('lịch hết hạn (sweep EXPIRED) → trả lượt', async () => {
  const before = await balance(FAM);
  const r = await book(FAM, PH2, (await slots(PH2))[2]);
  assert.equal(r.code, 0, JSON.stringify(r));
  assert.equal(await balance(FAM), before - 1);
  await pg(`update consultation_bookings set expires_at = now() - interval '1 second' where id = $1`, [r.data.booking.id]);
  const sw = await bookApi('sweep', null);
  assert.equal(sw.code, 0, JSON.stringify(sw));
  assert.equal(await balance(FAM), before);
  const ret = await pg(`select reason from call_quota_ledger where booking_id = $1 and entry_type = 'RETURN'`, [r.data.booking.id]);
  assert.deepEqual(ret.map(x => x.reason), ['BOOKING_EXPIRED']);
});
await check('đã xác nhận nhưng không ai vào: quá ends_at → trả lượt đúng một lần', async () => {
  const before = await balance(FAM);
  const r = await book(FAM, PH2, (await slots(PH2))[3]);
  const id = r.data.booking.id;
  assert.equal((await bookApi('accept', PH2, { id })).code, 0);
  assert.equal(await balance(FAM), before - 1);
  await pg(`update consultation_bookings set starts_at = now() - interval '40 minutes', ends_at = now() - interval '10 minutes' where id = $1`, [id]);
  const c1 = await pg1(`select public.claim_plan_call_timeouts(now()) as r`);
  assert.equal(c1.r.noShowReturns, 1);
  assert.equal(await balance(FAM), before);
  const c2 = await pg1(`select public.claim_plan_call_timeouts(now()) as r`);
  assert.equal(c2.r.noShowReturns, 0);
  assert.equal(await balance(FAM), before);
});
await check('pharmacist_applications.proposed_fee_vnd mặc định 50.000', async () => {
  const d = await pg1(`select column_default from information_schema.columns
    where table_name = 'pharmacist_applications' and column_name = 'proposed_fee_vnd'`);
  assert.match(d?.column_default ?? '', /50000/);
});
await check('resubmit_pharmacist_application() không tham số: giá đề xuất lấy mặc định, về PENDING', async () => {
  const RS = await seedPharmacist({ name: 'DS bổ sung', app: 'CHANGES_REQUESTED' });
  const a = await pg1(`select proposed_fee_vnd from pharmacist_applications where user_id = $1`, [RS]);
  assert.equal(a.proposed_fee_vnd, 50000);
  const r = await asUser(RS, `select public.resubmit_pharmacist_application() as r`);
  assert.equal(r[0].r, 'PENDING');
  const b = await pg1(`select status, proposed_fee_vnd from pharmacist_applications where user_id = $1`, [RS]);
  assert.deepEqual([b.status, b.proposed_fee_vnd], ['PENDING', 50000]);
});

done();
