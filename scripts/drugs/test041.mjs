// Kiểm migrations/041 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   python scripts/drugs/build.py
//   cd scripts/drugs && npm install --no-save @electric-sql/pglite@0.5.8 && node --max-old-space-size=4096 test041.mjs
// Biến môi trường (tuỳ chọn):
//   DAV_PARTS  thư mục part (mặc định C:\Users\acer\Downloads\dav-drugs-041)
//   DAV_JSON   bản dump DAV để so từng trường (mặc định đường dẫn của build.py; thiếu thì bỏ qua)
//   MONO_JSON  chuyên luận [{id, active_ingredient_name, …}] để kiểm find_drugs nối hoạt chất
//              (thiếu thì chỉ kiểm tìm thấy thuốc)
import { PGlite } from '@electric-sql/pglite';
import { pg_trgm } from '@electric-sql/pglite/contrib/pg_trgm';
import { unaccent } from '@electric-sql/pglite/contrib/unaccent';
import { readFileSync, readdirSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import assert from 'node:assert/strict';

const PARTS = process.env.DAV_PARTS ?? 'C:\\Users\\acer\\Downloads\\dav-drugs-041';
const DAV = process.env.DAV_JSON ?? 'C:\\Users\\acer\\Downloads\\DAV_Vietnam_Drugs_55005\\DAV_Vietnam_Drugs_55005.json';
const MONO = process.env.MONO_JSON ?? 'D:\\Claudecode-android\\ai-rag-wip\\mono.json';
const mig = f => readFileSync(new URL(`../../migrations/${f}`, import.meta.url), 'utf8');
const m041 = mig('041_replace_commercial_drugs.sql');
const parts = readdirSync(PARTS).filter(f => /^041_data_part\d+\.sql$/.test(f)).sort();
assert.ok(parts.length > 1, `không thấy part trong ${PARTS}`);

const notices = [];
const db = await PGlite.create({ extensions: { pg_trgm, unaccent } });
const exec = sql => db.exec(sql, { onNotice: n => notices.push(n.message) });
const one = async (sql, params) => (await db.query(sql, params)).rows[0];
async function as(role, sql, params) {
  await db.exec(`begin; set local role ${role};`);
  try { return await db.query(sql, params); } finally { await db.exec('rollback;'); }
}

// Như Supabase: hai role, schema extensions, mặc định cấp mọi quyền trên bảng mới cho anon /
// authenticated (041 phải tự thu lại ở bảng nạp). Bảng theo database/schema.sql.
await db.exec(`
  create schema if not exists extensions;
  create role anon nologin; create role authenticated nologin;
  grant usage on schema public, extensions to anon, authenticated;
  alter default privileges in schema public grant all on tables to anon, authenticated;
  alter default privileges in schema public grant execute on functions to anon, authenticated;
  create table public.clinical_monographs (
    id uuid primary key default gen_random_uuid(),
    active_ingredient_name varchar not null unique,
    pharmacological_class varchar,
    indications text, contraindications text, side_effects text, interactions text,
    created_at timestamptz default now());
  create table public.commercial_drugs (
    id uuid not null default gen_random_uuid(),
    monograph_id uuid, ten_thuoc character varying not null, hoat_chat_chinh character varying,
    dang_bao_che character varying, duong_dung character varying, dong_goi character varying,
    ham_luong character varying, tieu_chuan character varying, tuoi_tho character varying,
    ghi_chu character varying, so_dang_ky character varying, so_dang_ky_cu character varying,
    so_quyet_dinh character varying, ngay_cap_so_dang_ky timestamptz, cong_ty_dang_ky character varying,
    nuoc_dang_ky character varying, cong_ty_san_xuat character varying, nuoc_san_xuat character varying,
    phan_loai_thuoc_enum integer, is_active boolean default true, is_da_rut_so_dang_ky boolean default false,
    created_at timestamptz default current_timestamp, dia_chi_dang_ky character varying,
    dia_chi_san_xuat character varying, dot_cap character varying, is_duoc_phep boolean default false,
    is_het_han boolean default false, ma_so_ho_so_gia_han character varying,
    ngay_gia_han_so_dang_ky timestamptz, ngay_het_han_so_dang_ky timestamptz, ngay_tiep_nhan_hs_gia_han timestamptz,
    constraint commercial_drugs_pkey primary key (id),
    constraint commercial_drugs_monograph_id_fkey foreign key (monograph_id) references public.clinical_monographs(id));
  create table public.medication_plans (
    id uuid primary key default gen_random_uuid(),
    commercial_drug_id uuid,
    dosage character varying not null default '1 viên',
    constraint medication_plans_commercial_drug_id_fkey foreign key (commercial_drug_id) references public.commercial_drugs(id));
  -- Bảng cũ nhập qua Excel: số đăng ký dạng số mũ.
  insert into public.commercial_drugs (ten_thuoc, hoat_chat_chinh, so_dang_ky) values
    ('Augmentin 1g', 'Amoxicillin; Acid clavulanic', '8.9311E+11'),
    ('Panadol', 'Paracetamol 500mg', '8.9311E+11'),
    ('Thuốc cũ', null, 'VD-1-11');`);
const monoLoaded = existsSync(MONO);
if (monoLoaded)
  await db.query(`insert into public.clinical_monographs (id, active_ingredient_name, pharmacological_class, contraindications)
    select * from jsonb_to_recordset($1::jsonb) as t(id uuid, active_ingredient_name varchar, pharmacological_class varchar, contraindications text)`,
    [readFileSync(MONO, 'utf8')]);
await db.exec(mig('025_ai_drug_lookup.sql'));
await db.exec(mig('026_find_drugs_matching.sql'));

const count = async () => (await one('select count(*)::int n from public.commercial_drugs')).n;
const staging = async () => (await one("select to_regclass('public.commercial_drugs_import') is not null s")).s;

// BƯỚC 1 — chạy cả file hai lần: BƯỚC 3 thấy bảng nạp rỗng thì chỉ báo.
await exec(m041);
await exec(m041);
assert.equal(await count(), 3, 'bảng cũ chưa bị đụng');
assert.ok(await staging());
assert.ok(notices.some(n => n.includes('bảng nạp đang rỗng')), 'NOTICE khi bảng nạp rỗng');
for (const role of ['anon', 'authenticated'])
  for (const t of ['commercial_drugs_import', 'commercial_drugs_import_parts'])
    await assert.rejects(as(role, `select count(*) from public.${t}`), /permission denied/, `${role} ${t}`);
assert.ok((await one("select relrowsecurity r from pg_class where oid = 'public.commercial_drugs_import'::regclass")).r);

// BƯỚC 2 — thiếu phần cuối thì BƯỚC 3 từ chối và nói thiếu phần nào.
let t0 = Date.now();
for (const f of parts.slice(0, -1)) await exec(readFileSync(join(PARTS, f), 'utf8'));
const last = parts.at(-1).match(/part(\d+)/)[1];
await assert.rejects(exec(m041), new RegExp(`thiếu phần: ${last}`));
assert.equal(await count(), 3, 'thiếu phần → bảng cũ còn nguyên');
await exec(readFileSync(join(PARTS, parts.at(-1)), 'utf8'));
await exec(readFileSync(join(PARTS, parts[2]), 'utf8')); // chạy lại một phần: không nhân đôi
const loaded = (await one('select count(*)::int n, (select max(rows_total) from public.commercial_drugs_import_parts) e from public.commercial_drugs_import'));
console.log(`nạp ${parts.length} phần: ${loaded.n} dòng (${Date.now() - t0} ms)`);
assert.equal(loaded.n, loaded.e);

// Khoá ngoại: một kế hoạch thuốc trỏ vào bảng cũ → từ chối, không đụng gì.
await db.exec("insert into public.medication_plans (commercial_drug_id) select id from public.commercial_drugs where ten_thuoc = 'Panadol'");
await assert.rejects(exec(m041), /có 1 kế hoạch thuốc/);
assert.equal(await count(), 3, 'khoá ngoại → bảng cũ còn nguyên');
assert.equal((await one('select count(*)::int n from public.medication_plans where commercial_drug_id is not null')).n, 1, 'không tự null');
await db.exec('delete from public.medication_plans');

// BƯỚC 3
t0 = Date.now();
await exec(m041);
console.log(`BƯỚC 3: ${Date.now() - t0} ms`);
const n = await count();
assert.equal(n, loaded.e, 'đủ số dòng của bản build');
assert.ok(!(await staging()), 'bảng nạp đã bỏ');
assert.equal((await one("select to_regclass('public.commercial_drugs_import_parts') r")).r, null);
const stats = await one(`select count(dav_id)::int dav, count(distinct dav_id)::int dav_u,
    count(*) filter (where so_dang_ky ilike '%e+%')::int so_mu,
    count(*) - count(distinct so_dang_ky) as sdk_trung,
    count(*) filter (where ten_thuoc is distinct from normalize(ten_thuoc, nfc)
                        or hoat_chat_chinh is distinct from normalize(hoat_chat_chinh, nfc)
                        or cong_ty_san_xuat is distinct from normalize(cong_ty_san_xuat, nfc))::int nfd,
    count(*) filter (where monograph_id is not null or ghi_chu is not null or duong_dung is not null)::int not_null,
    count(*) filter (where is_active is null or is_het_han is null or is_da_rut_so_dang_ky is null or is_duoc_phep is null)::int null_flags,
    count(url_huong_dan_su_dung)::int hdsd, count(url_nhan)::int nhan,
    count(*) filter (where ten_thuoc = 'Thuốc cũ')::int old
  from public.commercial_drugs`);
console.log('sau BƯỚC 3:', n, 'dòng', stats);
assert.equal(stats.dav, n); assert.equal(stats.dav_u, n);
assert.equal(stats.so_mu, 0, 'không còn số đăng ký dạng số mũ');
assert.equal(Number(stats.sdk_trung), 121, '121 số đăng ký trùng được giữ');
assert.equal(stats.nfd, 0, 'mọi chuỗi đã NFC');
assert.equal(stats.not_null, 0);
assert.equal(stats.null_flags, 0);
assert.equal(stats.old, 0, 'dòng cũ đã xoá');
const v = await one(`select ten_thuoc, so_dang_ky, hoat_chat_chinh, ham_luong, so_quyet_dinh, dot_cap, cong_ty_dang_ky,
    nuoc_san_xuat, phan_loai_thuoc_enum, is_het_han, ngay_cap_so_dang_ky = '2026-09-18T00:00:00+07:00' ngay_ok,
    ngay_het_han_so_dang_ky = '2029-09-18T00:00:00+07:00' het_ok, so_dang_ky_cu
  from public.commercial_drugs where dav_id = 65564`);
assert.deepEqual(v, { ten_thuoc: 'Venclexta', so_dang_ky: '539110203326', hoat_chat_chinh: 'Venetoclax', ham_luong: '10mg',
  so_quyet_dinh: '798/QĐ-QLD', dot_cap: '130', cong_ty_dang_ky: 'Zuellig Pharma Pte. Ltd.', nuoc_san_xuat: 'Ireland',
  phan_loai_thuoc_enum: 2, is_het_han: false, ngay_ok: true, het_ok: true, so_dang_ky_cu: null });

// So từng trường với bản dump gốc: mọi bản ghi có \ hoặc ' hoặc xuống dòng, và cứ 97 bản ghi một.
if (existsSync(DAV)) {
  const nfc = s => (s == null ? null : s.normalize('NFC').replaceAll('\0', '').trim() || null);
  const src = JSON.parse(readFileSync(DAV, 'utf8'));
  const pick = src.filter((r, i) => i % 97 === 0 || /[\\'\n]/.test(JSON.stringify([r.tenThuoc, r.thongTinThuocCoBan, r.congTyDangKy, r.congTySanXuat, r.thongTinTaiLieu])));
  const rows = (await db.query(`select dav_id, ten_thuoc, hoat_chat_chinh, dong_goi, ham_luong, so_dang_ky, dia_chi_dang_ky,
      dia_chi_san_xuat, url_huong_dan_su_dung, url_nhan from public.commercial_drugs where dav_id = any($1::int[])`,
    [pick.map(r => r.id)])).rows;
  const byId = new Map(rows.map(r => [r.dav_id, r]));
  for (const r of pick) {
    const d = byId.get(r.id);
    assert.ok(d, `thiếu dav_id ${r.id}`);
    assert.deepEqual(d, {
      dav_id: r.id, ten_thuoc: nfc(r.tenThuoc), hoat_chat_chinh: nfc(r.thongTinThuocCoBan.hoatChatChinh),
      dong_goi: nfc(r.thongTinThuocCoBan.dongGoi), ham_luong: nfc(r.thongTinThuocCoBan.hamLuong),
      so_dang_ky: nfc(r.soDangKy), dia_chi_dang_ky: nfc(r.congTyDangKy.diaChiDangKy),
      dia_chi_san_xuat: nfc(r.congTySanXuat.diaChiSanXuat),
      url_huong_dan_su_dung: nfc(r.thongTinTaiLieu.urlHuongDanSuDung), url_nhan: nfc(r.thongTinTaiLieu.urlNhan),
    }, `dav_id ${r.id}`);
  }
  console.log(`so với bản dump: ${pick.length} bản ghi khớp từng trường (${src.length} trong dump)`);
} else console.log(`BỎ QUA so với bản dump: không có ${DAV}`);

// Trợ lý vẫn tra được trên dữ liệu mới.
const found = (await as('authenticated', 'select public.find_drugs($1::text[]) j', [['Amoxicillin', 'Augmentin', 'Panadol']])).rows[0].j;
for (const it of found)
  console.log(it.query.padEnd(12), it.match.padEnd(10), (it.product?.ten_thuoc ?? '').padEnd(28), it.product?.so_dang_ky ?? '',
    '|', it.monographs.map(m => m.active_ingredient_name).join(' | '));
const by = Object.fromEntries(found.map(i => [i.query, i]));
assert.equal(by['Augmentin'].match, 'product'); assert.match(by['Augmentin'].product.ten_thuoc, /augmentin/i);
assert.equal(by['Panadol'].match, 'product'); assert.match(by['Panadol'].product.ten_thuoc, /panadol/i);
for (const q of ['Augmentin', 'Panadol']) assert.doesNotMatch(by[q].product.so_dang_ky, /E\+/i);
if (monoLoaded) {
  const monos = q => by[q].monographs.map(m => m.active_ingredient_name);
  assert.equal(by['Amoxicillin'].match, 'ingredient'); assert.deepEqual(monos('Amoxicillin'), ['Amoxicilin']);
  assert.deepEqual(monos('Augmentin'), ['Amoxicilin', 'Kali clavulanat']);
  assert.deepEqual(monos('Panadol'), ['Paracetamol']);
} else console.log(`BỎ QUA nối chuyên luận: không có ${MONO}`);

// Chạy lại sau khi đã thay: không làm gì, không tạo lại bảng nạp.
notices.length = 0;
await exec(m041);
assert.equal(await count(), n);
assert.ok(!(await staging()), 'không tạo lại bảng nạp');
assert.ok(notices.some(nt => nt.includes('đã được thay từ trước')));

console.log(`041 OK (${n} thuốc)`);
