// Kiểm 065 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/consultations && npm install --no-save @electric-sql/pglite@0.5.8 && node test065.mjs
// Bảng nền dựng đúng dạng hosted ngày 12/10/2026 (sau 063/064): chat_messages/reports cột nullable,
// reports còn quyền của anon/authenticated, users có rating_avg/rating_count/deleted_at.
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const sql065 = readFileSync(new URL('../../migrations/065_consultation_workspace.sql', import.meta.url), 'utf8');
const db = await PGlite.create();
const PAT = '00000000-0000-0000-0000-00000000000a', OTHER = '00000000-0000-0000-0000-00000000000b',
      PH = '00000000-0000-0000-0000-0000000000a1', PH2 = '00000000-0000-0000-0000-0000000000a2',
      ADM = '00000000-0000-0000-0000-0000000000ad',
      S1 = '10000000-0000-0000-0000-000000000001', S2 = '10000000-0000-0000-0000-000000000002',
      S3 = '10000000-0000-0000-0000-000000000003', S4 = '10000000-0000-0000-0000-000000000004',
      PH3 = '00000000-0000-0000-0000-0000000000a3',
      M1 = '20000000-0000-0000-0000-000000000001', M2 = '20000000-0000-0000-0000-000000000002',
      M3 = '20000000-0000-0000-0000-000000000003', MX = '20000000-0000-0000-0000-0000000000ff';

await db.exec(`
  create role anon; create role authenticated; create role service_role bypassrls;
  create function public.uuid_generate_v4() returns uuid language sql as $$ select gen_random_uuid() $$;
  grant usage on schema public to anon, authenticated, service_role;
  create table public.users (id uuid primary key, email varchar not null unique, full_name varchar not null,
    role varchar default 'PATIENT', fcm_token varchar, deleted_at timestamptz,
    rating_avg numeric default 0.0, rating_count integer default 0);
  create table public.consultation_sessions (id uuid primary key default uuid_generate_v4(),
    patient_id uuid not null references public.users(id), pharmacist_id uuid not null references public.users(id),
    topic varchar, status varchar not null default 'PENDING', rating integer check (rating >= 1 and rating <= 5),
    feedback text, created_at timestamptz not null default now(), ended_at timestamptz, cancelled_by uuid,
    cancellation_reason text, accepted_at timestamptz, ended_by uuid references public.users(id), request_note text);
  create table public.chat_messages (id uuid primary key default uuid_generate_v4(),
    session_id uuid references public.consultation_sessions(id) on delete cascade,
    sender_id uuid references public.users(id) on delete cascade, message_type varchar default 'TEXT',
    content text not null, is_read boolean default false, created_at timestamptz default current_timestamp);
  create table public.reports (id uuid primary key default uuid_generate_v4(),
    reporter_id uuid references public.users(id) on delete cascade,
    session_id uuid references public.consultation_sessions(id) on delete set null,
    reason text not null, status varchar default 'PENDING', admin_notes text,
    created_at timestamptz default current_timestamp, topic text, reference text);
  alter table public.consultation_sessions enable row level security;
  alter table public.chat_messages enable row level security;
  alter table public.reports enable row level security;
  grant all on public.reports to anon, authenticated;
  insert into public.users (id, email, full_name, role, fcm_token) values
    ('${PAT}', 'pat@x', 'Nguyễn Thị Lan', 'PATIENT', 'tok-pat'), ('${OTHER}', 'o@x', 'Trần B', 'PATIENT', null),
    ('${PH}', 'ph@x', 'DS Hoàng Mai', 'PHARMACIST', 'tok-ph'), ('${PH2}', 'ph2@x', 'DS Khác', 'PHARMACIST', null),
    ('${ADM}', 'adm@x', 'Admin', 'ADMIN', null), ('${PH3}', 'ph3@x', 'DS Cũ', 'PHARMACIST', null);
  -- đánh giá có từ trước 065: rated_at null, users.rating_count còn 0
  insert into public.consultation_sessions (id, patient_id, pharmacist_id, topic, status, rating, ended_at) values
    ('${S4}', '${OTHER}', '${PH3}', 'Cũ', 'COMPLETED', 3, now() - interval '3 days');
  insert into public.consultation_sessions (id, patient_id, pharmacist_id, topic, status, accepted_at, request_note) values
    ('${S1}', '${PAT}', '${PH}', 'Tương tác thuốc', 'ACTIVE', now(), 'Đang uống Metformin'),
    ('${S2}', '${PAT}', '${PH}', 'Huyết áp', 'PENDING', null, null),
    ('${S3}', '${OTHER}', '${PH}', 'Khác', 'ACTIVE', now(), null);
`);

const one = async (q, p = []) => (await db.query(q, p)).rows[0];
const call = async (fn, args) => {
  const ph = args.map((_, i) => `$${i + 1}`).join(', ');
  return (await one(`select public.${fn}(${ph}) as r`, args)).r;
};
const fails = async (fn, args, prefix) => {
  await assert.rejects(call(fn, args), e => {
    assert.ok(e.message.startsWith(prefix), `${fn}: "${e.message}" should start with "${prefix}"`);
    return true;
  });
};

for (const run of [1, 2]) await db.exec(sql065); // chạy lại được
assert.deepEqual(await one(`select rating_avg::text a, rating_count c from users where id = $1`, [PH3]), { a: '3.00', c: 1 });
assert.equal((await call('pharmacist_reviews', [PH3, 20, 0])).items[0].sessionId, S4); // rated_at đã được gán

// --- chat ---
await fails('consult_send_message', [OTHER, S1, M1, 'xin chào'], 'forbidden:');
await fails('consult_send_message', [PAT, S1, M1, '   '], 'invalid:');
await fails('consult_send_message', [PAT, S2, M1, 'chưa nhận'], 'conflict:'); // PENDING
let r = await call('consult_send_message', [PAT, S1, M1, ' Chào dược sĩ ']);
assert.equal(r.created, true);
assert.equal(r.message.content, 'Chào dược sĩ');
assert.equal(r.recipientToken, 'tok-ph');
assert.equal(r.recipientRole, 'PHARMACIST');
assert.equal(r.senderName, 'Nguyễn Thị Lan');
r = await call('consult_send_message', [PAT, S1, M1, 'Chào dược sĩ']); // thử lại cùng id
assert.equal(r.created, false);
assert.equal(r.recipientToken, undefined); // không push lần hai
assert.equal((await one(`select count(*)::int n from chat_messages`)).n, 1);
await fails('consult_send_message', [PH, S1, M1, 'trùng id của người khác'], 'invalid:');
r = await call('consult_send_message', [PH, S1, M2, 'Chào cô Lan']);
assert.equal(r.recipientToken, 'tok-pat');
assert.equal(r.recipientRole, 'PATIENT');
await call('consult_send_message', [PAT, S1, M3, 'Cảm ơn']);
await call('consult_send_message', [OTHER, S3, MX, 'tin ở phiên khác']);

await fails('consult_messages', [OTHER, S1, null], 'forbidden:');
r = await call('consult_messages', [PH, S1, null]);
assert.equal(r.role, 'PHARMACIST');
assert.equal(r.session.patientName, 'Nguyễn Thị Lan');
assert.equal(r.session.requestNote, 'Đang uống Metformin');
assert.deepEqual(r.messages.map(m => m.id), [M1, M2, M3]);
const second = r.messages[1].createdAt;
r = await call('consult_messages', [PAT, S1, second]);
assert.equal(r.role, 'PATIENT');
assert.deepEqual(r.messages.map(m => m.id), [M1, M2, M3]); // lùi 5 giây: tin chèn trước, commit sau không bị bỏ sót
r = await call('consult_messages', [PAT, S1, new Date(Date.parse(second) + 10_000).toISOString()]);
assert.deepEqual(r.messages, []);

r = await call('consult_mine', [PH, 'ACTIVE']);
assert.deepEqual(r.map(s => s.id).sort(), [S1, S3].sort());
assert.deepEqual((await call('consult_mine', [PAT, 'ACTIVE'])).map(s => s.id), [S1]);
await fails('consult_mine', [PAT, 'PENDING'], 'invalid:');

// --- ghi chú ---
await fails('consult_note_get', [PAT, S1], 'forbidden:');
await fails('consult_note_get', [PH2, S1], 'forbidden:');
r = await call('consult_note_get', [PH, S1]);
assert.equal(r.content, null);
assert.equal(r.editable, true);
await fails('consult_note_save', [PH, S1, '  '], 'invalid:');
await fails('consult_note_save', [PAT, S1, 'không được'], 'forbidden:');
r = await call('consult_note_save', [PH, S1, 'S: lo tương tác']);
assert.equal(r.content, 'S: lo tương tác');
const firstSaved = r.updatedAt;
r = await call('consult_note_save', [PH, S1, 'S: lo tương tác\nP: đo HA 3 ngày']);
assert.equal(r.content, 'S: lo tương tác\nP: đo HA 3 ngày');
assert.notEqual(r.updatedAt, firstSaved);
assert.equal((await one(`select count(*)::int n from consultation_notes`)).n, 1);

// --- đánh giá trước khi xong ---
await fails('consult_rate', [PAT, S1, 5, null], 'conflict: PAY_001');

// --- kết thúc ---
await fails('consult_end', [OTHER, S1], 'forbidden:');
await fails('consult_end', [PAT, S2], 'conflict:'); // PENDING
r = await call('consult_end', [PAT, S1]);
assert.equal(r.ended, true);
assert.equal(r.session.status, 'COMPLETED');
assert.equal(r.session.endedBy, PAT);
assert.equal(r.recipientToken, 'tok-ph');
assert.equal(r.recipientRole, 'PHARMACIST');
r = await call('consult_end', [PH, S1]); // bên kia bấm sau
assert.equal(r.ended, false);
assert.equal(r.recipientToken, null);
assert.equal(r.session.endedBy, PAT);
await fails('consult_send_message', [PH, S1, '20000000-0000-0000-0000-000000000009', 'sau khi xong'], 'conflict:');
r = await call('consult_send_message', [PAT, S1, M1, 'Chào dược sĩ']); // thử lại tin cũ vẫn trả về, không lỗi
assert.equal(r.created, false);
r = await call('consult_note_get', [PH, S1]);
assert.equal(r.editable, false);
await fails('consult_note_save', [PH, S1, 'sửa sau khi xong'], 'conflict:');

// --- đánh giá ---
await fails('consult_rate', [PH, S1, 5, null], 'forbidden:');
await fails('consult_rate', [PAT, S1, 6, null], 'invalid:');
r = await call('consult_rate', [PAT, S1, 4, '  Rất dễ hiểu  ']);
assert.equal(Number(r.ratingAvg), 4);
assert.equal(r.ratingCount, 1);
let u = await one(`select rating_avg::text a, rating_count c from users where id = $1`, [PH]);
assert.deepEqual(u, { a: '4.00', c: 1 });
await fails('consult_rate', [PAT, S1, 5, null], 'conflict: already rated');
// phiên thứ hai: 4 và 5 → 4.50
await db.exec(`update consultation_sessions set status = 'COMPLETED', ended_at = now() where id = '${S3}'`);
await call('consult_rate', [OTHER, S3, 5, null]);
u = await one(`select rating_avg::text a, rating_count c from users where id = $1`, [PH]);
assert.deepEqual(u, { a: '4.50', c: 2 });

// --- trang đánh giá ---
await fails('pharmacist_reviews', [PAT, 20, 0], 'forbidden:');
await fails('pharmacist_reviews', [PH, 0, 0], 'invalid:');
r = await call('pharmacist_reviews', [PH, 20, 0]);
assert.equal(Number(r.ratingAvg), 4.5);
assert.equal(r.ratingCount, 2);
assert.deepEqual(r.histogram, { 1: 0, 2: 0, 3: 0, 4: 1, 5: 1 });
assert.deepEqual(r.items.map(i => i.patientFirstName), ['B', 'Lan']); // mới nhất trước, chỉ tên gọi
assert.equal(r.items[1].feedback, 'Rất dễ hiểu');
assert.equal(r.items[1].topic, 'Tương tác thuốc');
assert.equal((await call('pharmacist_reviews', [PH, 1, 1])).items.length, 1);
assert.equal((await call('pharmacist_reviews', [PH2, 20, 0])).ratingCount, 0);

// --- khiếu nại ---
const long = 'Dược sĩ trả lời chưa rõ ràng về liều dùng.';
await fails('submit_report', [PAT, 'CONSULTATION', 'quá ngắn', null, null], 'invalid:');
await fails('submit_report', [PAT, 'XYZ', long, null, null], 'invalid:');
await fails('submit_report', [PAT, 'CONSULTATION', long, null, [M1]], 'invalid:'); // đính kèm mà không gắn phiên
await fails('submit_report', [OTHER, 'CONSULTATION', long, S1, null], 'forbidden:'); // phiên của người khác
await fails('submit_report', [PAT, 'CONSULTATION', long, S1, [M1, MX]], 'invalid:'); // MX ở phiên khác
r = await call('submit_report', [PAT, 'CONSULTATION', long, S1, [M2, M1, M1]]);
assert.equal(r.reference, 'KN000001');
assert.equal(r.status, 'OPEN');
assert.equal(r.pharmacistName, 'DS Hoàng Mai');
assert.deepEqual(r.attachments.map(a => [a.id, a.from]), [[M1, 'PATIENT'], [M2, 'PHARMACIST']]);
const reportId = r.id;
r = await call('submit_report', [PAT, 'PAYMENT', 'Bị trừ tiền hai lần khi mua gói Gold.', null, null]);
assert.equal(r.reference, 'KN000002');
assert.deepEqual(r.attachments, []);
r = await call('my_reports', [PAT]);
assert.deepEqual(r.map(x => x.reference), ['KN000002', 'KN000001']);
assert.deepEqual(await call('my_reports', [OTHER]), []);
await db.exec(`update chat_messages set content = 'đã sửa' where id = '${M1}'`); // ảnh chụp không đổi theo
assert.equal((await call('my_reports', [PAT]))[1].attachments[0].content, 'Chào dược sĩ');

await fails('admin_update_report', [PH, reportId, 'RESOLVED', 'x'], 'forbidden:');
await fails('admin_update_report', [ADM, reportId, 'DONE', null], 'invalid:');
await fails('admin_update_report', [ADM, '30000000-0000-0000-0000-000000000000', 'RESOLVED', null], 'not found:');
r = await call('admin_update_report', [ADM, reportId, 'IN_PROGRESS', 'Đang xem lại hội thoại.']);
assert.equal(r.status, 'IN_PROGRESS');
assert.equal(r.adminNotes, 'Đang xem lại hội thoại.');
assert.equal(r.reporterToken, 'tok-pat');
r = await call('admin_update_report', [ADM, reportId, 'RESOLVED', null]); // null = giữ câu trả lời
assert.equal(r.adminNotes, 'Đang xem lại hội thoại.');

// --- quyền ---
const priv = await one(`select
    has_function_privilege('authenticated', 'public.consult_send_message(uuid,uuid,uuid,text)', 'EXECUTE') a,
    has_function_privilege('anon', 'public.my_reports(uuid)', 'EXECUTE') b,
    has_function_privilege('service_role', 'public.consult_rate(uuid,uuid,int,text)', 'EXECUTE') c,
    has_table_privilege('authenticated', 'public.reports', 'SELECT') d,
    has_column_privilege('authenticated', 'public.reports', 'reason', 'SELECT') e,
    has_table_privilege('authenticated', 'public.consultation_notes', 'SELECT') f`);
assert.deepEqual(priv, { a: false, b: false, c: true, d: false, e: false, f: false });

console.log('065 OK');
