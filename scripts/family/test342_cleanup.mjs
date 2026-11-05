// Kiểm 073 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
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

const previewSql=readFileSync(new URL('./dfoi342_preview.sql',import.meta.url),'utf8');
const preview=async()=> (await db.exec(previewSql)).flatMap(x=>x.rows).find(x=>x.result)?.result;

const {spawnSync}=await import('node:child_process');
const {fileURLToPath}=await import('node:url');
function build(p) {
 const r=spawnSync('python',['-B',fileURLToPath(new URL('./dfoi342_prepare_cleanup.py',import.meta.url)),'-','--stdout'],{input:JSON.stringify(p),encoding:'utf8'});
 if(r.status!==0) throw Error(r.stderr); return r.stdout;
}
let checks=0;
function check(name,a,b){assert.deepEqual(a,b,name);checks++;console.log('PASS',name);}
const G1=id(101),G2=id(102),G3=id(103);
await db.exec(`
 insert into family_groups(id,host_id,name,created_at) values
 ('${G1}','${H}','First','2020-01-01'),('${G2}','${X}','Second','2020-01-01'),('${G3}','${H}','Extra','2020-02-01');
 insert into family_relationships(caregiver_id,patient_id,group_id,created_at) values
 ('${H}','${X}','${G1}','2020-01-01'),('${X}','${H}','${G2}','2020-01-01'),('${H}','${U}','${G3}','2020-02-01');
 insert into family_invites(caregiver_id,group_id,token,expires_at) values('${H}','${G3}','EXTRA',now()+interval '1 day');
`);
const originalBefore=await preview();
// Real over-capacity preview, not merely a synthetic output flag.
await db.exec(`insert into family_relationships(caregiver_id,patient_id,group_id) select '${H}',v,'${G1}' from unnest(array['${M.join("','")}']::uuid[]) v`);
const overActual=await preview();
assert.equal(overActual.residual_over_six[0].people,8); checks++;
assert.throws(()=>build(overActual),/over-six/); checks++;
await db.exec(`delete from family_relationships where patient_id=any(array['${M.join("','")}']::uuid[])`);
const p=await preview();
assert.deepEqual(p,originalBefore); checks++;

check('stable global preview',await preview(),p);
check('timestamp tie resolved by group UUID',p.keep_groups.includes(G1),true);
check('host already member loses later hosted group',p.remove_groups.includes(G2),true);
check('extra hosted group removed',p.remove_groups.includes(G3),true);
check('no invented membership transfer',p.keep_relationships.length,2); // original M0 plus X in G1
check('cascade invites previewed',p.remove_invites.length,1);
check('cycle conflict losing links',p.remove_relationships.length,2);
const over={...p,residual_over_six:[{group_id:G1,people:7}]};
assert.throws(()=>build(over),/over-six/);checks++;
assert.throws(()=>build({...p,cascade_catalog:[...p.cascade_catalog,{child:'payments',parent:'family_groups',definition:'unexpected'}]}),/Unexpected cascade/);checks++;
assert.throws(()=>build({...p,trigger_catalog:[...p.trigger_catalog,'unexpected']}),/Unexpected family trigger/);checks++;
const cleanup=build(p);
await db.exec(`update family_groups set name='Changed' where id='${G3}'`);
await assert.rejects(db.exec(cleanup),/PREVIEW_CHANGED/); await db.exec('rollback');checks++;
check('changed preview did not delete group',(await db.query(`select count(*)::int n from family_groups where id='${G3}'`)).rows[0].n,1);
const fresh=await preview();
await db.exec(build(fresh));
check('cleanup plus constraints installed', (await db.query('select count(*)::int n from private.family_occupancy')).rows[0].n,4);
check('removed group absent',(await db.query(`select count(*)::int n from family_groups where id='${G3}'`)).rows[0].n,0);
check('removed invite absent',(await db.query("select count(*)::int n from family_invites where token='EXTRA'")).rows[0].n,0);
check('all accounts kept',(await db.query('select count(*)::int n from users')).rows[0].n,13);
check('no account silently transferred',(await db.query(`select count(*)::int n from private.family_occupancy where user_id='${U}'`)).rows[0].n,0);
await assert.rejects(db.exec(build(fresh)),/ALREADY_INSTALLED/); await db.exec('rollback');checks++;
console.log(`${checks} cleanup/preview PostgreSQL assertions passed`);
await db.close();
