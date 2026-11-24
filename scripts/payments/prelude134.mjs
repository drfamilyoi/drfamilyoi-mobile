// Chuỗi migration tới 134 (như test131_134.mjs, không seed). test135/test136 import file này.
import { db, mig } from './harness.mjs';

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
for (const migration of [
  '131_pharmacist_pharmacies.sql',
  '132_pharmacist_consultation_prices.sql',
  '133_quoted_consultation_routing.sql',
  '134_retire_shared_price_and_fee_requests.sql',
]) {
  try { await db.exec(mig(migration)); }
  catch (error) { console.error(migration, error.message); process.exit(1); }
}

// Dược sĩ đã duyệt, đã xong cài đặt giá (132 của Huy). Bỏ qua kiểm khai báo nhà thuốc (131) lúc seed.
import { pg, seedPharmacist } from './harness.mjs';
export async function seedReadyPharmacist(opts, fee = 50000) {
  await pg('alter table pharmacist_applications disable trigger user');
  try {
    const id = await seedPharmacist(opts);
    await pg(`update pharmacist_profiles set consultation_fee_vnd = $2, consultation_setup_completed_at = now()
               where user_id = $1`, [id, fee]);
    return id;
  } finally {
    await pg('alter table pharmacist_applications enable trigger user');
  }
}
