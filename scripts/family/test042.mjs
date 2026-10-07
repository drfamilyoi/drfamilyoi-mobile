// Kiểm 022 → 036 → 038 → 042 → 043 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/family && npm install --no-save @electric-sql/pglite@0.5.8 && node test042.mjs
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const mig = f => readFileSync(new URL(`../../migrations/${f}`, import.meta.url), 'utf8');
const db = await PGlite.create();
const A = '00000000-0000-0000-0000-00000000000a', B = '00000000-0000-0000-0000-00000000000b',
      C = '00000000-0000-0000-0000-00000000000c', X = '00000000-0000-0000-0000-0000000000ee';

// Dựng tối thiểu những gì Supabase có sẵn: role, auth.uid(), hai bảng gốc.
await db.exec(`
  create role anon; create role authenticated; create role service_role;
  create function public.uuid_generate_v4() returns uuid language sql as $$ select gen_random_uuid() $$;
  create schema auth;
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant usage on schema auth, public to anon, authenticated;
  grant execute on function auth.uid() to anon, authenticated;
  create table public.users (id uuid primary key, email varchar not null unique, full_name varchar not null,
    avatar_url text, fcm_token varchar, deleted_at timestamptz);
  create table public.family_relationships (id uuid primary key default uuid_generate_v4(),
    caregiver_id uuid references public.users(id), patient_id uuid references public.users(id),
    relationship varchar, can_edit boolean default false, created_at timestamptz default now());
  grant all on all tables in schema public to anon, authenticated;
  insert into public.users (id, email, full_name) values
    ('${A}', 'a@x', 'A'), ('${B}', 'b@x', 'B'), ('${C}', 'c@x', 'C'), ('${X}', 'x@x', 'Kẻ xấu');
`);
for (const f of ['022_family_invites.sql', '036_get_user_id_rpc.sql', '038_fix_family_rpc.sql']) await db.exec(mig(f));
await db.exec(`grant all on all tables in schema public to anon, authenticated;`); // mặc định của Supabase cho bảng mới
// Trước 042: lỗ có thật.
await db.exec(`set role anon; select public.force_add_family_member('${X}', '${C}', 'x'); reset role;`);
assert.equal((await db.query(`select count(*)::int n from family_relationships`)).rows[0].n, 1, 'trước 042 anon tự gắn được');
await db.exec(`delete from family_relationships;`);

await db.exec(mig('042_family_security.sql'));
// Chạy lại được.
await db.exec(mig('042_family_security.sql'));

async function as(role, uid, sql) {
  await db.exec(`begin; set local role ${role}; select set_config('request.jwt.claim.sub', '${uid ?? ''}', true);`);
  try { return await db.query(sql); } finally { await db.exec('commit;'); }
}
const fails = async (role, uid, sql, why) => {
  await assert.rejects(as(role, uid, sql), undefined, why);
  await db.exec('rollback;').catch(() => {});
};

// A mời, B nhận lời.
await db.exec(`insert into family_invites (caregiver_id, token, expires_at) values ('${A}', 'DFOI-OK', now() + interval '1 day');`);
await fails('anon', null, `select public.accept_family_invite('DFOI-OK', 'con')`, 'anon nhận lời mời');
await as('authenticated', B, `select public.accept_family_invite('DFOI-OK', 'con')`);

// Kẻ xấu: không tự gắn, không dò email, không thấy token, không đọc nhóm người khác.
await fails('authenticated', X, `insert into family_relationships (caregiver_id, patient_id) values ('${X}', '${C}')`, 'insert thẳng');
await fails('anon', null, `insert into family_relationships (caregiver_id, patient_id) values ('${X}', '${C}')`, 'anon insert');
await fails('authenticated', X, `select public.force_add_family_member('${X}', '${C}', 'x')`, 'force_add còn');
await fails('authenticated', X, `select public.get_user_id_by_email('c@x')`, 'dò email còn');
assert.equal((await as('authenticated', X, `select * from family_invites`)).rows.length, 0, 'thấy token người khác');
assert.equal((await as('authenticated', X, `select * from family_relationships`)).rows.length, 0, 'thấy quan hệ người khác');
assert.equal((await as('authenticated', X, `select * from get_family_group_members('${A}')`)).rows.length, 0, 'đọc nhóm người khác');
await fails('anon', null, `select * from get_family_group_members('${A}')`, 'anon đọc nhóm');

// Hai bên vẫn làm đúng việc của app.
assert.equal((await as('authenticated', A, `select * from get_family_group_members('${A}')`)).rows.length, 1, 'chủ nhóm');
assert.equal((await as('authenticated', B, `select * from get_family_group_members('${A}')`)).rows.length, 1, 'thành viên');
assert.equal((await as('authenticated', A, `select * from family_invites`)).rows.length, 1, 'chủ nhóm thấy lời mời');
await as('authenticated', B, `update family_relationships set leave_requested = true`);
await as('authenticated', A, `update family_relationships set leave_requested = false`);
await fails('authenticated', A, `update family_relationships set can_edit = true`, 'caregiver tự bật can_edit');
await fails('authenticated', A, `update family_relationships set patient_id = '${C}'`, 'trỏ sang patient khác');
assert.equal((await as('authenticated', X, `delete from family_relationships returning id`)).rows.length, 0, 'người ngoài xoá');
assert.equal((await as('authenticated', B, `delete from family_relationships returning id`)).rows.length, 1, 'tự rời nhóm');
console.log('042 OK');

// 043: chủ nhóm mặc định sửa được thuốc. C vào nhóm dưới 042 (can_edit false) → 043 bật lên.
await as('authenticated', C, `select public.accept_family_invite('DFOI-OK', 'mẹ')`);
const canEdit = async uid => (await db.query(`select can_edit from family_relationships where patient_id = '${uid}'`)).rows[0]?.can_edit;
assert.equal(await canEdit(C), false, 'trước 043');
await db.exec(mig('043_family_edit_and_email_invites.sql'));
await db.exec(mig('043_family_edit_and_email_invites.sql'));
assert.equal(await canEdit(C), false, 'nhóm cũ không tự bật (có thể là dòng tạo không đồng ý trước 042)');
await as('authenticated', B, `select public.accept_family_invite('DFOI-OK', 'con')`);
assert.equal(await canEdit(B), true, 'vào nhóm mới thì bật sẵn');
await fails('authenticated', A, `update family_relationships set can_edit = false`, 'client ghi can_edit');
await fails('authenticated', B, `update family_relationships set can_edit = false`, 'client ghi can_edit');
assert.equal((await as('authenticated', X, `select * from family_relationships`)).rows.length, 0, 'người ngoài vẫn không thấy');

// 043: mời bằng email — chỉ là lời mời chờ, người nhận phải chấp nhận.
const D = '00000000-0000-0000-0000-00000000000d';
await db.exec(`insert into public.users (id, email, full_name) values ('${D}', 'd@x', 'D');`);
await fails('anon', null, `select public.invite_family_member_by_email('d@x')`, 'anon mời');
await fails('authenticated', A, `select public.invite_family_member_by_email('khong-co@x')`, 'email không tồn tại');
await fails('authenticated', A, `select public.invite_family_member_by_email('a@x')`, 'tự mời mình');
const inv = (await as('authenticated', A, `select public.invite_family_member_by_email(' D@X ') id`)).rows[0].id;
assert.equal((await as('authenticated', A, `select public.invite_family_member_by_email('d@x') id`)).rows[0].id, inv, 'mời lại trả lời mời cũ');
assert.equal((await db.query(`select count(*)::int n from family_relationships where patient_id = '${D}'`)).rows[0].n, 0, 'mời chưa thêm ai');
assert.equal((await as('authenticated', X, `select * from my_family_invites()`)).rows.length, 0, 'người ngoài thấy lời mời');
const mine = (await as('authenticated', D, `select * from my_family_invites()`)).rows;
assert.equal(mine.length, 1); assert.equal(mine[0].caregiver_name, 'A');
assert.match(mine[0].token, /^DFOI-[0-9A-F]{10}$/);
// Người khác có token cũng không dùng được.
await fails('authenticated', X, `select public.accept_family_invite('${mine[0].token}', 'x')`, 'người ngoài dùng token email');
await as('authenticated', D, `select public.accept_family_invite('${mine[0].token}', 'bố')`);
assert.equal(await canEdit(D), true, 'chấp nhận xong mới có quyền sửa');
assert.equal((await db.query(`select status from family_invites where id = '${inv}'`)).rows[0].status, 'accepted');
assert.equal((await as('authenticated', D, `select * from my_family_invites()`)).rows.length, 0, 'đã nhận thì hết chờ');
// Từ chối: X mời D (D đã có nhóm, nhưng vẫn từ chối được); chỉ D từ chối được lời mời của D.
const inv2 = (await as('authenticated', X, `select public.invite_family_member_by_email('d@x') id`)).rows[0].id;
await as('authenticated', X, `select public.decline_family_invite('${inv2}')`);
assert.equal((await db.query(`select status from family_invites where id = '${inv2}'`)).rows[0].status, 'pending', 'người mời tự từ chối hộ');
await as('authenticated', D, `select public.decline_family_invite('${inv2}')`);
assert.equal((await db.query(`select status from family_invites where id = '${inv2}'`)).rows[0].status, 'declined');
console.log('043 OK');

// 045: trước đó policy FOR ALL của 022 cho tự chèn lời mời giả gắn với bất kỳ ai.
await as('authenticated', X, `insert into family_invites (caregiver_id, invitee_id, token, expires_at, status)
                              values ('${X}', '${C}', 'DFOI-GIA', now() + interval '1 day', 'pending')`);
assert.equal((await as('authenticated', C, `select * from my_family_invites()`)).rows.length, 1, 'trước 045 lời mời giả lọt vào S11');
await db.exec(`delete from family_invites where token = 'DFOI-GIA'`);
await db.exec(mig('045_family_invites_lockdown.sql'));
await db.exec(mig('045_family_invites_lockdown.sql'));
await fails('authenticated', X, `insert into family_invites (caregiver_id, invitee_id, token, expires_at)
                                 values ('${X}', '${C}', 'DFOI-GIA', now() + interval '1 day')`, 'chèn lời mời gắn người khác');
await fails('authenticated', X, `insert into family_invites (caregiver_id, token, expires_at)
                                 values ('${A}', 'DFOI-GIA', now() + interval '1 day')`, 'chèn mã dưới tên người khác');
await fails('authenticated', X, `insert into family_invites (caregiver_id, token, expires_at)
                                 values ('${X}', 'DFOI-MAIMAI', now() + interval '10 years')`, 'mã sống mãi');
await fails('authenticated', X, `update family_invites set status = 'pending' where id = '${inv2}'`, 'mở lại lời mời đã từ chối');
await fails('authenticated', A, `update family_invites set token = 'DFOI-DOI'`, 'đổi token');
await fails('authenticated', A, `delete from family_invites`, 'xoá lời mời');
// App vẫn chạy: tạo mã chung (createInvite), đọc, thu hồi (revokeInvite); mời email qua RPC.
const code = (await as('authenticated', A, `insert into family_invites (caregiver_id, token, expires_at)
                                            values ('${A}', 'DFOI-MOI', now() + interval '1 day') returning id`)).rows[0].id;
assert.equal((await as('authenticated', A, `select * from family_invites where id = '${code}'`)).rows.length, 1);
await as('authenticated', A, `update family_invites set status = 'revoked' where id = '${code}'`);
assert.equal((await db.query(`select status from family_invites where id = '${code}'`)).rows[0].status, 'revoked');
assert.equal((await as('authenticated', X, `update family_invites set status = 'revoked' where id = '${code}' returning id`)).rows.length, 0,
  'thu hồi lời mời người khác');
const E = '00000000-0000-0000-0000-00000000000e';
await db.exec(`insert into public.users (id, email, full_name) values ('${E}', 'e@x', 'E');`);
await as('authenticated', A, `select public.invite_family_member_by_email('e@x')`);
assert.equal((await as('authenticated', E, `select * from my_family_invites()`)).rows.length, 1, 'mời email vẫn chạy');
console.log('045 OK');
