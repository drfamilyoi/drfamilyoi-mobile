-- 041 · Thay toàn bộ commercial_drugs bằng bản dump DAV (Cục Quản lý Dược) ngày 03/10/2026.
--
-- VÌ SAO CẦN
-- Bảng cũ (54 387 dòng) nhập qua Excel: 24 297 dòng có so_dang_ky bị Excel đổi thành số mũ
-- ("8.9311E+11") — mất hẳn số đăng ký thật, không tra ngược được. Bản dump mới lấy thẳng từ
-- API của DAV (55 005 thuốc), các trường khớp 1:1 với cột của bảng, số đăng ký là chuỗi.
--
-- THAY ĐỔI
--   · Giữ nguyên mọi cột cũ (tên, kiểu) — find_drugs/drug_key/monograph_names (025/026) và
--     job nhắc thuốc (008) đọc chúng.
--   · Thêm dav_id (id của DAV, unique). Không lấy hai trường tệp đính kèm của DAV (urlHuongDanSuDung,
--     urlNhan): đó là JSON đường dẫn tương đối trên máy chủ DAV, không mở được.
--   · Mọi dòng mang uuid MỚI. monograph_id và ghi_chu để null như cũ (monograph_id vốn rỗng ở
--     mọi dòng; hoạt chất nối tới chuyên luận qua hoat_chat_chinh, xem 026).
--   · 121 số đăng ký trùng trong DAV (khác id) — giữ đủ, dav_id mới là khoá.
--
-- KHOÁ NGOẠI
-- medication_plans.commercial_drug_id trỏ vào commercial_drugs(id). Thay hết dòng = đổi hết
-- uuid, nên BƯỚC 3 TỪ CHỐI chạy nếu còn kế hoạch thuốc nào trỏ vào bảng này — không tự xoá,
-- không tự null. (Không có bước này thì khoá ngoại cũng chặn lệnh delete, chỉ là lỗi khó đọc.)
--
-- CÁCH CHẠY (Supabase SQL editor) — dữ liệu ~55 nghìn dòng quá lớn cho một lần dán:
--   VÌ SAO CHẠY HAI LẦN: dữ liệu phải có chỗ nằm (bảng nạp) TRƯỚC khi nạp, và chỉ thay bảng SAU khi
--   nạp đủ. Cùng một file tự biết đang ở bước nào, nên chỉ cần chạy lại, không phải sửa gì.
--   BƯỚC 1  chạy file này: thêm cột dav_id, tạo hai bảng nạp tạm. (BƯỚC 3 ở cuối file thấy bảng nạp
--           rỗng thì chỉ báo NOTICE, không làm gì.)
--   BƯỚC 2  python scripts/drugs/load.py (nạp qua REST, xem đầu file đó) — HOẶC sinh dữ liệu trên
--           máy rồi chạy LẦN LƯỢT từng file 041_data_partNN.sql:
--             python scripts/drugs/build.py
--           → C:\Users\acer\Downloads\dav-drugs-041\041_data_part01.sql … (mỗi file ≤ 3 MB).
--           Thứ tự nào cũng được, chạy lại một phần cũng được (on conflict do nothing).
--   BƯỚC 3  chạy lại CẢ file này: BƯỚC 1 không làm gì nữa; BƯỚC 3 kiểm đủ phần, kiểm khoá
--           ngoại, rồi trong MỘT transaction: xoá bảng cũ, chép từ bảng nạp, bỏ bảng nạp.
--           Thiếu phần nào thì báo phần nào và không đụng tới commercial_drugs.
-- Chạy lại sau khi đã thay xong: không làm gì (bảng đã có dav_id ở mọi dòng thì BƯỚC 1 không
-- tạo lại bảng nạp). Lần làm mới sau với bản dump mới: viết migration mới.
--
-- HỆ QUẢ CHO CODE
-- Không cần deploy lại BE hay app. Ai đã lưu uuid của commercial_drugs ở đâu khác ngoài DB
-- (cache, ghi chú test) thì uuid đó hết hiệu lực. Dữ liệu thuốc KHÔNG commit.
-- Kiểm cả quy trình trên PGlite (không đụng Supabase): scripts/drugs/test041.mjs.


-- =========================================================================================
-- BƯỚC 1 (chạy trước) — cột mới + bảng nạp tạm
-- =========================================================================================
begin;

alter table public.commercial_drugs add column if not exists dav_id integer;
-- Bảng thật có độ dài varchar (schema.sql không ghi). ham_luong(1000) thiếu cho đúng một thuốc:
-- Prevenar 20 (dav_id 61168, 1 225 ký tự — liệt kê 20 tuýp huyết thanh). Nới như hoat_chat_chinh;
-- nới varchar không viết lại bảng. Mọi cột khác vừa giới hạn trên bảng thật (kiểm 05/10/2026).
alter table public.commercial_drugs alter column ham_luong type character varying(2000);
create unique index if not exists commercial_drugs_dav_id_key on public.commercial_drugs (dav_id);

-- Chỉ tạo bảng nạp khi bảng chính chưa được thay (còn dòng chưa có dav_id, hoặc rỗng).
do $$
begin
  if exists (select 1 from public.commercial_drugs where dav_id is null)
     or not exists (select 1 from public.commercial_drugs) then
    create table if not exists public.commercial_drugs_import (
      dav_id                    integer primary key,
      ten_thuoc                 character varying not null,
      hoat_chat_chinh           character varying,
      dang_bao_che              character varying,
      duong_dung                character varying,
      dong_goi                  character varying,
      ham_luong                 character varying,
      tieu_chuan                character varying,
      tuoi_tho                  character varying,
      so_dang_ky                character varying,
      so_dang_ky_cu             character varying,
      so_quyet_dinh             character varying,
      ngay_cap_so_dang_ky       timestamp with time zone,
      cong_ty_dang_ky           character varying,
      nuoc_dang_ky              character varying,
      dia_chi_dang_ky           character varying,
      cong_ty_san_xuat          character varying,
      nuoc_san_xuat             character varying,
      dia_chi_san_xuat          character varying,
      phan_loai_thuoc_enum      integer,
      is_active                 boolean,
      is_da_rut_so_dang_ky      boolean,
      is_duoc_phep              boolean,
      is_het_han                boolean,
      dot_cap                   character varying,
      ma_so_ho_so_gia_han       character varying,
      ngay_gia_han_so_dang_ky   timestamp with time zone,
      ngay_het_han_so_dang_ky   timestamp with time zone,
      ngay_tiep_nhan_hs_gia_han timestamp with time zone
    );
    -- Mỗi file part ghi một dòng: BƯỚC 3 biết đã nạp đủ chưa.
    create table if not exists public.commercial_drugs_import_parts (
      part        integer primary key,
      parts_total integer not null,
      rows_total  integer not null
    );
    -- Bảng tạm nằm ở schema public: Supabase mặc định cấp quyền cho anon/authenticated qua
    -- PostgREST. Thu hết, bật RLS không policy — chỉ SQL editor / service_role đụng được.
    revoke all on public.commercial_drugs_import, public.commercial_drugs_import_parts
      from public, anon, authenticated;
    alter table public.commercial_drugs_import enable row level security;
    alter table public.commercial_drugs_import_parts enable row level security;
  end if;
end $$;

commit;


-- =========================================================================================
-- BƯỚC 2 — chạy từng file 041_data_partNN.sql (sinh bằng scripts/drugs/build.py)
-- =========================================================================================
-- Cách nhanh hơn: python scripts/drugs/load.py (cần SUPABASE_URL + SUPABASE_SECRET_KEY) nạp thẳng
-- qua REST, không cần dán file nào. Dùng một trong hai cách, đừng trộn.


-- =========================================================================================
-- BƯỚC 3 (chạy sau khi nạp dữ liệu) — thay bảng, trọn một lần
-- =========================================================================================
-- Không bọc begin/commit: một khối DO là một câu lệnh, chạy trọn hoặc không gì cả. Lỗi giữa
-- chừng thì Postgres tự rollback, không để lại transaction treo trong SQL editor.

do $$
declare
  n_rows    integer;
  n_parts   integer;
  exp_parts integer;
  exp_rows  integer;
  missing   text;
  n_plans   integer;
begin
  if to_regclass('public.commercial_drugs_import') is null then
    raise notice '041: không có bảng nạp — commercial_drugs đã được thay từ trước, không làm gì.';
    return;
  end if;

  select count(*) into n_rows from public.commercial_drugs_import;
  if n_rows = 0 then
    raise notice '041: bảng nạp đang rỗng — mới xong BƯỚC 1. Chạy các file 041_data_partNN.sql rồi chạy lại file này.';
    return;
  end if;

  select count(*), max(parts_total), max(rows_total)
    into n_parts, exp_parts, exp_rows
    from public.commercial_drugs_import_parts;
  select string_agg(lpad(g::text, 2, '0'), ', ' order by g) into missing
    from generate_series(1, coalesce(exp_parts, 0)) g
   where g not in (select part from public.commercial_drugs_import_parts);
  if missing is not null or exp_rows is null or n_rows <> exp_rows then
    raise exception '041: chưa nạp đủ dữ liệu — có % dòng / % dòng; thiếu phần: %. Chạy các file 041_data_part<số>.sql còn thiếu rồi chạy lại file này. commercial_drugs chưa bị đụng tới.',
      n_rows, exp_rows, coalesce(missing, '(không rõ — các phần là của hai lần build khác nhau? xoá hai bảng commercial_drugs_import* rồi làm lại từ BƯỚC 1)');
  end if;
  if n_rows < 50000 then
    raise exception '041: bảng nạp chỉ có % dòng (cần ≥ 50 000) — bản dump DAV có vẻ không đầy đủ. commercial_drugs chưa bị đụng tới.', n_rows;
  end if;

  select count(*) into n_plans from public.medication_plans where commercial_drug_id is not null;
  if n_plans > 0 then
    raise exception '041: có % kế hoạch thuốc (medication_plans.commercial_drug_id) đang trỏ vào commercial_drugs. Thay bảng sẽ đổi hết uuid nên không chạy. Ghi lại so_dang_ky/ten_thuoc của các thuốc đó (select p.id, d.so_dang_ky, d.ten_thuoc from medication_plans p join commercial_drugs d on d.id = p.commercial_drug_id), đặt commercial_drug_id = null cho các dòng đó, chạy lại file này, rồi nối lại theo dav_id/so_dang_ky mới. commercial_drugs chưa bị đụng tới.',
      n_plans;
  end if;

  delete from public.commercial_drugs;

  insert into public.commercial_drugs (
    dav_id, ten_thuoc, hoat_chat_chinh, dang_bao_che, duong_dung, dong_goi, ham_luong,
    tieu_chuan, tuoi_tho, so_dang_ky, so_dang_ky_cu, so_quyet_dinh, ngay_cap_so_dang_ky,
    cong_ty_dang_ky, nuoc_dang_ky, dia_chi_dang_ky, cong_ty_san_xuat, nuoc_san_xuat,
    dia_chi_san_xuat, phan_loai_thuoc_enum, is_active, is_da_rut_so_dang_ky, is_duoc_phep,
    is_het_han, dot_cap, ma_so_ho_so_gia_han, ngay_gia_han_so_dang_ky, ngay_het_han_so_dang_ky,
    ngay_tiep_nhan_hs_gia_han)
  select
    dav_id, ten_thuoc, hoat_chat_chinh, dang_bao_che, duong_dung, dong_goi, ham_luong,
    tieu_chuan, tuoi_tho, so_dang_ky, so_dang_ky_cu, so_quyet_dinh, ngay_cap_so_dang_ky,
    cong_ty_dang_ky, nuoc_dang_ky, dia_chi_dang_ky, cong_ty_san_xuat, nuoc_san_xuat,
    dia_chi_san_xuat, phan_loai_thuoc_enum, coalesce(is_active, true),
    coalesce(is_da_rut_so_dang_ky, false), coalesce(is_duoc_phep, false),
    coalesce(is_het_han, false), dot_cap, ma_so_ho_so_gia_han, ngay_gia_han_so_dang_ky,
    ngay_het_han_so_dang_ky, ngay_tiep_nhan_hs_gia_han
  from public.commercial_drugs_import
  order by dav_id;

  drop table public.commercial_drugs_import;
  drop table public.commercial_drugs_import_parts;
  raise notice '041: đã thay commercial_drugs bằng % thuốc của DAV.', n_rows;
end $$;


analyze public.commercial_drugs;

-- ---------------------------------------------------------------------------
-- Kiểm tra (sau BƯỚC 3).
--
-- 1. Đủ dòng, mọi dòng có dav_id, không còn số đăng ký dạng số mũ:
--   select count(*) as n, count(dav_id) as co_dav_id,
--          count(*) filter (where so_dang_ky ilike '%e+%') as so_mu,
--          count(distinct so_dang_ky) as sdk_khac_nhau
--     from public.commercial_drugs;
--   → n = co_dav_id = 55005 (số build.py in ra), so_mu = 0, sdk_khac_nhau = n − 121
--
-- 2. Bảng nạp đã bỏ:
--   select to_regclass('public.commercial_drugs_import'), to_regclass('public.commercial_drugs_import_parts');
--   → null, null
--
-- 3. Trợ lý vẫn tra được (như kiểm tra 2 của 025, thay <uid>):
--   begin;
--   set local role authenticated;
--   set local request.jwt.claims = '{"sub": "<uid>", "role": "authenticated"}';
--   select q->>'query', q->>'match', q->'product'->>'ten_thuoc', q->'product'->>'so_dang_ky',
--          jsonb_path_query_array(q->'monographs', '$[*].active_ingredient_name')
--     from jsonb_array_elements(public.find_drugs(array['Amoxicillin', 'Augmentin', 'Panadol'])) q;
--   → Augmentin: product, monographs [Amoxicilin, Kali clavulanat]; Panadol: [Paracetamol]
--   rollback;
