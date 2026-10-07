// Kiểm migrations/032 + 035 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/foods && npm install --no-save @electric-sql/pglite@0.5.8 && node test032.mjs
import { PGlite } from '@electric-sql/pglite';
import { pg_trgm } from '@electric-sql/pglite/contrib/pg_trgm';
import { unaccent } from '@electric-sql/pglite/contrib/unaccent';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const mig = f => readFileSync(new URL(`../../migrations/${f}`, import.meta.url), 'utf8');
const db = await PGlite.create({ extensions: { pg_trgm, unaccent } });

// Như Supabase: hai role, schema extensions, mặc định cấp execute cho anon (032 phải tự thu lại),
// và f_unaccent của 025.
await db.exec(`
  create schema if not exists extensions;
  create role anon nologin; create role authenticated nologin;
  grant usage on schema public, extensions to anon, authenticated;
  alter default privileges in schema public grant execute on functions to anon, authenticated;
  create extension if not exists pg_trgm with schema extensions;
  create extension if not exists unaccent with schema extensions;
  create or replace function public.f_unaccent(text) returns text
    language sql immutable parallel safe strict set search_path = ''
    as $$ select extensions.unaccent('extensions.unaccent'::regdictionary, $1) $$;`);

for (let i = 0; i < 2; i++) {          // chạy lại được
  await db.exec(mig('032_foods.sql'));
  await db.exec(mig('035_foods_data.sql'));
}

async function as(role, sql, params) {
  await db.exec(`begin; set local role ${role};`);
  try { return await db.query(sql, params); } finally { await db.exec('rollback;'); }
}
const find = async names => (await as('authenticated', 'select public.find_foods($1::text[]) j', [names])).rows[0].j;

const n = (await as('authenticated', 'select count(*)::int n from public.foods')).rows[0].n;
assert.ok(n >= 850, `foods: ${n}`);
assert.equal((await as('authenticated', 'select count(*)::int n from public.food_tags')).rows[0].n, 11);

const names = ['bưởi', 'Rau muống', 'rau muong', 'bia', 'phó mát', 'phô mai', 'nước mắm', 'mật ong',
  'cà phê', 'coffee', 'nước bưởi', 'water spinach', 'xyz123', ' ', 'x'];
const res = await find(names);
for (const r of res) console.log(r.query.padEnd(14), r.match.padEnd(5), r.food?.name_vi ?? '', r.food ? JSON.stringify(r.food.tags) : '');
const by = Object.fromEntries(res.map(r => [r.query, r]));
assert.deepEqual(res.map(r => r.query), names.slice(0, -2), 'giữ thứ tự, bỏ tên rỗng / 1 ký tự');
assert.equal(by['bưởi'].food.name_vi, 'Bưởi, tươi', 'phần trước dấu phẩy thắng "Chè bưởi"');
assert.ok(by['bưởi'].food.tags.includes('buoi'));
assert.equal(by['Rau muống'].food.name_vi, 'Rau muống, tươi', 'tươi trước luộc / khô');
assert.equal(by['rau muong'].food.name_vi, 'Rau muống, tươi', 'không dấu vẫn ra');
assert.equal(by['bia'].food.name_vi, 'Bia (cồn: 4,5 g)');
assert.ok(by['bia'].food.tags.includes('co_con'));
assert.equal(by['phó mát'].food.name_vi, 'Phó mát');
assert.ok(by['phó mát'].food.tags.includes('tyramin'));
assert.equal(by['phô mai'].food.name_vi, 'Phó mát', 'alias từ aliases.csv');
assert.ok(by['nước mắm'].food.name_vi.startsWith('Nước mắm'));
assert.equal(by['mật ong'].food.name_vi, 'Mật ong');
assert.equal(by['cà phê'].food.name_vi, 'Cà phê đen (pha)', 'món thêm từ USDA, alias');
assert.ok(by['cà phê'].food.tags.includes('cafein'));
assert.ok(by['cà phê'].food.usda_fields.includes('potassium_mg'), 'số của USDA được đánh dấu');
assert.equal(by['coffee'].food.name_vi, 'Cà phê đen (pha)');
assert.match(by['cà phê'].food.citation, /^USDA FoodData Central SR Legacy #171890 "Beverages, coffee, brewed/);
assert.equal(by['mật ong'].food.citation, `Viện Dinh dưỡng Quốc gia — Mật ong (mã ${by['mật ong'].food.code})`);
// Cải cúc: Viện chưa có vitamin K → lấy của "Chrysanthemum, garland, raw" (usda_map.csv đã duyệt),
// đủ để gắn giau_vitamin_k (warfarin) — và trích cả món gốc lẫn món USDA.
const cuc = (await find(['cải cúc']))[0].food;
assert.equal(cuc.name_vi, 'Cải cúc, tươi');
assert.deepEqual(cuc.usda_fields, ['vitamin_k_ug']);
assert.ok(cuc.tags.includes('giau_vitamin_k'));
assert.equal(cuc.citation,
  'Viện Dinh dưỡng Quốc gia — Cải cúc, tươi (mã 4013); vitamin K: USDA FoodData Central SR Legacy #169995 "Chrysanthemum, garland, raw" (món tương ứng, Viện chưa có số liệu)');
assert.equal(by['nước bưởi'].food.name_vi, 'Nước ép bưởi');
assert.ok(by['nước bưởi'].food.tags.includes('buoi'));
assert.equal(by['water spinach'].food.name_vi, 'Rau muống, tươi', 'tên tiếng Anh của Viện');
assert.equal(by['xyz123'].match, 'none');
assert.equal(by['xyz123'].food, null);
assert.deepEqual(Object.keys(by['bưởi'].food).sort(),
  ['calcium_mg', 'citation', 'code', 'fat_g', 'fiber_g', 'name_en', 'name_vi', 'potassium_mg', 'sodium_mg',
    'tags', 'usda_fields', 'vitamin_k_ug']);
const noCite = (await as('authenticated', "select count(*)::int n from public.foods where usda_fields <> '{}' and citation not like '%USDA%#' || usda_fdc_id || '%'")).rows[0].n;
assert.equal(noCite, 0, 'mọi món có số USDA đều trích đúng món USDA');

assert.deepEqual((await as('authenticated', 'select public.find_foods(null) j')).rows[0].j, []);
assert.deepEqual((await as('authenticated', "select public.find_foods('{}') j")).rows[0].j, []);
for (const f of ["public.find_foods(array['bưởi'])", "public.food_key('x')"])
  await assert.rejects(as('anon', `select ${f}`), /permission denied/, f);
await assert.rejects(as('anon', 'select count(*) from public.foods'), /permission denied/);
await assert.rejects(as('authenticated', "update public.foods set name_vi = 'x'"), /permission denied/);

console.log(`032 OK (${n} món)`);
