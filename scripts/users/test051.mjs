// Kiểm migrations/051 (cùng 046) trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/users && npm install --no-save @electric-sql/pglite@0.5.8 && node test051.mjs
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const mig = f => readFileSync(new URL(`../../migrations/${f}`, import.meta.url), 'utf8');
const db = await PGlite.create();
const A = '00000000-0000-0000-0000-00000000000a', B = '00000000-0000-0000-0000-00000000000b';

// Như Supabase: grant mặc định cả bảng, cột users như schema.sql, update theo cột (004),
// và A, B là người nhà nên đọc được hàng của nhau (002 "users read own or related").
await db.exec(`
  create role anon; create role authenticated;
  create schema auth;
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant usage on schema auth, public to anon, authenticated;
  grant execute on function auth.uid() to anon, authenticated;
  create table public.users (
    id uuid primary key, email varchar not null, full_name varchar not null, role varchar default 'PATIENT',
    fcm_token varchar, avatar_url text, created_at timestamptz default now(), updated_at timestamptz default now(),
    phone varchar unique, address varchar, deleted_at timestamptz, rating_avg numeric default 0.0,
    rating_count integer default 0);
  alter table public.users enable row level security;
  create policy "read family" on public.users for select to authenticated using (true);
  create policy "update own" on public.users for update to authenticated
    using (id = auth.uid()) with check (id = auth.uid());
  grant select, insert, update, delete on public.users to anon, authenticated;
  revoke update on public.users from anon, authenticated;
  grant update (full_name, phone, address, avatar_url, fcm_token, updated_at) on public.users to authenticated;
  insert into public.users (id, email, full_name, fcm_token) values
    ('${A}', 'a@x.vn', 'A', 'may-a'), ('${B}', 'b@x.vn', 'B', 'may-b');`);

await db.exec(mig('046_fcm_token_one_owner.sql'));
await db.exec(mig('051_hide_fcm_token.sql'));
await db.exec(mig('051_hide_fcm_token.sql'));   // chạy lại được

async function as(uid, sql) {
  await db.exec(`begin; set local role authenticated; select set_config('request.jwt.claim.sub', '${uid}', true);`);
  try { return await db.query(sql); } finally { await db.exec('rollback;'); }
}
const denied = async sql => assert.rejects(as(A, sql), /permission denied/);

// Người nhà không đọc được token của B — cả hỏi thẳng lẫn `*`.
await denied(`select fcm_token from public.users where id = '${B}'`);
await denied(`select * from public.users where id = '${B}'`);

// Đúng danh sách cột profile_service.loadProfile() hỏi vẫn đọc được.
const row = (await as(A, `select id, email, full_name, role, avatar_url, created_at, updated_at, phone, address,
  deleted_at, rating_avg, rating_count from public.users where id = '${B}'`)).rows[0];
assert.equal(row.full_name, 'B');

// App vẫn ghi/xoá token của mình (registerPushToken / unregisterPushToken).
await as(A, `update public.users set fcm_token = 'may-a2' where id = '${A}'`);
await as(A, `update public.users set fcm_token = null where id = '${A}'`);

// anon không đọc gì.
await db.exec('set role anon');
await assert.rejects(db.query('select full_name from public.users'), /permission denied/);
await db.exec('reset role');

console.log('051 OK');
