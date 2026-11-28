// Sinh migrations/146_admin_units_data.sql (DFOI-479) từ danh mục hành chính 2 cấp sau 01/07/2025.
//   node scripts/address/build.mjs
// Nguồn: github.com/ThangLeQuoc/vietnamese-provinces-database (MIT), bản ghim bên dưới — mã theo
// Quyết định 19/2025/QĐ-TTg, cập nhật tới Nghị quyết 388/NQ-UBTVQH16 (Bắc Ninh thành thành phố, 09/2026).
// Đổi TAG để lấy bản mới; script dừng nếu số lượng lệch khỏi EXPECT (đối chiếu lại trước khi nạp).
import { writeFileSync } from 'node:fs';

const TAG = 'v5.2.0';
const SRC = `https://raw.githubusercontent.com/ThangLeQuoc/vietnamese-provinces-database/${TAG}/json/vn_only_simplified_json_generated_data_vn_units.json`;
const EXPECT = { provinces: 34, wards: 3321 };

const KINDS = ['Thành phố', 'Tỉnh', 'Phường', 'Xã', 'Đặc khu'];
function split(full) {
  const kind = KINDS.find(k => full.toLowerCase().startsWith(k.toLowerCase() + ' '));
  if (!kind) throw new Error(`không rõ loại đơn vị: ${full}`);
  const short = full.slice(kind.length + 1).trim();
  return { kind, short, name: `${kind} ${short}` }; // chuẩn hoá chữ hoa đầu ("xã Bắc Sơn" trong nguồn)
}
const q = s => `'${s.replaceAll("'", "''")}'`;

const units = await (await fetch(SRC)).json();
const provinces = units.map(p => ({ code: p.Code, ...split(p.FullName) }));
const wards = units.flatMap(p => p.Wards.map(w => {
  if (w.ProvinceCode !== p.Code) throw new Error(`xã ${w.Code} lệch tỉnh`);
  return { code: w.Code, province: p.Code, ...split(w.FullName) };
}));
if (provinces.length !== EXPECT.provinces || wards.length !== EXPECT.wards) {
  throw new Error(`số lượng lệch: ${provinces.length} tỉnh, ${wards.length} xã (chờ ${EXPECT.provinces}/${EXPECT.wards})`);
}
if (new Set(wards.map(w => w.code)).size !== wards.length) throw new Error('trùng mã xã');

const sql = `-- 146 · DFOI-479: dữ liệu cho 145 (${provinces.length} tỉnh/thành, ${wards.length} xã/phường/đặc khu).
-- SINH BỞI scripts/address/build.mjs — đừng sửa tay. Nguồn: ThangLeQuoc/vietnamese-provinces-database ${TAG}
-- (MIT; mã theo Quyết định 19/2025/QĐ-TTg; tới Nghị quyết 388/NQ-UBTVQH16), lấy ${new Date().toISOString().slice(0, 10)}.
-- Chạy sau 145. Chạy lại được (upsert theo mã; không xoá đơn vị cũ vì sổ địa chỉ có thể đang trỏ tới).
begin;

insert into public.admin_provinces (code, name, short_name, kind) values
${provinces.map(p => `  (${q(p.code)}, ${q(p.name)}, ${q(p.short)}, ${q(p.kind)})`).join(',\n')}
on conflict (code) do update set name = excluded.name, short_name = excluded.short_name, kind = excluded.kind;

insert into public.admin_wards (code, province_code, name, short_name, kind) values
${wards.map(w => `  (${q(w.code)}, ${q(w.province)}, ${q(w.name)}, ${q(w.short)}, ${q(w.kind)})`).join(',\n')}
on conflict (code) do update set province_code = excluded.province_code, name = excluded.name,
  short_name = excluded.short_name, kind = excluded.kind;

commit;

-- Kiểm: select (select count(*) from public.admin_provinces) tinh, (select count(*) from public.admin_wards) xa;
--   -- ${provinces.length} / ${wards.length}
`;
const out = new URL('../../migrations/146_admin_units_data.sql', import.meta.url);
writeFileSync(out, sql);
console.log(`ok: ${provinces.length} tỉnh, ${wards.length} xã → ${out.pathname}`);
