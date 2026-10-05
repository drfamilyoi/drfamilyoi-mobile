"""python -m unittest discover -s scripts/drugs -v"""
import contextlib
import io
import json
import tempfile
import unittest
import unicodedata
from pathlib import Path

import build


def record(**kw):
    """Một bản ghi DAV rút gọn, đúng hình dạng API (khối lồng + trường ngoài cùng luôn rỗng)."""
    base = {
        "dangBaoChe": None, "hoatChatChinh": None, "tenCongTyDangKy": None,  # ngoài cùng: luôn rỗng
        "isHetHan": False, "tenThuoc": "Venclexta", "soDangKy": "539110203326", "soDangKyCu": "",
        "thongTinDangKyThuoc": {
            "ngayCapSoDangKy": "2026-09-18T00:00:00+07:00", "ngayGiaHanSoDangKy": None,
            "ngayHetHanSoDangKy": "2029-09-18T00:00:00.123+07:00", "soQuyetDinh": "798/QĐ-QLD",
            "dotCap": "130"},
        "thongTinThuocCoBan": {
            "hoatChatChinh": "Venetoclax", "hamLuong": "10mg", "dangBaoChe": "Viên nén bao phim",
            "dongGoi": "Hộp 1 Túi x 1 vỉ x 14 viên", "tenDuongDung": None, "tieuChuan": "NSX",
            "tuoiTho": "24"},
        "thongTinTaiLieu": {"urlHuongDanSuDung": None, "urlNhan": '[{"duongDanTep":"TT89\\\\a.pdf"}]'},
        "congTySanXuat": {"tenCongTySanXuat": "AbbVie Ireland NL B.V", "diaChiSanXuat": "Manorhamilton Road Sligo",
                          "nuocSanXuat": "Ireland"},
        "congTyDangKy": {"tenCongTyDangKy": "Zuellig Pharma Pte. Ltd.", "diaChiDangKy": "15 Changi North Way",
                         "nuocDangKy": "Singapore"},
        "phanLoaiThuocEnum": 2, "ghiChu": None, "isActive": True, "isDaRutSoDangKy": None,
        "maSoHoSoGiaHan": None, "ngayTiepNhanHSGiaHan": "2025-01-02T10:11:12.5+07:00",
        "isDuocPhep": None, "isDeleted": False, "id": 65564,
    }
    base.update(kw)
    return base


class Mapping(unittest.TestCase):
    def test_nested_fields(self):
        r = build.to_row(record())
        self.assertEqual(list(r), build.COLUMN_NAMES)
        self.assertEqual(r["dav_id"], 65564)
        self.assertEqual(r["ten_thuoc"], "Venclexta")
        self.assertEqual(r["hoat_chat_chinh"], "Venetoclax")
        self.assertEqual(r["dang_bao_che"], "Viên nén bao phim")
        self.assertEqual(r["ham_luong"], "10mg")
        self.assertEqual(r["tieu_chuan"], "NSX")
        self.assertEqual(r["tuoi_tho"], "24")
        self.assertEqual(r["so_quyet_dinh"], "798/QĐ-QLD")
        self.assertEqual(r["dot_cap"], "130")
        self.assertEqual(r["cong_ty_dang_ky"], "Zuellig Pharma Pte. Ltd.")
        self.assertEqual(r["nuoc_dang_ky"], "Singapore")
        self.assertEqual(r["dia_chi_dang_ky"], "15 Changi North Way")
        self.assertEqual(r["cong_ty_san_xuat"], "AbbVie Ireland NL B.V")
        self.assertEqual(r["nuoc_san_xuat"], "Ireland")
        self.assertEqual(r["dia_chi_san_xuat"], "Manorhamilton Road Sligo")
        self.assertEqual(r["phan_loai_thuoc_enum"], 2)
        self.assertEqual(r["url_nhan"], '[{"duongDanTep":"TT89\\\\a.pdf"}]')
        self.assertIsNone(r["url_huong_dan_su_dung"])
        self.assertIsNone(r["duong_dung"])
        self.assertIsNone(r["so_dang_ky_cu"], "chuỗi rỗng → null")
        self.assertEqual(r["so_dang_ky"], "539110203326", "số đăng ký giữ nguyên dạng chuỗi")

    def test_missing_name_rejected(self):
        with self.assertRaises(ValueError):
            build.to_row(record(tenThuoc="  "))

    def test_wrong_type_names_record(self):
        with self.assertRaisesRegex(ValueError, "id=65564.*phanLoaiThuocEnum"):
            build.to_row(record(phanLoaiThuocEnum="2"))


class Text(unittest.TestCase):
    def test_nfc(self):
        nfd = unicodedata.normalize("NFD", "Viên nén bao phim")
        self.assertNotEqual(nfd, "Viên nén bao phim")
        self.assertEqual(build.text(nfd), "Viên nén bao phim")
        r = build.to_row(record(tenThuoc=unicodedata.normalize("NFD", "Hoạt huyết dưỡng não")))
        self.assertEqual(r["ten_thuoc"], "Hoạt huyết dưỡng não")

    def test_strip_and_nul(self):
        self.assertEqual(build.text("  a\x00b \n"), "ab")
        self.assertEqual(build.text("a\nb"), "a\nb", "xuống dòng bên trong giữ nguyên")
        self.assertIsNone(build.text(""))
        self.assertIsNone(build.text(None))


class Flags(unittest.TestCase):
    def test_defaults(self):
        r = build.to_row(record())
        self.assertIs(r["is_active"], True)
        self.assertIs(r["is_het_han"], False)
        self.assertIs(r["is_da_rut_so_dang_ky"], False, "null → mặc định false của cột")
        self.assertIs(r["is_duoc_phep"], False)
        r = build.to_row(record(isActive=None, isDaRutSoDangKy=True, isHetHan=True, isDuocPhep=True))
        self.assertIs(r["is_active"], True, "null → mặc định true của cột")
        self.assertIs(r["is_da_rut_so_dang_ky"], True)
        self.assertIs(r["is_het_han"], True)
        self.assertIs(r["is_duoc_phep"], True)

    def test_non_bool_rejected(self):
        with self.assertRaises(ValueError):
            build.to_row(record(isHetHan="false"))


class Dates(unittest.TestCase):
    def test_formats(self):
        self.assertEqual(build.timestamp("2026-09-18T00:00:00+07:00"), "2026-09-18T00:00:00+07:00")
        self.assertEqual(build.timestamp("2025-01-02T10:11:12.5+07:00"), "2025-01-02T10:11:12.500000+07:00")
        self.assertEqual(build.timestamp("2025-01-02T10:11:12.16+07:00"), "2025-01-02T10:11:12.160000+07:00")
        self.assertIsNone(build.timestamp(None))
        self.assertIsNone(build.timestamp(""))
        r = build.to_row(record())
        self.assertEqual(r["ngay_cap_so_dang_ky"], "2026-09-18T00:00:00+07:00")
        self.assertEqual(r["ngay_het_han_so_dang_ky"], "2029-09-18T00:00:00.123000+07:00")
        self.assertIsNone(r["ngay_gia_han_so_dang_ky"])
        self.assertEqual(r["ngay_tiep_nhan_hs_gia_han"], "2025-01-02T10:11:12.500000+07:00")

    def test_needs_timezone(self):
        with self.assertRaises(ValueError):
            build.timestamp("2026-09-18T00:00:00")
        with self.assertRaises(ValueError):
            build.timestamp("18/09/2026")


class Literal(unittest.TestCase):
    def test_escaping(self):
        self.assertEqual(build.literal("Men's"), "'Men''s'")
        self.assertEqual(build.literal("''"), "''''''")
        self.assertEqual(build.literal("TT89\\a\\b.pdf"), "'TT89\\a\\b.pdf'", "\\ giữ nguyên (chuỗi chuẩn, không E'')")
        self.assertEqual(build.literal("a\nb"), "'a\nb'")
        self.assertEqual(build.literal(None), "null")
        self.assertEqual(build.literal(True), "true")
        self.assertEqual(build.literal(False), "false")
        self.assertEqual(build.literal(42), "42")

    def test_insert_sql(self):
        sql = build.insert_sql([build.to_row(record()), build.to_row(record(id=7, tenThuoc="O'Neil"))])
        self.assertTrue(sql.startswith("insert into public.commercial_drugs_import (dav_id, ten_thuoc, "))
        self.assertIn("'O''Neil'", sql)
        self.assertTrue(sql.endswith("on conflict (dav_id) do nothing;\n"))
        self.assertEqual(sql.count("\n  ("), 2)


class Chunking(unittest.TestCase):
    rows = [build.to_row(record(id=i, tenThuoc=f"Thuốc {i}")) for i in range(1, 1235)]

    def test_batches(self):
        sizes = [len(b) for b in build.batches(self.rows, 500)]
        self.assertEqual(sizes, [500, 500, 234])

    def test_parts_respect_limit_and_keep_every_row(self):
        limit = 60_000
        parts = build.split_parts(self.rows, batch=50, max_bytes=limit)
        self.assertGreater(len(parts), 1)
        self.assertEqual(sum(n for _, n in parts), len(self.rows))
        for stmts, n in parts:
            self.assertLessEqual(sum(len(s.encode("utf-8")) for s in stmts), limit)
            self.assertEqual(sum(s.count("\n  (") for s in stmts), n)
        ids = [int(line[3:].split(",")[0]) for stmts, _ in parts for s in stmts
               for line in s.splitlines() if line.startswith("  (")]
        self.assertEqual(ids, list(range(1, 1235)), "đủ, không trùng, đúng thứ tự")

    def test_oversize_statement_gets_own_part(self):
        parts = build.split_parts(self.rows[:10], batch=5, max_bytes=10)
        self.assertEqual([n for _, n in parts], [5, 5])

    def test_render_part(self):
        stmts, n = build.split_parts(self.rows[:3])[0]
        sql = build.render_part(2, 9, stmts, n, 55005, "x.json")
        self.assertIn("phần 2/9: 3 thuốc", sql)
        self.assertIn("values (2, 9, 55005)", sql)
        self.assertNotIn("begin;", sql, "không treo transaction khi lỗi")


class EndToEnd(unittest.TestCase):
    def test_main_writes_parts_and_skips_deleted(self):
        with tempfile.TemporaryDirectory() as d:
            src = Path(d) / "dav.json"
            recs = [record(id=i) for i in (3, 1, 2)] + [record(id=9, isDeleted=True)]
            src.write_text(json.dumps(recs, ensure_ascii=False), encoding="utf-8")
            out = Path(d) / "out"
            with contextlib.redirect_stdout(io.StringIO()):
                build.main(["--input", str(src), "--out", str(out), "--batch", "2"])
            files = sorted(out.glob("041_data_part*.sql"))
            self.assertEqual([f.name for f in files], ["041_data_part01.sql"])
            sql = files[0].read_text(encoding="utf-8")
            self.assertEqual(sql.count("on conflict (dav_id) do nothing;"), 2)
            self.assertIn("values (1, 1, 3)", sql)
            self.assertNotIn("\n  (9,", sql)
            self.assertLess(sql.index("\n  (1,"), sql.index("\n  (3,"), "xếp theo dav_id")


if __name__ == "__main__":
    unittest.main()
