// Kiểm migrations/046 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/users && npm install --no-save @electric-sql/pglite@0.5.8 && node test046.mjs
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const mig = f => readFileSync(new URL(`../../migrations/${f}`, import.meta.url), 'utf8');
const db = await PGlite.create();
const A = '00000000-0000-0000-0000-00000000000a', B = '00000000-0000-0000-0000-00000000000b',
      C = '00000000-0000-0000-0000-00000000000c', D = '00000000-0000-0000-0000-00000000000d';

// Như Supabase: role, auth.uid(), users với RLS chỉ sửa hàng của mình (004).
await db.exec(`
  create role anon; create role authenticated;
  create schema auth;
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant usage on schema auth, public to anon, authenticated;
  grant execute on function auth.uid() to anon, authenticated;
  create table public.users (id uuid primary key, fcm_token varchar, updated_at timestamptz);
  alter table public.users enable row level security;
  create policy "users own row" on public.users for all to authenticated
    using (id = auth.uid()) with check (id = auth.uid());
  grant select, update (fcm_token, updated_at) on public.users to authenticated;
  insert into public.users (id, fcm_token) values
    ('${A}', 'may-chung'), ('${B}', 'may-chung'), ('${C}', 'may-c'), ('${D}', null);`);

await db.exec(mig('046_fcm_token_one_owner.sql'));
await db.exec(mig('046_fcm_token_one_owner.sql'));   // chạy lại được

const token = async uid => (await db.query(`select fcm_token from public.users where id = '${uid}'`)).rows[0].fcm_token;
async function as(uid, sql) {
  await db.exec(`begin; set local role authenticated; select set_config('request.jwt.claim.sub', '${uid}', true);`);
  try { return await db.query(sql); } finally { await db.exec('commit;'); }
}

// Máy trỏ vào hai tài khoản từ trước: gỡ khỏi cả hai, máy riêng giữ nguyên.
assert.equal(await token(A), null);
assert.equal(await token(B), null);
assert.equal(await token(C), 'may-c');

// D đăng nhập trên máy của C (C đăng xuất lúc mất mạng, chưa xoá được token).
await as(D, `update public.users set fcm_token = 'may-c' where id = '${D}'`);
assert.equal(await token(D), 'may-c');
assert.equal(await token(C), null, 'máy đã sang D thì C không còn nhận push trên máy đó');

// Ghi lại cùng token (mở app lại) không đụng ai; đặt null (đăng xuất) không đụng ai.
await as(D, `update public.users set fcm_token = 'may-c' where id = '${D}'`);
await as(A, `update public.users set fcm_token = 'may-a' where id = '${A}'`);
await as(A, `update public.users set fcm_token = null where id = '${A}'`);
assert.equal(await token(D), 'may-c');

// Người dùng vẫn không sửa được hàng người khác; không gọi được hàm trigger.
assert.equal((await as(A, `update public.users set fcm_token = 'x' where id = '${D}' returning id`)).rows.length, 0);
await assert.rejects(as(A, `select private.fcm_token_one_owner()`));
await db.exec('rollback;').catch(() => {});

console.log('046 OK');
