// Kiểm 117 trên PGlite: nền chung (harness.mjs, đã có 073: member_active/can_access_patient) + 117 HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test117.mjs
import { db, mig, svc, asUser, pg, pg1, section, check, seedUser, done } from './harness.mjs';
import assert from 'node:assert/strict';

// Cột/bảng live mà nền chung không dựng: taken_at, 089 notification_preferences + push_allowed.
await db.exec(`
  alter table public.medication_logs add column if not exists taken_at timestamptz;
  grant select, insert, update on public.medication_logs to authenticated;
  create table if not exists public.notification_preferences (user_id uuid primary key,
    medication_reminders boolean not null default true, consultation_messages boolean not null default true,
    promotions boolean not null default true);
  create or replace function public.push_allowed(p_user uuid, p_pref text) returns boolean language sql stable
    security definer set search_path = '' as $$
    select coalesce((select case p_pref when 'medication_reminders' then p.medication_reminders end
                       from public.notification_preferences p where p.user_id = p_user), true) $$;
`);

// Một liều TAKEN có sẵn trước 117: không được báo lần đầu chạy.
const host = await seedUser('Chủ nhóm', 'PATIENT', 'tok-host');
const member = await seedUser('Mẹ');
const cg2 = await seedUser('Anh hai');
for (const cg of [host, cg2]) {
  await pg(`insert into family_relationships (caregiver_id, patient_id, relationship) values ($1, $2, 'Mẹ')`, [cg, member]);
}
const plan = await pg1(`insert into medication_plans (patient_id, status, custom_medicine_name, dosage)
  values ($1, 'ACTIVE', 'Warfarin', '1 viên') returning id`, [member]);
const sched = await pg1(`insert into medication_schedules (plan_id) values ($1) returning id`, [plan.id]);
const oldLog = await pg1(`insert into medication_logs (schedule_id, status, scheduled_date, scheduled_time, taken_at)
  values ($1, 'TAKEN', current_date, '07:00', now() - interval '1 hour') returning id`, [sched.id]);

for (const run of [1, 2]) await db.exec(mig('117_dose_taken_notifications.sql'));
console.log('117 chạy hai lần: ok');

const claim = () => svc(`select coalesce(json_agg(c order by c.caregiver_id), '[]') as r from public.claim_dose_taken_alerts() c`)
  .then(x => x.r);
const dose = async (time) => (await pg1(`insert into medication_logs (schedule_id, status, scheduled_date, scheduled_time)
  values ($1, 'PENDING', current_date, $2) returning id`, [sched.id, time])).id;
const take = (uid, id) => asUser(uid, `update medication_logs set status = 'TAKEN', taken_at = now() where id = $1`, [id]);

section('lần chạy đầu');
await check('liều TAKEN có sẵn đã đánh dấu, không gửi lịch sử', async () => {
  assert.ok((await pg1(`select taken_notified_at from medication_logs where id = $1`, [oldLog.id])).taken_notified_at);
  assert.deepEqual(await claim(), []);
});

section('thành viên tự bấm "Đã uống"');
const d1 = await dose('08:00');
await take(member, d1);
await check('trigger ghi người bấm', async () =>
  assert.equal((await pg1(`select taken_by from medication_logs where id = $1`, [d1])).taken_by, member));
let rows;
await check('cả hai người chăm sóc nhận, kèm tên, thuốc, liều, giờ', async () => {
  rows = await claim();
  assert.deepEqual(rows.map(r => r.caregiver_id).sort(), [host, cg2].sort());
  const r = rows.find(x => x.caregiver_id === host);
  assert.deepEqual([r.patient_name, r.medicine, r.dosage, r.caregiver_fcm, r.push, r.log_id],
    ['Mẹ', 'Warfarin', '1 viên', 'tok-host', true, d1]);
  assert.match(r.taken_hhmm, /^\d\d:\d\d$/);
});
await check('mỗi liều một lần', async () => assert.deepEqual(await claim(), []));
await check('bỏ đánh dấu rồi đánh dấu lại không gửi nữa', async () => {
  await asUser(member, `update medication_logs set status = 'PENDING', taken_at = null where id = $1`, [d1]);
  await take(member, d1);
  assert.deepEqual(await claim(), []);
});

section('người chăm sóc bấm hộ');
const d2 = await dose('12:00');
await take(host, d2);
await check('người bấm không nhận thông báo của chính mình', async () =>
  assert.deepEqual((await claim()).map(r => r.caregiver_id), [cg2]));

section('tuỳ chọn và thành viên');
await pg(`insert into notification_preferences (user_id, medication_reminders) values ($1, false)`, [cg2]);
const d3 = await dose('18:00');
await take(member, d3);
await check('tắt "Nhắc uống thuốc": vẫn trả dòng (hộp thư) nhưng push = false', async () => {
  const r = (await claim()).find(x => x.caregiver_id === cg2);
  assert.equal(r.push, false);
});
await check('người dùng đã xoá không nhận', async () => {
  await pg(`update users set deleted_at = now() where id = $1`, [cg2]);
  const d4 = await dose('20:00');
  await take(member, d4);
  assert.deepEqual((await claim()).map(r => r.caregiver_id), [host]);
});
await check('liều offline đồng bộ muộn (taken_at hôm qua) vẫn gửi; quá 2 ngày thì không', async () => {
  const late = await dose('21:00');
  await asUser(member, `update medication_logs set status = 'TAKEN', taken_at = now() - interval '1 day' where id = $1`, [late]);
  const ancient = await dose('22:00');
  await asUser(member, `update medication_logs set status = 'TAKEN', taken_at = now() - interval '3 days' where id = $1`, [ancient]);
  assert.deepEqual((await claim()).map(r => r.log_id), [late]);
});

section('cột của máy chủ: client không ghi được (rà soát bảo mật)');
await check('client đặt lại taken_notified_at = null thì không gửi lại', async () => {
  const d = await dose('05:00');
  await take(member, d);
  await claim();
  await asUser(member, `update medication_logs set taken_notified_at = null where id = $1`, [d]);
  assert.ok((await pg1(`select taken_notified_at from medication_logs where id = $1`, [d])).taken_notified_at);
  assert.deepEqual(await claim(), []);
});
await check('client ghi taken_by là id người chăm sóc: bị bỏ qua', async () => {
  const d = await dose('05:30');
  await asUser(member, `update medication_logs set status = 'TAKEN', taken_at = now(), taken_by = $2 where id = $1`, [d, host]);
  assert.equal((await pg1(`select taken_by from medication_logs where id = $1`, [d])).taken_by, member);
  await asUser(member, `update medication_logs set taken_by = $2 where id = $1`, [d, host]);
  assert.equal((await pg1(`select taken_by from medication_logs where id = $1`, [d])).taken_by, member);
  assert.deepEqual((await claim()).map(r => r.caregiver_id), [host]);
});
await check('client chèn dòng TAKEN kèm taken_notified_at để chặn thông báo: bị bỏ qua', async () => {
  const r = await asUser(member, `insert into medication_logs (schedule_id, status, scheduled_date, scheduled_time, taken_at,
    taken_notified_at, taken_by) values ($1, 'TAKEN', current_date, '04:00', now(), now(), $2) returning taken_by, taken_notified_at`,
    [sched.id, host]);
  assert.deepEqual([r[0].taken_by, r[0].taken_notified_at], [member, null]);
  assert.deepEqual((await claim()).map(x => x.caregiver_id), [host]);
});

section('quyền');
await check('authenticated không gọi được claim', async () =>
  assert.rejects(asUser(member, `select * from public.claim_dose_taken_alerts()`), /permission denied/));
await db.exec('rollback;').catch(() => {});

done();
