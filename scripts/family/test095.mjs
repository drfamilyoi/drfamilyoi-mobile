// DFOI-342: real 095 on isolated in-memory PostgreSQL, never shared Supabase.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node test073.mjs
// Bảng nền đúng dạng hosted (users, family_*, consultation_bookings của 068 rút gọn), rồi chạy
// nguyên 060, 067 và 073 (hai lần: chạy lại được).
import { PGlite } from '../../build/attention-sql/node_modules/@electric-sql/pglite/dist/index.js';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const mig = f => readFileSync(new URL(`../../migrations/${f}`, import.meta.url), 'utf8');
const db = await PGlite.create();
const id = n => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`;
const H0 = id(1), M0 = id(2), H = id(10), M = [11, 12, 13, 14, 15, 16].map(id), X = id(20),
      U = id(30), V = id(31), PH = id(40);

await db.exec(`
  create role anon; create role authenticated; create role service_role bypassrls;
  create function public.uuid_generate_v4() returns uuid language sql as $$ select gen_random_uuid() $$;
  create schema auth;
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  create schema private;
  grant usage on schema auth, public to anon, authenticated, service_role;
  grant usage on schema private to authenticated; -- như live: service_role không có usage trên private
  grant execute on function auth.uid() to anon, authenticated, service_role;
  create table public.users (id uuid primary key, email varchar not null unique, full_name varchar not null,
    role varchar default 'PATIENT', fcm_token varchar, avatar_url varchar, deleted_at timestamptz);
  create table public.consultation_sessions (id uuid primary key default uuid_generate_v4(),
    patient_id uuid references public.users(id), pharmacist_id uuid references public.users(id),
    status varchar default 'PENDING', created_at timestamptz default now());
  create table public.payments (id uuid primary key default uuid_generate_v4(),
    patient_id uuid references public.users(id), session_id uuid references public.consultation_sessions(id),
    amount numeric not null, currency varchar default 'VND', payment_method varchar, transaction_id varchar,
    status varchar default 'PENDING', created_at timestamptz default now(), paid_at timestamptz);
  create table public.family_relationships (id uuid primary key default uuid_generate_v4(),
    caregiver_id uuid references public.users(id), patient_id uuid references public.users(id),
    relationship varchar, can_edit boolean default false, created_at timestamptz default now(),
    leave_requested boolean default false);
  create table public.family_invites (id uuid primary key default uuid_generate_v4(),
    caregiver_id uuid not null references public.users(id), token varchar not null unique,
    status varchar default 'pending', expires_at timestamptz not null, created_at timestamptz default now(),
    invitee_id uuid references public.users(id));
  create table public.consultation_bookings (id uuid primary key default gen_random_uuid(),
    patient_id uuid not null references public.users(id), pharmacist_id uuid not null references public.users(id),
    starts_at timestamptz not null, ends_at timestamptz not null, expires_at timestamptz not null,
    status text not null default 'REQUESTED', reject_reason text, decided_at timestamptz,
    check (status in ('REQUESTED','CONFIRMED','REJECTED','EXPIRED','CANCELLED')));
  create table public.commercial_drugs (id uuid primary key default gen_random_uuid(), ten_thuoc text);
  create table public.medication_plans (id uuid primary key default gen_random_uuid(), patient_id uuid,
    status text, custom_medicine_name text, commercial_drug_id uuid, dosage text);
  create table public.medication_schedules (id uuid primary key default gen_random_uuid(), plan_id uuid);
  create table public.medication_logs (id uuid primary key default gen_random_uuid(), schedule_id uuid,
    status text, scheduled_date date, scheduled_time time, alerted_at timestamptz);
  alter table public.family_relationships enable row level security;
  alter table public.family_invites enable row level security;
  alter table public.consultation_bookings enable row level security;
  -- Như live (042): policy "groups member read" của 073 đọc family_relationships dưới RLS.
  create policy "family read own side" on public.family_relationships for select to authenticated
    using (auth.uid() = caregiver_id or auth.uid() = patient_id);
  insert into public.users (id, email, full_name, fcm_token) values
    ('${H0}', 'h0@x', 'Chủ cũ', null), ('${M0}', 'm0@x', 'Thành viên cũ', null),
    ('${H}', 'h@x', 'Chủ nhóm', 'tok-h'), ('${X}', 'x@x', 'Người lạ', null),
    ('${U}', 'u@x', 'U', 'tok-u'), ('${V}', 'v@x', 'V', 'tok-v'), ('${PH}', 'ph@x', 'DS Mai', 'tok-ph');
  insert into public.users (id, email, full_name, fcm_token)
    select m, 'm' || i || '@x', 'Thành viên ' || i, 'tok-m' || i
      from unnest(array['${M.join("','")}']::uuid[]) with ordinality as t(m, i);
  -- Có từ trước 073: phải được gắn vào một nhóm khi chạy migration.
  insert into public.family_relationships (caregiver_id, patient_id, relationship, created_at)
    values ('${H0}', '${M0}', 'Con', now() - interval '30 days');
`);
const grantDefaults = () => db.exec(`
  grant all on all tables in schema public to anon, authenticated, service_role;
  grant all on all sequences in schema public to anon, authenticated, service_role;`);
await grantDefaults();
for (const f of ['042_family_security.sql','043_family_edit_and_email_invites.sql','045_family_invites_lockdown.sql']) await db.exec(mig(f));
await db.exec(mig('060_subscriptions_payments.sql'));
await db.exec(mig('067_consultation_eligibility.sql'));
await db.exec(mig('073_subscription_downgrade.sql'));
await db.exec(`
 create table auth.users(id uuid primary key);
 create table public.notifications(id uuid primary key default gen_random_uuid(),user_id uuid,type text,data jsonb);
 alter table public.notifications enable row level security;
 create policy own on public.notifications for select to authenticated using(user_id=auth.uid());
 grant select on public.notifications to authenticated;
 create function public.record_notification(p_user uuid,p_type text,p_title text,p_body text,p_data jsonb,p_token text)
 returns uuid language plpgsql as $$ declare v uuid; begin
 insert into public.notifications(user_id,type,data) values(p_user,p_type,p_data) returning id into v; return v; end $$;
 create function private.guard_family_relationship_update() returns trigger language plpgsql as $$ begin return new; end $$;
 create trigger guard_family_relationship_update before update on public.family_relationships for each row execute function private.guard_family_relationship_update();
`);
await db.exec('grant all on all tables in schema public to service_role');
await db.exec(mig('080_group_missed_dose_minutes.sql'));
const migration = mig('095_single_family_group.sql');
await db.exec(migration);
await db.exec(migration); // rerunnable on a consistent installed state
let passed = 0;
const check = (name, actual, expected) => { assert.deepEqual(actual,expected,name); passed++; console.log('PASS',name); };
const q = async sql => (await db.query(sql)).rows;
async function as(uid,sql,role='authenticated') {
 await db.exec(`begin; set local role ${role}; select set_config('request.jwt.claim.sub','${uid ?? ''}',true);`);
 try { const result=await q(sql); await db.exec('commit'); return result; }
 catch(e) { await db.exec('rollback'); throw e; }
}
async function fails(name,uid,sql,pattern,role='authenticated') {
 await assert.rejects(as(uid,sql,role),{message:pattern}); passed++; console.log('PASS',name);
}
const create = async uid => (await as(uid,`select create_family_group('Test group') id`))[0].id;
const invite = async (uid,g,token,recipient=null,expiry="now()+interval '1 day'") => {
 await db.exec(`insert into family_invites(caregiver_id,group_id,token,invitee_id,expires_at) values('${uid}','${g}','${token}',${recipient ? "'"+recipient+"'" : 'null'},${expiry})`);
};
const accept = (uid,token) => as(uid,`select accept_family_invite('${token}','Con')`);
const g=await create(H);
check('host included in server DTO',(await as(H,'select my_family_context() x'))[0].x.member_count,1);
await fails('second create host',H,"select create_family_group('Other')",/ALREADY_IN_GROUP/);
await invite(H,g,'QR');
await accept(M[0],'QR');
await fails('member cannot host',M[0],"select create_family_group('Other')",/ALREADY_IN_GROUP/);
const gx=await create(X);
await invite(X,gx,'OTHER');
await fails('cross-role host join',H,"select accept_family_invite('OTHER','Con')",/ALREADY_IN_GROUP/);
await fails('member cannot join other',M[0],"select accept_family_invite('OTHER','Con')",/ALREADY_IN_GROUP/);
await fails('legacy helper member bypass',M[0],`select private.default_group('${M[0]}')`,/ALREADY_IN_GROUP/,'postgres');
await fails('service direct host bypass',null,`insert into family_groups(host_id,name) values('${M[0]}','Other')`,/ALREADY_IN_GROUP/,'service_role');
await fails('direct relationship duplicate',null,`insert into family_relationships(caregiver_id,patient_id,group_id) values('${X}','${M[0]}','${gx}')`,/ALREADY_IN_GROUP/,'service_role');
await fails('patient cannot forge relationship',M[1],`insert into family_relationships(caregiver_id,patient_id,group_id) values('${H}','${M[1]}','${g}')`,/permission denied/);
await fails('host transfer even service',null,`update family_groups set host_id='${U}' where id='${g}'`,/HOST_TRANSFER_FORBIDDEN/,'service_role');
await fails('group identity update even service',null,`update family_relationships set group_id='${gx}' where patient_id='${M[0]}'`,/MEMBERSHIP_IDENTITY_IMMUTABLE/,'service_role');
await fails('nonhost email invite',M[0],`select invite_family_member_by_email('u@x','${g}')`,/INVALID_GROUP/);
await fails('nonhost disband',M[0],`select disband_family_group('${g}')`,/INVALID_GROUP/);
await fails('legacy zero arg disband denied',H,'select disband_family_group()',/permission denied/);
await invite(H,g,'EMAIL',M[1]);
await fails('wrong recipient',M[2],"select accept_family_invite('EMAIL','Con')",/INVITE_INVALID/);
check('wrong recipient did not consume',(await q("select status from family_invites where token='EMAIL'"))[0].status,'pending');
await accept(M[1],'EMAIL');
check('email is one use',(await q("select status from family_invites where token='EMAIL'"))[0].status,'accepted');
await fails('email replay',M[1],"select accept_family_invite('EMAIL','Con')",/INVITE_INVALID/);
await accept(M[2],'QR'); await accept(M[3],'QR');
check('five total',(await as(H,'select my_family_context() x'))[0].x.member_count,5);
await invite(H,g,'PENDING1',M[4]); await invite(H,g,'PENDING2',M[5]);
check('pending never reserves seats',(await as(H,'select my_family_context() x'))[0].x.member_count,5);
await accept(M[4],'PENDING1');
await fails('last seat loser',M[5],"select accept_family_invite('PENDING2','Con')",/GROUP_FULL/);
check('failed acceptance preserves invitation',(await q("select status from family_invites where token='PENDING2'"))[0].status,'pending');
await fails('full email invitation',H,`select invite_family_member_by_email('u@x','${g}')`,/GROUP_FULL/);
await fails('full direct QR insert',H,`insert into family_invites(caregiver_id,group_id,token,expires_at) values('${H}','${g}','FULL',now()+interval '1 day')`,/GROUP_FULL/);
await fails('service full direct insert',null,`insert into family_relationships(caregiver_id,patient_id,group_id) values('${H}','${U}','${g}')`,/GROUP_FULL/,'service_role');
await fails('QR joined retry',M[0],"select accept_family_invite('QR','Con')",/ALREADY_IN_GROUP/);
check('all plans six',(await q('select distinct group_capacity,max_group_members from subscription_packages')),[{group_capacity:6,max_group_members:6}]);
check('no freezing',(await q(`select private.group_frozen('${g}') frozen`))[0].frozen,false);
await db.exec(`alter table medication_plans enable row level security;
create policy family_read on medication_plans for select to authenticated using(private.can_access_patient(patient_id));
insert into medication_plans(id,patient_id,status,custom_medicine_name,dosage) values('${id(601)}','${M[0]}','ACTIVE','Synthetic drug','1');
insert into medication_schedules(id,plan_id) values('${id(602)}','${id(601)}');
insert into medication_logs(id,schedule_id,status,scheduled_date,scheduled_time) values('${id(603)}','${id(602)}','PENDING',(now() at time zone 'Asia/Ho_Chi_Minh')::date,((now() at time zone 'Asia/Ho_Chi_Minh')-interval '40 minutes')::time)`);
check('live caregiver medication RLS before leave',(await as(H,`select count(*)::int n from medication_plans where patient_id='${M[0]}'`))[0].n,1);
check('current missed-dose recipient',(await as(null,`select family_alert_target('${H}','${M[0]}','${id(603)}') token`,'service_role'))[0].token,'tok-h');
check('claim targets active caregiver',(await as(null,'select * from claim_missed_dose_alerts()','service_role')).length,1);
check('caregiver permission before departure',(await as(H,`select private.can_access_patient('${M[0]}') yes`))[0].yes,true);
await db.exec(`insert into notifications(user_id,type,data) values('${H}','MISSED_DOSE','{"patientId":"${M[0]}"}')`);
await as(M[0],`update family_relationships set leave_requested=true where patient_id='${M[0]}'`);
check('legacy request immediately leaves',(await q(`select count(*)::int n from family_relationships where patient_id='${M[0]}'`))[0].n,0);
check('DB health access revoked',(await as(H,`select private.can_access_patient('${M[0]}') yes`))[0].yes,false);
check('inbox stale clinical content revoked',(await as(H,"select count(*)::int n from notifications where type='MISSED_DOSE'"))[0].n,0);
check('departure notice',(await q("select count(*)::int n from notifications where type='FAMILY_MEMBER_LEFT'"))[0].n,1);
check('departed medication RLS denied',(await as(H,`select count(*)::int n from medication_plans where patient_id='${M[0]}'`))[0].n,0);
check('own medication retained',(await as(M[0],`select count(*)::int n from medication_plans where patient_id='${M[0]}'`))[0].n,1);
check('claimed notification recipient revoked',(await as(null,`select family_alert_target('${H}','${M[0]}','${id(603)}') token`,'service_role'))[0].token,null);
await db.exec(`update medication_logs set status='PENDING',alerted_at=null where id='${id(603)}'`);
check('new missed-dose claim excludes departed caregiver',(await as(null,'select * from claim_missed_dose_alerts()','service_role')).length,0);
check('seat freed',(await as(H,'select my_family_context() x'))[0].x.member_count,5);
await accept(M[5],'PENDING2');
await db.exec(`insert into payments(id,patient_id,amount,status) values('${id(500)}','${H}',100000,'PAID');
insert into subscriptions(user_id,package,starts_at,ends_at,payment_id) values('${H}','FAMILY',now(),now()+interval '1 month','${id(500)}')`);
const financialBefore=await q('select to_jsonb(s) data from subscriptions s union all select to_jsonb(p) from payments p');
const before=await q('select id,email,full_name from users order by id');
await as(H,`select disband_family_group('${g}')`);
check('all users unchanged',await q('select id,email,full_name from users order by id'),before);
check('exact group only',(await q(`select count(*)::int n from family_groups where id='${gx}'`))[0].n,1);
check('members freed',(await as(M[1],'select my_family_context() x'))[0].x,null);
await fails('disband token invalid',M[1],"select accept_family_invite('QR','Con')",/INVITE_INVALID/);
await create(H); // host can recreate without subscription/quota mutations
check('host recreated',(await as(H,'select my_family_context() x'))[0].x.member_count,1);
check('paid subscription and negotiated financial facts unchanged',await q('select to_jsonb(s) data from subscriptions s union all select to_jsonb(p) from payments p'),financialBefore);
await invite(X,gx,'REVOKED');
await as(X,"update family_invites set status='revoked' where token='REVOKED'");
await fails('revoked QR',M[0],"select accept_family_invite('REVOKED','Con')",/INVITE_INVALID/);
await fails('cannot resurrect invite',null,"update family_invites set status='pending' where token='REVOKED'",/INVITE_IMMUTABLE/,'service_role');
await invite(X,gx,'EXPIRED');
// Advance expiry only in isolated fixture by deleting/reinserting before guard; no hosted operations.
await db.exec(`delete from family_invites where token='EXPIRED'; alter table family_invites disable trigger z342_invite_capacity; insert into family_invites(caregiver_id,group_id,token,expires_at) values('${X}','${gx}','EXPIRED',now()-interval '1 second'); alter table family_invites enable trigger z342_invite_capacity;`);
await fails('expired token',M[0],"select accept_family_invite('EXPIRED','Con')",/INVITE_INVALID/);
await fails('malformed token',M[0],"select accept_family_invite('??','Con')",/INVITE_INVALID/);
await fails('anonymous create',null,"select create_family_group('x')",/permission denied/,'anon');
await assert.rejects(db.exec("begin isolation level repeatable read; insert into family_groups(host_id,name) values('"+M[0]+"','x')"),/FAMILY_REQUIRES_READ_COMMITTED/); await db.exec('rollback'); passed++;
console.log(`${passed+1} isolated PostgreSQL assertions passed. Multi-connection races require manual PostgreSQL sessions; PGlite is single-session.`);
const verification = await db.exec(readFileSync(new URL('./dfoi342_verify.sql',import.meta.url),'utf8'));
check('post-install verifier reports no violations',verification.flatMap(x=>x.rows).filter(x=>'violations' in x).every(x=>Number(x.violations)===0),true);
await db.close();
