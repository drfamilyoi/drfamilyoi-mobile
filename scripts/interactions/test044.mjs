// Kiểm migrations/044 trên Postgres trong bộ nhớ (PGlite), sau 032 + 035 thật, không đụng Supabase.
//   cd scripts/interactions && npm install --no-save @electric-sql/pglite@0.5.8 && node test044.mjs
import { PGlite } from '@electric-sql/pglite';
import { pg_trgm } from '@electric-sql/pglite/contrib/pg_trgm';
import { unaccent } from '@electric-sql/pglite/contrib/unaccent';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const mig = f => readFileSync(new URL(`../../migrations/${f}`, import.meta.url), 'utf8');
const db = await PGlite.create({ extensions: { pg_trgm, unaccent } });

// Như test032: role, schema extensions, f_unaccent của 025.
await db.exec(`
  create schema if not exists extensions;
  create role anon nologin; create role authenticated nologin;
  grant usage on schema public, extensions to anon, authenticated;
  alter default privileges in schema public grant execute on functions to anon, authenticated;
  alter default privileges in schema public grant all on tables to anon, authenticated;
  create extension if not exists pg_trgm with schema extensions;
  create extension if not exists unaccent with schema extensions;
  create or replace function public.f_unaccent(text) returns text
    language sql immutable parallel safe strict set search_path = ''
    as $$ select extensions.unaccent('extensions.unaccent'::regdictionary, $1) $$;`);
await db.exec(mig('032_foods.sql'));
await db.exec(mig('035_foods_data.sql'));

const one = async sql => (await db.query(sql)).rows[0];
const ruou = `select public.find_foods(array['rượu']) -> 0 -> 'food' ->> 'name_vi' as n`;
// DB thật chạy 035 trước khi có alias: bỏ nó đi để 044 phải tự thêm.
await db.exec(`update public.foods set aliases = array_remove(aliases, 'rượu') where code = '14012'`);
assert.notEqual((await one(ruou)).n, 'Rượu trắng (cồn 39 g)', 'không có alias mà "rượu" vẫn khớp — test không còn nghĩa');

await db.exec(mig('044_drug_interactions.sql'));
await db.exec(`update public.drug_interactions set reviewed_by = 'DS. Test', reviewed_at = now()
               where id in ('vka-nsaid', 'vka-azole')`);
// Giả như file đã đổi lời khuyên của vka-azole sau khi duyệt, và có một dòng cũ đã bỏ khỏi file.
await db.exec(`update public.drug_interactions set advice = 'bản cũ' where id = 'vka-azole';
               insert into public.drug_interactions (id, drugs_a, drugs_b, severity, effect, advice, source)
               values ('dong-cu', '{Warfarin}', '{Aspirin}', 'HIGH', 'e', 'a', 's')`);
await db.exec(mig('044_drug_interactions.sql'));   // chạy lại được

const counts = await one(`select count(*)::int n, count(*) filter (where food_tag is not null)::int foods,
                                 count(*) filter (where reviewed_at is not null)::int reviewed from public.drug_interactions`);
assert.deepEqual(counts, { n: 39, foods: 11, reviewed: 1 }, 'dòng cũ bị xoá; chỉ vka-nsaid (không đổi) còn dấu duyệt');
assert.equal((await one(`select reviewed_by from public.drug_interactions where id = 'vka-nsaid'`)).reviewed_by, 'DS. Test');
assert.equal((await one(`select reviewed_by from public.drug_interactions where id = 'vka-azole'`)).reviewed_by, null,
  'nội dung đổi thì mất dấu duyệt');
assert.equal((await one(ruou)).n, 'Rượu trắng (cồn 39 g)', '"rượu" khớp Rượu trắng');
assert.equal((await one(`select cardinality(aliases)::int n from public.foods where code = '14012'`)).n, 1, 'alias không lặp');

// BE không bao giờ khớp tên dưới 5 chữ (CuratedInteractions.hits): mọi tên trong bảng phải dài hơn.
const short = await db.query(`select id, t from public.drug_interactions, unnest(drugs_a || drugs_b) t
                              where char_length(btrim(t)) < 5`);
assert.deepEqual(short.rows, [], 'tên dưới 5 chữ không bao giờ khớp');
// Mỗi dòng đủ chữ cho người đọc.
const empty = await db.query(`select id from public.drug_interactions
                              where btrim(effect) = '' or btrim(advice) = '' or btrim(source) = ''`);
assert.deepEqual(empty.rows, []);

// Một bên kia: hoặc thuốc, hoặc thực phẩm, không cả hai.
await assert.rejects(db.exec(`insert into public.drug_interactions (id, drugs_a, drugs_b, food_tag, severity, effect, advice, source)
                              values ('x', '{Warfarin}', '{Aspirin}', 'co_con', 'HIGH', 'e', 'a', 's')`));
await assert.rejects(db.exec(`insert into public.drug_interactions (id, drugs_a, severity, effect, advice, source)
                              values ('y', '{Warfarin}', 'HIGH', 'e', 'a', 's')`));
await assert.rejects(db.exec(`insert into public.drug_interactions (id, drugs_a, food_tag, severity, effect, advice, source)
                              values ('z', '{Warfarin}', 'khong_co_tag', 'HIGH', 'e', 'a', 's')`), 'tag phải có trong food_tags');

// Người dùng đọc được, không ghi được; anon không đọc.
async function as(role, sql) {
  await db.exec(`begin; set local role ${role};`);
  try { return await db.query(sql); } finally { await db.exec('rollback;'); }
}
assert.equal((await as('authenticated', `select count(*)::int n from public.drug_interactions`)).rows[0].n, 39);
await assert.rejects(as('authenticated', `update public.drug_interactions set severity = 'CAUTION'`), 'người dùng sửa được');
await assert.rejects(as('authenticated', `insert into public.drug_interactions (id, drugs_a, drugs_b, severity, effect, advice, source)
                                          values ('w', '{A}', '{B}', 'HIGH', 'e', 'a', 's')`), 'người dùng thêm được');
await assert.rejects(as('anon', `select 1 from public.drug_interactions`), 'anon đọc được');

console.log('044 OK');
