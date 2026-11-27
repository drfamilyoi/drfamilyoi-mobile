// Isolated PGlite tests. Run from scripts/payments with PGlite installed.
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

await db.exec(mig('128_free_no_trial_call.sql'));
await db.exec(mig('130_paid_quick_match.sql'));
await db.exec(mig('093_ranked_directory.sql'));
await db.exec(mig('079_customer_pharmacist_profile.sql'));
await db.exec(`
  alter table pharmacist_profiles add column consultation_fee_vnd integer not null default 50000;
  create function public.request_fee_change(integer,text) returns jsonb language sql as $$ select null::jsonb $$;
  create table user_devices (user_id uuid not null, fcm_token text not null);
`);
const existing = await seedPharmacist({name: 'Existing', onDuty: true});
const unpriced = await seedPharmacist({name: 'Existing without a valid price', onDuty: true});
await pg('update pharmacist_profiles set consultation_fee_vnd=60000 where user_id=$1', [unpriced]);
await pg("update pharmacist_profiles set workplace='Same Pharmacy' where user_id=$1", [existing]);
for (const migration of [
  '131_pharmacist_pharmacies.sql',
  '132_pharmacist_consultation_prices.sql',
  '133_quoted_consultation_routing.sql',
  '134_retire_shared_price_and_fee_requests.sql',
  '137_plan_chat_counts.sql',
]) {
  try { await db.exec(mig(migration)); }
  catch (error) { console.error(migration, error.message); process.exit(1); }
}
const patient = await seedUser('Customer');
const price = async (user, fee, setup = false) =>
  (await asUser(user, 'select public.self_set_consultation_fee($1,$2) as r', [fee, setup]))[0].r;
const quote = async (actor, target = null) =>
  (await svc('select public.consultation_price_quote($1,$2) as r', [actor, target])).r;
let fresh;
await check('existing pharmacy backfill keeps identity and previous effective price', async () => {
  assert.equal((await pg1('select name from pharmacies where pharmacist_id=$1', [existing])).name, 'Same Pharmacy');
  assert.equal((await quote(patient, existing)).data.feeVnd, 50000);
  assert.equal((await asUser(patient, 'select * from pharmacies')).length, 0);
  await fails(asUser(existing, "update pharmacies set name='Changed'"), 'permission denied');
});
await check('new application requires a pharmacy and on-duty profile remains hidden until setup', async () => {
  fresh = await seedUser('New Pharmacist', 'PHARMACIST');
  await fails(pg('insert into pharmacist_applications(user_id) values($1)', [fresh]), 'pharmacy declaration');
  await pg("insert into storage.objects(bucket_id,name) values('pharmacist-docs',$1)", [fresh + '/pharmacy-logo-1.png']);
  const app = await pg1(`insert into pharmacist_applications
    (user_id,status,pharmacy_name,pharmacy_address,pharmacy_phone,pharmacy_gpp_number,pharmacy_logo_path)
    values($1::uuid,'APPROVED','Same Pharmacy','Test Address','0900000000','GPP-TEST',($1::uuid)::text || '/pharmacy-logo-1.png')
    returning id`, [fresh]);
  await pg(`insert into pharmacist_profiles(user_id,application_id,licence_number,on_duty)
    values($1,$2,'TEST-NEW',true)`, [fresh,app.id]);
  assert.equal((await pg1("select count(*)::int n from pharmacies where name='Same Pharmacy'")).n, 2);
  assert.equal((await quote(patient, fresh)).code, 4004);
  const directory = (await svc("select public.consultation_ranked_directory_api('ranked_directory',$1,'{}') as r",
    [patient])).r;
  assert.equal(directory.data.items.some((x) => x.id === fresh), false);
  const direct = (await svc("select public.consultation_request_api('create',$1,jsonb_build_object('pharmacistId',$2::uuid,'topic','Test')) as r",
    [patient,fresh])).r;
  assert.equal(direct.code, 4004);
  await fails(price(fresh, 0), 'complete pharmacist setup');
  await fails(price(patient, 0), 'approved pharmacist');
  await fails(price(fresh, 1500, true), 'invalid consultation fee');
  assert.equal((await price(fresh, 0, true)).feeVnd, 0);
  assert.equal((await quote(patient)).data.pharmacistId, fresh);
});
await check('existing on-duty account without a valid price stays on duty during setup', async () => {
  const before = await pg1('select on_duty, consultation_fee_vnd from pharmacist_profiles where user_id=$1', [unpriced]);
  assert.equal(before.on_duty, true);
  assert.equal(before.consultation_fee_vnd, null);
  assert.equal((await quote(patient, unpriced)).code, 4004);
  await price(unpriced, 20000, true);
  const after = await pg1('select on_duty from pharmacist_profiles where user_id=$1', [unpriced]);
  assert.equal(after.on_duty, true);
  assert.equal((await quote(patient, unpriced)).data.feeVnd, 20000);
});
await check('0 price bypasses checkout and enables a free voice-only session', async () => {
  const q = (await quote(patient, fresh)).data;
  const p = (await svc(`select public.create_quoted_consultation_payment($1,$2,$3,'Test',null,null,'VNPAY') as r`,
    [patient,fresh,q.priceVersion])).r;
  assert.equal(p.code, 4205);
  const request = (await svc(`select public.quoted_plan_call_create($1,$2,$3,true,'Test',null,null) as r`,
    [patient,fresh,q.priceVersion])).r;
  assert.equal(request.free, true);
  const accepted = (await svc('select public.plan_call_accept($1,$2) as r', [fresh,request.id])).r;
  assert.equal(accepted.accepted, true);
  await fails(svc("select public.call_start($1,$2,'VIDEO')", [patient,accepted.sessionId]), 'video requires');
  const call = await svc("select public.call_start($1,$2,'VOICE') as r", [patient,accepted.sessionId]);
  assert.equal(call.r.type, 'VOICE');
  assert.equal((await pg1('select count(*)::int n from call_quota_ledger where session_id=$1', [accepted.sessionId])).n, 0);
});
await check('stale quote cannot create payment and opened payment keeps amount', async () => {
  const buyer = await seedUser('Checkout');
  const old = (await quote(buyer, existing)).data;
  await price(existing, 30000);
  const checkout = async (version) => (await svc(`select public.create_quoted_consultation_payment(
    $1,$2,$3,'Example',null,null,'VNPAY') as r`, [buyer,existing,version])).r;
  const stale = await checkout(old.priceVersion);
  assert.equal(stale.code, 4204);
  assert.equal(stale.data.feeVnd, 30000);
  const opened = await checkout(stale.data.priceVersion);
  assert.equal(opened.data.amount, 30000);
  await price(existing, 40000);
  assert.equal(Number((await pg1('select amount from payments where id=$1', [opened.data.paymentId])).amount), 30000);
});
await check('retry after fee edit reuses the same payment and cached checkout', async () => {
  const buyer = await seedUser('Checkout retry');
  const q = (await quote(buyer, existing)).data;
  const key = 'd8a43f06-b630-4e8f-9d3b-ba3eb8e71246';
  const pay = async () => (await svc(`select public.create_quoted_consultation_payment(
    $1,$2,$3,'Example',null,null,'VNPAY',null,false,$4) as r`, [buyer,existing,q.priceVersion,key])).r;
  const opened = await pay();
  await svc("select public.remember_quoted_checkout($1,'https://provider.invalid/test',null)", [opened.data.paymentId]);
  await price(existing, 35000);
  const retry = await pay();
  assert.equal(retry.data.paymentId, opened.data.paymentId);
  assert.equal(retry.data.amount, q.feeVnd);
  assert.equal(retry.data.checkout.url, 'https://provider.invalid/test');
});

async function planCustomer(name) {
  const id = await seedUser(name);
  const payment = await pg1("insert into payments(patient_id,amount,status) values($1,0,'PAID') returning id", [id]);
  await pg(`insert into subscriptions(user_id,package,starts_at,ends_at,period,payment_id)
    values($1,'FAMILY',now(),now() + interval '1 month','MONTHLY',$2)`, [id,payment.id]);
  return id;
}
async function acceptQuoted(actor, target, auto) {
  const q = (await quote(actor, target)).data;
  const request = (await svc(`select public.quoted_plan_call_create($1,$2,$3,$4,'Plan test',null,null) as r`,
    [actor,target,q.priceVersion,auto])).r;
  return (await svc('select public.plan_call_accept($1,$2) as r', [target,request.id])).r.sessionId;
}
const end = (id) => pg("update consultation_sessions set status='COMPLETED', ended_at=now() where id=$1", [id]);
const earnings = (id) => pg('select amount_vnd from pharmacist_earnings where session_id=$1', [id]);
const ledger = (id) => pg('select entry_type from call_quota_ledger where session_id=$1 order by id', [id]);

await check('plan auto voice finalizes at match and earns 30000 even without a call', async () => {
  const actor = await planCustomer('Auto voice');
  const id = await acceptQuoted(actor, existing, true);
  assert.equal((await pg1('select quota_finalized_at is not null as used from consultation_sessions where id=$1', [id])).used, true);
  await end(id);
  assert.deepEqual((await ledger(id)).map((x) => x.entry_type), ['DEDUCT']);
  assert.equal(Number((await earnings(id))[0].amount_vnd), 30000);
});
await check('plan manual consultation returns a reservation when no call is started', async () => {
  const actor = await planCustomer('Manual chat');
  const id = await acceptQuoted(actor, existing, false);
  await end(id);
  assert.deepEqual((await ledger(id)).map((x) => x.entry_type).sort(), ['DEDUCT', 'RETURN']);
  assert.deepEqual(await earnings(id), []);
});
await check('137: plan chat-only session uses the call and pays the pharmacist', async () => {
  const actor = await planCustomer('Chat only');
  const id = await acceptQuoted(actor, existing, false);
  await pg("insert into chat_messages(session_id,sender_id,content) values($1,$2,'Hello')", [id, actor]);
  await end(id);
  assert.deepEqual((await ledger(id)).map((x) => x.entry_type), ['DEDUCT']);
  assert.equal(Number((await earnings(id))[0].amount_vnd), 30000);
});
await check('137: patient answering the pharmacist call uses the call', async () => {
  const actor = await planCustomer('Answered');
  const id = await acceptQuoted(actor, existing, false);
  await pg(`insert into call_records(session_id,pharmacist_id,patient_id,type,caller_id,caller_joined_at,callee_joined_at,ended_at)
    values($1,$2,$3,'VOICE',$2,now(),now(),now())`, [id, existing, actor]);
  await end(id);
  assert.deepEqual((await ledger(id)).map((x) => x.entry_type), ['DEDUCT']);
});
await check('137: only the pharmacist wrote, so the call is still returned', async () => {
  const actor = await planCustomer('Pharmacist only');
  const id = await acceptQuoted(actor, existing, false);
  await pg("insert into chat_messages(session_id,sender_id,content) values($1,$2,'Are you there?')", [id, existing]);
  await end(id);
  assert.deepEqual((await ledger(id)).map((x) => x.entry_type).sort(), ['DEDUCT', 'RETURN']);
  assert.deepEqual(await earnings(id), []);
});
await check('paid subscriber can use video with a 0 price pharmacist and keeps all quota', async () => {
  const actor = await planCustomer('Free match with subscription');
  const id = await acceptQuoted(actor, fresh, false);
  // Close the first free fixture call to free the pharmacist for this next session.
  await pg("update call_records set ended_at=now() where pharmacist_id=$1 and ended_at is null", [fresh]);
  const video = await svc("select public.call_start($1,$2,'VIDEO') as r", [actor,id]);
  assert.equal(video.r.type, 'VIDEO');
  assert.deepEqual(await ledger(id), []);
});
await check('free booking selects a pharmacist and reserves the slot without quota', async () => {
  const actor = await seedUser('Booking customer');
  const q = (await quote(actor, fresh)).data;
  await pg(`insert into availability_periods(user_id,weekday,starts_at,ends_at)
    values($1,extract(isodow from ((now() at time zone 'Asia/Ho_Chi_Minh')::date+1))::smallint,'09:00','11:00')`, [fresh]);
  const slot = await pg1('select starts_at from dfoi_consultation.booking_free_slots($1,now()) limit 1', [fresh]);
  const booked = (await svc(`select public.plan_booking_create($1,jsonb_build_object(
    'pharmacistId',$2::uuid,'startsAt',$3::timestamptz,'topic','Test','priceVersion',$4::bigint)) as r`,
    [actor,fresh,slot.starts_at,q.priceVersion])).r;
  assert.equal(booked.code, 0);
  assert.equal(booked.data.booking.pharmacistId, fresh);
  const stored = await pg1("select consultation_mode from consultation_bookings where id=$1", [booked.data.booking.id]);
  assert.equal(stored.consultation_mode, 'FREE');
  assert.deepEqual(await pg('select id from call_quota_ledger where booking_id=$1', [booked.data.booking.id]), []);
});
await check('legacy checkout pins the cheapest pharmacist and keeps the old callback shape', async () => {
  await price(fresh, 45000);
  const actor = await seedUser('Legacy checkout');
  const opened = (await svc("select public.create_consultation_payment($1,null,'Legacy',null,null,'VNPAY') as r",
    [actor])).r;
  assert.equal(opened.data.amount, 20000);
  const payment = await pg1('select pharmacist_id from payments where id=$1', [opened.data.paymentId]);
  assert.equal(payment.pharmacist_id, unpriced);
  const settled = (await svc("select public.confirm_payment($1,$2,'test-txn') as r",
    [opened.data.reference,opened.data.amount])).r;
  assert.ok(settled.planRequestId);
  assert.equal((await pg1('select pharmacist_id from plan_call_requests where id=$1', [settled.planRequestId])).pharmacist_id, unpriced);
});
done();
