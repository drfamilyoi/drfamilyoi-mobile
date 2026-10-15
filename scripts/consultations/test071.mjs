// Kiểm 071 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/consultations && npm install --no-save @electric-sql/pglite@0.5.8 && node test071.mjs
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const sql = readFileSync(new URL('../../migrations/071_consultation_emr.sql', import.meta.url), 'utf8');
const db = await PGlite.create();
const P = '00000000-0000-0000-0000-00000000000a', Q = '00000000-0000-0000-0000-00000000000b',
  PH = '00000000-0000-0000-0000-0000000000a1', PH2 = '00000000-0000-0000-0000-0000000000a2',
  S1 = '10000000-0000-0000-0000-000000000001', S2 = '10000000-0000-0000-0000-000000000002', S3 = '10000000-0000-0000-0000-000000000003', R = '00000000-0000-0000-0000-00000000000c', S4 = '10000000-0000-0000-0000-000000000004';
await db.exec(`
 create role anon; create role authenticated; create role service_role bypassrls;
 create table public.users (id uuid primary key, full_name varchar not null);
 create table public.consultation_sessions (id uuid primary key, patient_id uuid, pharmacist_id uuid, status varchar);
 create table public.health_profiles (user_id uuid, date_of_birth date, gender varchar, blood_type varchar, weight_kg numeric, height_cm numeric, medical_data jsonb);
 create table public.vital_readings (user_id uuid, metric_type text, systolic int, diastolic int, glucose_value numeric, glucose_context text, measured_at timestamptz, heart_rate int, insulin_units numeric);
 create table public.commercial_drugs (id uuid primary key, ten_thuoc text);
 create table public.medication_plans (id uuid primary key, patient_id uuid, commercial_drug_id uuid, custom_medicine_name text, dosage text, instructions text, start_date date, end_date date, status text);
 create table public.medication_schedules (plan_id uuid, reminder_time time);
 insert into users values ('${P}','Lan'),('${R}','Old'),('${Q}','Bare'),('${PH}','DS'),('${PH2}','DS2');
 insert into consultation_sessions values ('${S1}','${P}','${PH}','ACTIVE'),('${S2}','${P}','${PH}','COMPLETED'),('${S3}','${Q}','${PH}','ACTIVE'),('${S4}','${R}','${PH}','ACTIVE');
 insert into health_profiles (user_id, medical_data) values ('${R}','{"chronic":["Gan"]}');
 insert into health_profiles values ('${P}','1990-01-02','F','O+',55,160,'{"allergies":["Penicillin",{"name":"Penicillin","severity":"Nặng"}],"chronic_conditions":["Tang huyet ap"]}');
 insert into vital_readings values ('${P}','blood_pressure',120,80,null,null,'2026-10-01T00:00Z',70,null),('${P}','blood_pressure',130,85,null,null,'2026-10-10T00:00Z',72,null),('${P}','blood_glucose',null,null,5.5,'fasting','2026-10-09T00:00Z',null,null);
 insert into commercial_drugs values ('c0000000-0000-0000-0000-000000000001','Panadol');
 insert into medication_plans values ('d0000000-0000-0000-0000-000000000001','${P}','c0000000-0000-0000-0000-000000000001',null,'1 vien','sau an','2026-01-01','9999-12-31','ACTIVE'),
  ('d0000000-0000-0000-0000-000000000002','${P}',null,'Zinc','1','','2026-01-01','9999-12-31','INACTIVE'),
  ('d0000000-0000-0000-0000-000000000003','${P}',null,'Vitamin C','1','','2026-01-01', current_date - 1,'ACTIVE'),
  ('d0000000-0000-0000-0000-000000000004','${P}','c0000000-0000-0000-0000-000000000001','Tên riêng','2','','2026-01-01','9999-12-31','ACTIVE');
 insert into medication_schedules values ('d0000000-0000-0000-0000-000000000001','20:00'),('d0000000-0000-0000-0000-000000000001','08:00');
`);
for (let i = 0; i < 2; i++) await db.exec(sql);
const call = async (a, s) => (await db.query('select public.consult_emr($1,$2) r', [a, s])).rows[0].r;
const fails = (a, s, pre) => assert.rejects(call(a, s), e => { assert.ok(e.message.startsWith(pre), e.message); return true; });
const logs = async () => (await db.query('select count(*)::int c from emr_access_logs')).rows[0].c;
const r = await call(PH, S1);
console.log(JSON.stringify(r));
assert.equal(r.patient.full_name, 'Lan'); assert.deepEqual(r.allergies, ['Penicillin', { name: 'Penicillin', severity: 'Nặng' }]);
assert.equal(r.vitals.find(v => v.metric_type === 'blood_glucose').glucose_context, 'fasting');
assert.equal(r.vitals.length, 2); assert.equal(r.vitals[0].metric_type, 'blood_glucose'); assert.equal(r.vitals[1].systolic, 130);
assert.deepEqual(r.medications.map(m => m.name), ['Panadol', 'Tên riêng']); // expired + inactive excluded, custom name wins
assert.deepEqual(r.medications[0].times, ['08:00', '20:00']);
assert.equal(await logs(), 1);
await fails(PH2, S1, 'forbidden:'); await fails(PH, S2, 'forbidden:'); await fails(PH, '10000000-0000-0000-0000-0000000000ff', 'not found:');
assert.equal(await logs(), 1);
const e = await call(PH, S3);
assert.deepEqual([e.allergies, e.chronic_conditions, e.vitals, e.medications], [[], [], [], []]);
assert.equal(e.patient.date_of_birth, null);
assert.equal(await logs(), 2);
assert.deepEqual((await call(PH, S4)).chronic_conditions, ['Gan']);
await db.exec(`update health_profiles set medical_data = '{"allergies":null,"chronic_conditions":null,"chronic":["Gan"]}' where user_id = '${R}'`);
const n = await call(PH, S4);
assert.deepEqual([n.allergies, n.chronic_conditions], [[], ['Gan']]);
await db.exec(`update health_profiles set medical_data = '{"allergies":"x","chronic_conditions":["Tang huyet ap"],"chronic":["Gan"]}' where user_id = '${R}'`);
const both = await call(PH, S4);
assert.deepEqual([both.allergies, both.chronic_conditions], [[], ['Tang huyet ap', 'Gan']]);
// grant: authenticated must not execute it
await db.exec('grant usage on schema public to authenticated; set role authenticated');
await assert.rejects(db.query('select public.consult_emr($1,$2)', [PH, S4]), e => { assert.match(e.message, /permission denied/); return true; });
await db.exec('reset role');
await db.exec(`update consultation_sessions set status = null where id = '${S4}'`);
await fails(PH, S4, 'forbidden:');
console.log('OK');
