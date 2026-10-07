// Isolated PostgreSQL/PGlite validation. Never connects to hosted Supabase.
// node scripts/drugs/test_dictionary_search.mjs <local-test-directory>
// Directory must contain node_modules/@electric-sql/pglite (0.5.8 tested),
// commercial_drugs.json and clinical_monographs.json (public dictionary data).
import assert from 'node:assert/strict';
import { readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { performance } from 'node:perf_hooks';

const fixtureDir = resolve(process.argv[2]);
const packageDir = resolve(fixtureDir, 'node_modules/@electric-sql/pglite/dist');
const { PGlite } = await import(pathToFileURL(resolve(packageDir, 'index.js')));
const { pg_trgm } = await import(pathToFileURL(resolve(packageDir, 'contrib/pg_trgm.js')));
const { unaccent } = await import(pathToFileURL(resolve(packageDir, 'contrib/unaccent.js')));
const pg = new PGlite({ extensions: { pg_trgm, unaccent } });
const sql = async (path) => readFile(resolve(path), 'utf8');
const functionSql = (source, name) => {
  const start = source.indexOf(`create or replace function public.${name}(`);
  assert(start >= 0, `Missing function ${name}`);
  return source.slice(start, source.indexOf('$$;', start) + 3);
};
const drugColumns = `id uuid, ten_thuoc text, hoat_chat_chinh text, ham_luong text,
  dang_bao_che text, duong_dung text, so_dang_ky text, cong_ty_san_xuat text,
  is_da_rut_so_dang_ky boolean, is_het_han boolean, is_active boolean, monograph_id uuid, dong_goi text`;
const monographColumns = `id uuid, active_ingredient_name text, pharmacological_class text,
  indications text, contraindications text, side_effects text, interactions text`;
await pg.exec(`create schema extensions; create role authenticated; create role anon;
  create extension pg_trgm with schema extensions;
  create extension unaccent with schema extensions;
  create table public.commercial_drugs (${drugColumns}, primary key(id));
  create table public.clinical_monographs (${monographColumns}, primary key(id));
  create table public.commercial_drug_details (
    commercial_drug_id uuid primary key, indications text, dosage_instructions text,
    administration_instructions text, contraindications text, side_effects text,
    interactions text, precautions text, source_url text);
  grant usage on schema public, extensions to authenticated;
  grant select on public.commercial_drugs, public.clinical_monographs,
    public.commercial_drug_details to authenticated;`);
const drugs = JSON.parse(await readFile(resolve(fixtureDir, 'commercial_drugs.json'), 'utf8'));
const monographs = JSON.parse(await readFile(resolve(fixtureDir, 'clinical_monographs.json'), 'utf8'));
await pg.query(`insert into public.commercial_drugs select * from jsonb_to_recordset($1::jsonb) as x(${drugColumns})`, [JSON.stringify(drugs)]);
await pg.query(`insert into public.clinical_monographs select * from jsonb_to_recordset($1::jsonb) as x(${monographColumns})`, [JSON.stringify(monographs)]);
const original = await sql('migrations/053_drug_dictionary.sql');
const ai025 = await sql('migrations/025_ai_drug_lookup.sql');
const ai026 = await sql('migrations/026_find_drugs_matching.sql');
await pg.exec(functionSql(ai025, 'f_unaccent'));
for (const name of ['drug_key', 'ingredient_parts', 'match_monographs']) {
  await pg.exec(functionSql(ai026, name));
}
for (const source of [ai025, original]) {
  for (const index of source.matchAll(/create index if not exists [\s\S]*?;/g)) {
    await pg.exec(index[0]);
  }
}
await pg.exec(functionSql(original, 'get_drug_dictionary_entry'));
// Comparison baseline uses the same requested visibility policy.
await pg.exec(functionSql(original, 'search_drug_dictionary').replace(
  'and coalesce(d.is_active, true)',
  'and coalesce(d.is_active, true) and not coalesce(d.is_da_rut_so_dang_ky, false) and not coalesce(d.is_het_han, false)'));
await pg.exec('analyze public.commercial_drugs; analyze public.clinical_monographs;');
let searchFunction = 'search_drug_dictionary';
const query = (q, limit = 20, offset = 0) => pg.query(
  `select * from public.${searchFunction}($1,$2,$3)`, [q, limit, offset]);
const queries = ['Panadol', 'Paracetamol', 'pa', 'amox', '955100342525', 'panadl'];
const baselineRows = new Map();
const report = { fixture: { drugs: drugs.length, monographs: monographs.length }, timings: [] };
for (const q of queries) {
  const t = performance.now();
  const result = await query(q);
  baselineRows.set(q, result.rows);
  report.timings.push({ query: q, baseline_ms: Math.round(performance.now() - t), baseline_rows: result.rows.length });
  console.log(JSON.stringify(report.timings.at(-1)));
}
// Execute only against the in-memory test database. Apply twice for idempotency.
const migration = await sql('migrations/054_drug_dictionary_search_performance.sql');
assert(!/set\s+pg_trgm\.similarity_threshold/i.test(migration), 'Migration must not set extension parameters');
// Match hosted migration execution without PostgreSQL superuser privileges.
await pg.exec(`create role dictionary_migrator;
  grant usage, create on schema public to dictionary_migrator;
  grant usage on schema extensions to dictionary_migrator;
  grant authenticated, anon to dictionary_migrator;
  alter table public.commercial_drugs owner to dictionary_migrator;
  alter function public.search_drug_dictionary(text,integer,integer) owner to dictionary_migrator;
  set role dictionary_migrator;`);
await pg.exec(migration);
await pg.exec(migration);
await pg.exec('reset role;');
const packagingMigration = await sql('migrations/055_drug_dictionary_packaging.sql');
await pg.exec('set role dictionary_migrator;');
// The detail function also belongs to the migration owner on hosted Supabase.
await pg.exec('reset role; alter function public.get_drug_dictionary_entry(uuid) owner to dictionary_migrator; set role dictionary_migrator;');
await pg.exec(packagingMigration);
await pg.exec(packagingMigration);
const visibilityMigration = await sql('migrations/056_drug_dictionary_hide_inactive_registrations.sql');
await pg.exec(visibilityMigration);
await pg.exec(visibilityMigration);
await pg.exec('reset role;');
searchFunction = 'search_drug_dictionary_with_packaging';
await pg.exec("update public.commercial_drugs set dong_goi = 'Test bottle of 100 capsules' where so_dang_ky = '893100141525';");
const packaged = (await query('893100141525')).rows[0];
assert.equal(packaged.dong_goi, 'Test bottle of 100 capsules');
const packagedDetail = (await pg.query('select public.get_drug_dictionary_entry($1) as detail', [packaged.id])).rows[0].detail;
assert.equal(packagedDetail.dong_goi, packaged.dong_goi);
assert.equal((await query('893100156126')).rows[0].dong_goi, null);
for (const entry of report.timings) {
  const samples = [];
  let result;
  for (let run = 0; run < 3; run++) {
    const started = performance.now();
    result = await query(entry.query);
    samples.push(Math.round(performance.now() - started));
  }
  entry.optimized_ms = samples;
  entry.optimized_rows = result.rows.length;
  if (entry.query !== 'pa') {
    assert.deepEqual(result.rows.map(r => r.id), baselineRows.get(entry.query).map(r => r.id), `ranking changed for ${entry.query}`);
    assert.equal(result.rows[0]?.total_count, baselineRows.get(entry.query)[0]?.total_count);
  }
  assert(result.rows.every(r => r.monographs.length === 0 && r.indications === null));
  console.log(JSON.stringify(entry));
}
const first = (await query('Paracetamol')).rows;
// Changing the ambient setting must not change the dictionary's matching rules.
for (const threshold of [0.1, 0.8]) {
  await pg.exec(`set pg_trgm.similarity_threshold = '${threshold}';`);
  for (const q of ['Panadol', 'Paracetamol', 'panadl']) {
    const actual = (await query(q)).rows;
    assert.deepEqual(actual.map(r => r.id), baselineRows.get(q).map(r => r.id));
    assert.equal(actual[0]?.total_count, baselineRows.get(q)[0]?.total_count);
  }
}
await pg.exec("set pg_trgm.similarity_threshold = '0.3';");
const second = (await query('Paracetamol', 20, 20)).rows;
assert.equal(first.filter(a => second.some(b => a.id === b.id)).length, 0);
assert.equal((await query('a')).rows.length, 0);
assert.equal((await query('unlikelynosuchdrug123456')).rows.length, 0);
assert.equal((await query('Panadol', 999)).rows.length <= 50, true);
assert.equal((await query('Panadol', 20, -1)).rows[0].id, (await query('Panadol')).rows[0].id);
const detail = await pg.query('select public.get_drug_dictionary_entry($1) as detail', [first[0].id]);
assert.equal(detail.rows[0].detail.id, first[0].id);
assert(detail.rows[0].detail.monographs.length > 0, 'Detail monographs were lost');

// Targeted fixtures: accents, duplicate paths, SQL/LIKE metacharacters and flags.
await pg.exec(`insert into public.commercial_drugs
  (id,ten_thuoc,hoat_chat_chinh,so_dang_ky,is_active,is_da_rut_so_dang_ky,is_het_han) values
  ('00000000-0000-0000-0000-000000000001','Đặc biệt test054','Đặc biệt test054','VN-T054',true,false,false),
  ('00000000-0000-0000-0000-000000000002','literal%_test054',null,'VN-T055',true,false,false),
  ('00000000-0000-0000-0000-000000000003','hidden test054',null,'VN-T056',false,false,false);`);
const accented = (await query('dac biet test054')).rows;
assert.equal(accented[0].id, '00000000-0000-0000-0000-000000000001');
assert.equal(accented.filter(r => r.id === accented[0].id).length, 1);
assert(!accented[0].is_da_rut_so_dang_ky && !accented[0].is_het_han);
assert.equal((await query(' vn-t054 ')).rows[0].id, accented[0].id);
assert.equal((await query('%_')).rows[0]?.id, undefined, 'Wildcards matched unrelated products');
assert.equal((await query('literal%_test054')).rows[0].id, '00000000-0000-0000-0000-000000000002');
assert(!(await query('hidden test054')).rows.some(r => r.id === '00000000-0000-0000-0000-000000000003'));
await pg.exec(`insert into public.commercial_drugs
  (id,ten_thuoc,so_dang_ky,is_active,is_da_rut_so_dang_ky,is_het_han) values
  ('00000000-0000-0000-0000-000000000004','visibilitycheck withdrawn','VIS-4',true,true,false),
  ('00000000-0000-0000-0000-000000000005','visibilitycheck expired','VIS-5',true,false,true),
  ('00000000-0000-0000-0000-000000000006','visibilitycheck available','VIS-6',true,false,false),
  ('00000000-0000-0000-0000-000000000007','visibilitycheck unknown','VIS-7',true,null,null);`);
const visibleFirst = (await query('visibilitycheck', 1, 0)).rows;
const visibleSecond = (await query('visibilitycheck', 1, 1)).rows;
assert.equal(Number(visibleFirst[0].total_count), 2);
assert.equal(Number(visibleSecond[0].total_count), 2);
assert.notEqual(visibleFirst[0].id, visibleSecond[0].id);
assert.equal((await query('visibilitycheck', 1, 2)).rows.length, 0);
assert(!(await query('VIS-4')).rows.some(r => r.id === '00000000-0000-0000-0000-000000000004'));
assert(!(await query('VIS-5')).rows.some(r => r.id === '00000000-0000-0000-0000-000000000005'));
const withdrawnDetail = (await pg.query("select public.get_drug_dictionary_entry('00000000-0000-0000-0000-000000000004') as detail")).rows[0].detail;
assert.equal(withdrawnDetail.is_da_rut_so_dang_ky, true, 'Filtering must not delete the record or hide detail warnings');
assert.equal((await pg.query("select has_function_privilege('anon','public.search_drug_dictionary(text,integer,integer)','execute') as allowed")).rows[0].allowed, false);
assert.equal((await pg.query("select has_function_privilege('anon','public.search_drug_dictionary_with_packaging(text,integer,integer)','execute') as allowed")).rows[0].allowed, false);
await pg.exec('set role authenticated;');
assert((await query('Panadol')).rows.length > 0);
await pg.exec('reset role;');
// Capture index plans for the two important access paths.
report.prefix_plan = (await pg.query(`explain (analyze, buffers, format json)
  select id from public.commercial_drugs
  where coalesce(is_active,true) and public.f_unaccent(lower(ten_thuoc)) like 'pa%'`)).rows;
report.trigram_plan = (await pg.query(`explain (analyze, buffers, format json)
  select id from public.commercial_drugs
  where public.f_unaccent(lower(ten_thuoc)) operator(extensions.%) 'panadl'`)).rows;
assert(JSON.stringify(report.prefix_plan).includes('drug_dictionary_name_prefix_idx'));
assert(JSON.stringify(report.trigram_plan).includes('commercial_drugs_name_trgm'));
report.validation = 'PASS';
await writeFile(resolve('docs/dfoi-50-search-local-benchmark.json'), JSON.stringify(report, null, 2));
console.log('PASS: ranking, pagination, accents, literals, statuses, grants, detail fallback, idempotency and index plans.');
await pg.close();
