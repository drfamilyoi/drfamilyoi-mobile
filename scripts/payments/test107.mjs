// 107 (DFOI-388): pre-request từ chối token của phiên đã xoá. node scripts/payments/test107.mjs
// ponytail: nằm cạnh harness thanh toán chỉ để dùng chung node_modules của PGlite.
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const db = await PGlite.create();
await db.exec(`
  create role anon; create role authenticated; create role service_role; create role authenticator;
  create schema auth;
  create table auth.sessions (id uuid primary key);
  insert into auth.sessions values ('11111111-1111-1111-1111-111111111111');
  grant usage on schema auth to anon, authenticated, service_role;`);
const sql = readFileSync(new URL('../../migrations/107_reject_revoked_sessions.sql', import.meta.url), 'utf8');
await db.exec(sql);
await db.exec(sql); // chạy lại được

async function call(role, claims) {
  await db.exec(`reset role; select set_config('request.jwt.claims', '${JSON.stringify(claims ?? '').replace(/^"|"$/g, '')}', false); set role ${role};`);
  try { await db.query('select public.reject_revoked_session()'); return 'ok'; }
  catch (e) { return `${e.code} ${e.message} ${e.detail}`; }
  finally { await db.exec('reset role'); }
}
const live = '11111111-1111-1111-1111-111111111111', gone = '22222222-2222-2222-2222-222222222222';
assert.equal(await call('authenticated', { role: 'authenticated', session_id: live }), 'ok');
const revoked = await call('authenticated', { role: 'authenticated', session_id: gone });
assert.match(revoked, /^PGRST .*SESSION_REVOKED.*"status":401.*X-Session-Revoked/);
assert.equal(await call('anon', { role: 'anon' }), 'ok');
assert.equal(await call('anon', null), 'ok'); // không token
assert.equal(await call('service_role', { role: 'service_role' }), 'ok');
assert.equal(await call('authenticated', { role: 'authenticated' }), 'ok'); // token không có session_id
const cfg = await db.query(`select rolconfig from pg_roles where rolname = 'authenticator'`);
assert.deepEqual(cfg.rows[0].rolconfig, ['pgrst.db_pre_request=public.reject_revoked_session']);
console.log('107: 7/7');
