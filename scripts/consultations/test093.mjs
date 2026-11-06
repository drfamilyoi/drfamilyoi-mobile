// Offline only. Embedded PostgreSQL, minimal synthetic schema, no network/database credentials.
// npm install --prefix .git/dfoi-sql-runtime --no-save --package-lock=false @electric-sql/pglite
// node scripts/consultations/test093.mjs
import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
const { PGlite } = await import('../../.git/dfoi-sql-runtime/node_modules/@electric-sql/pglite/dist/index.js');
let db = new PGlite();
let assertions = 0;
const equal = (a,b) => { assert.deepEqual(a,b); assertions++; };
const actor = '10000000-0000-0000-0000-000000000001';
const other = '10000000-0000-0000-0000-000000000002';
const id = n => `20000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const q = async (sql,args=[]) => (await db.query(sql,args)).rows;
const browse = async (cursor,who=actor,limit=7) => (await q(
  `select public.consultation_ranked_directory_api('ranked_directory',$1,$2::jsonb) r`,
  [who, JSON.stringify({limit,...(cursor ? {cursor} : {})})]))[0].r;
try {
  await db.exec(`create role anon; create role authenticated; create role service_role;
    create schema dfoi_consultation;
    create table users(id uuid primary key,full_name text,role text,deleted_at timestamptz);
    create table pharmacist_applications(id uuid primary key,user_id uuid,status text);
    create table pharmacist_profiles(user_id uuid primary key,application_id uuid,specialties text[],
      on_duty boolean,years_experience int,suspended boolean,consultation_fee_vnd int);
    create table consultation_sessions(id uuid primary key default gen_random_uuid(),pharmacist_id uuid,rating int);
  `);
  const migration = await readFile(new URL('../../migrations/093_ranked_directory.sql',import.meta.url),'utf8');
  await db.exec(migration);
  await db.exec(migration); // rerunnable
  await db.query(`insert into users values($1,'Actor','PATIENT',null),($2,'Other','PATIENT',null)`,[actor,other]);
  for(let n=1;n<=26;n++) {
    await db.query(`insert into users values($1,'Synthetic pharmacist','PHARMACIST',null)`,[id(n)]);
    await db.query(`insert into pharmacist_applications values($1,$1,'APPROVED')`,[id(n)]);
    await db.query(`insert into pharmacist_profiles values($1,$1,'{Clinical}',$2,$3,false,60000)`,
      [id(n),n<=20,n===1?null:n===2?-2:n===3?15:n%11]);
    if(n%3!==0) await db.query(`insert into consultation_sessions(pharmacist_id,rating)
      select $1,case when $2::int%2=0 then 4 else 5 end from generate_series(1,$2::int)`,[id(n),n]);
  }
  // Actual SQL function arithmetic: null/negative/0/10/>10, v=0/1/many and review-weighted C.
  for(const years of [null,-2,0,10,15]) for(const count of [0,1,200]) {
    const score = (await q('select dfoi_consultation.directory_score(4.8,$1,3.7,$2)::float8 s',[count,years]))[0].s;
    const expected=.7*((count*4.8+5*3.7)/(count+5)/5)+.3*(Math.min(Math.max(years??0,0),10)/10);
    assert.ok(Math.abs(score-expected)<1e-12); assertions++;
  }
  const population = await q('select * from dfoi_consultation.directory_eligible()');
  const total = population.reduce((s,p)=>s+Number(p.rating_sum),0);
  const count = population.reduce((s,p)=>s+Number(p.rating_count),0);
  const mean = count ? total/count : 3;
  const score = p => .7*((Number(p.rating_sum)+5*mean)/(Number(p.rating_count)+5)/5)
    +.3*(Math.min(Math.max(p.years_experience??0,0),10)/10);
  // Independent numerical oracle, not the SQL score/order expression under test.
  const canonical = population.sort((a,b)=>Number(b.on_duty)-Number(a.on_duty)
    || (Math.abs(score(b)-score(a))<1e-12 ? 0 : score(b)-score(a))
    || Number(b.rating_count)-Number(a.rating_count)
    || (b.years_experience??0)-(a.years_experience??0) || a.id.localeCompare(b.id)).map(p=>p.id);
  const first = await browse(); equal(first.code,0);
  const snapshotC = (await q('select population_average::float8 c from dfoi_consultation.directory_snapshots'))[0].c;
  const expectedC = (await q('select (sum(rating_sum)/sum(rating_count))::float8 c from dfoi_consultation.directory_eligible()'))[0].c;
  equal(snapshotC,expectedC);
  equal(first.data.items.map(p=>p.id),canonical.slice(0,7));
  const firstCursor = first.data.snapshotCursor;
  let next = first.data.nextCursor;
  const originalSecond = canonical.slice(7,14);
  // All ordering inputs change, but the next pages stay fixed. Badges are live.
  await db.exec(`update pharmacist_profiles set on_duty=not on_duty,years_experience=50;
    update consultation_sessions set rating=1;`);
  const second = await browse(next);
  equal(second.data.items.map(p=>p.id),originalSecond);
  equal(second.data.items[0].onDuty, false);
  const all = [...first.data.items,...second.data.items].map(p=>p.id);
  next=second.data.nextCursor;
  while(next) { const p=await browse(next); all.push(...p.data.items.map(x=>x.id)); next=p.data.nextCursor; }
  equal(all,canonical); equal(new Set(all).size,26);
  // Hydrate removal from old snapshot, advancing through ordinal gaps.
  await db.query('update pharmacist_profiles set suspended=true where user_id=$1',[canonical[2]]);
  let page=await browse(firstCursor); const remaining=[];
  do { remaining.push(...page.data.items.map(p=>p.id)); page=page.data.nextCursor?await browse(page.data.nextCursor):null; } while(page);
  equal(remaining,canonical.filter(x=>x!==canonical[2]));
  equal((await browse(firstCursor,other)).code,4401);
  equal((await browse('not-a-cursor')).code,4001);
  equal((await browse(firstCursor,actor,8)).code,4402);
  // Persistent DB dump/restart: cursor is not tied to the backend process.
  const dump=await db.dumpDataDir(); await db.close(); db=new PGlite({loadDataDir:dump});
  equal((await browse(firstCursor)).data.items.map(p=>p.id),remaining.slice(0,7));
  await db.exec(`update dfoi_consultation.directory_snapshots set ranking_version='future';`);
  equal((await browse(firstCursor)).code,4402);
  await db.exec(`update dfoi_consultation.directory_snapshots set ranking_version='ranked-v1',expires_at=now()-interval '1 second';`);
  equal((await browse(firstCursor)).code,4401);
  const fresh=await browse(); equal(fresh.code,0);
  assert.notDeepEqual(fresh.data.items.map(p=>p.id),canonical.slice(0,7)); assertions++;
  // New eligible row only enters new snapshots. Empty/all-no-rating fallback.
  await db.query(`update pharmacist_profiles set suspended=false where user_id=$1`,[canonical[2]]);
  equal((await browse(fresh.data.snapshotCursor)).data.items.some(p=>p.id===canonical[2]),false);
  let restored=await browse(); const restoredIds=[];
  do { restoredIds.push(...restored.data.items.map(p=>p.id)); restored=restored.data.nextCursor?await browse(restored.data.nextCursor):null; } while(restored);
  equal(restoredIds.includes(canonical[2]),true);
  await browse(); await browse(); await browse();
  equal(Number((await q('select count(*) n from dfoi_consultation.directory_snapshots where actor_id=$1',[actor]))[0].n),3);
  await db.exec('delete from consultation_sessions');
  await browse();
  equal(Number((await q('select population_average from dfoi_consultation.directory_snapshots order by created_at desc,id desc limit 1'))[0].population_average),3);
  await db.exec(`update pharmacist_profiles set on_duty=true,years_experience=10,suspended=false;`);
  await db.query('update pharmacist_profiles set years_experience=15 where user_id=$1',[id(3)]);
  await db.query('update pharmacist_profiles set years_experience=20 where user_id in($1,$2)',[id(4),id(5)]);
  equal((await browse()).data.items.slice(0,3).map(p=>p.id),[id(4),id(5),id(3)]);
  // With all ratings equal to C and equal capped experience, count is the next tiebreak.
  await db.query('insert into consultation_sessions(pharmacist_id,rating) values($1,4),($2,4),($2,4)',[id(4),id(5)]);
  equal((await browse()).data.items.slice(0,2).map(p=>p.id),[id(5),id(4)]);
  await db.query("update pharmacist_applications set status='REJECTED' where user_id=$1",[id(5)]);
  await db.query('update users set deleted_at=now() where id=$1',[id(4)]);
  const hidden=await browse();
  equal(hidden.data.items.some(p=>p.id===id(4)||p.id===id(5)),false);
  // Limits and shared-UUID path cannot be smuggled into this RPC.
  equal((await browse(undefined,actor,101)).code,4001);
  equal((await q("select public.consultation_ranked_directory_api('ranked_directory',$1,'{\"afterId\":\"bad\"}') r",[actor]))[0].r.code,4001);
  equal((await q("select public.consultation_ranked_directory_api('list',$1,'{}') r",[actor]))[0].r.code,4001);
  await db.exec("update dfoi_consultation.directory_snapshots set expires_at=now()-interval '1 second'");
  equal((await q('select public.cleanup_directory_snapshots(1) n'))[0].n,1);
  const privileges=await q(`select has_function_privilege('authenticated','public.consultation_ranked_directory_api(text,uuid,jsonb)','execute') allowed,
    has_table_privilege('authenticated','dfoi_consultation.directory_snapshots','select') tables`);
  equal(privileges[0],{allowed:false,tables:false});
  console.log(`PASS: ${assertions} embedded-PostgreSQL assertions (isolated synthetic schema; not hosted Supabase or concurrent multi-instance acceptance)`);
} finally { await db.close(); }
