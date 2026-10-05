"""Bản dump DAV (Cục Quản lý Dược, JSON thô của API) → các file nạp cho migration 041.

  python scripts/drugs/build.py [--input <json>] [--out <thư mục>] [--max-bytes 3000000] [--batch 500]

Mỗi file 041_data_partNN.sql tự đứng được: vài câu insert nhiều dòng vào
public.commercial_drugs_import (on conflict do nothing, nên chạy lại được) và một dòng vào
commercial_drugs_import_parts để BƯỚC 3 của 041 biết đã nạp đủ phần chưa.

Dữ liệu thuốc KHÔNG commit — file JSON và các part chỉ nằm trên máy. Chỉ dùng thư viện chuẩn.

Ánh xạ: mọi trường lấy từ khối lồng (thongTinThuocCoBan, thongTinDangKyThuoc, congTyDangKy,
congTySanXuat, thongTinTaiLieu); các trường cùng tên ở cấp ngoài cùng luôn rỗng trong API.
Chuỗi: NFC, bỏ khoảng trắng hai đầu, bỏ NUL, rỗng → null. Cờ null → mặc định của cột
(is_active true, các cờ còn lại false), như cột của commercial_drugs.
"""
import argparse
import json
import sys
import unicodedata
from datetime import datetime
from pathlib import Path

DEFAULT_INPUT = Path(r"C:\Users\acer\Downloads\DAV_Vietnam_Drugs_55005\DAV_Vietnam_Drugs_55005.json")
DEFAULT_OUT = Path(r"C:\Users\acer\Downloads\dav-drugs-041")
TABLE = "public.commercial_drugs_import"
PARTS_TABLE = "public.commercial_drugs_import_parts"


def text(v):
    if v is None:
        return None
    if not isinstance(v, str):
        raise ValueError(f"cần chuỗi, nhận {v!r}")
    v = unicodedata.normalize("NFC", v).replace("\x00", "").strip()
    return v or None


def integer(v):
    if v is None:
        return None
    if isinstance(v, bool) or not isinstance(v, int):
        raise ValueError(f"cần số nguyên, nhận {v!r}")
    return v


def flag(default):
    def parse(v):
        if v is None:
            return default
        if not isinstance(v, bool):
            raise ValueError(f"cần true/false, nhận {v!r}")
        return v
    return parse


def timestamp(v):
    """ISO 8601 có múi giờ ("2026-09-18T00:00:00+07:00", phần lẻ giây tuỳ ý) → chuỗi ISO."""
    v = text(v)
    if v is None:
        return None
    dt = datetime.fromisoformat(v)
    if dt.tzinfo is None:
        raise ValueError(f"ngày thiếu múi giờ: {v!r}")
    return dt.isoformat()


def get(rec, path):
    for key in path.split("."):
        rec = (rec or {}).get(key)
    return rec


# (cột, đường dẫn trong bản ghi DAV, hàm chuyển). Thứ tự = thứ tự cột trong câu insert.
COLUMNS = [
    ("dav_id", "id", integer),
    ("ten_thuoc", "tenThuoc", text),
    ("hoat_chat_chinh", "thongTinThuocCoBan.hoatChatChinh", text),
    ("dang_bao_che", "thongTinThuocCoBan.dangBaoChe", text),
    ("duong_dung", "thongTinThuocCoBan.tenDuongDung", text),
    ("dong_goi", "thongTinThuocCoBan.dongGoi", text),
    ("ham_luong", "thongTinThuocCoBan.hamLuong", text),
    ("tieu_chuan", "thongTinThuocCoBan.tieuChuan", text),
    ("tuoi_tho", "thongTinThuocCoBan.tuoiTho", text),
    ("so_dang_ky", "soDangKy", text),
    ("so_dang_ky_cu", "soDangKyCu", text),
    ("so_quyet_dinh", "thongTinDangKyThuoc.soQuyetDinh", text),
    ("ngay_cap_so_dang_ky", "thongTinDangKyThuoc.ngayCapSoDangKy", timestamp),
    ("cong_ty_dang_ky", "congTyDangKy.tenCongTyDangKy", text),
    ("nuoc_dang_ky", "congTyDangKy.nuocDangKy", text),
    ("dia_chi_dang_ky", "congTyDangKy.diaChiDangKy", text),
    ("cong_ty_san_xuat", "congTySanXuat.tenCongTySanXuat", text),
    ("nuoc_san_xuat", "congTySanXuat.nuocSanXuat", text),
    ("dia_chi_san_xuat", "congTySanXuat.diaChiSanXuat", text),
    ("phan_loai_thuoc_enum", "phanLoaiThuocEnum", integer),
    ("is_active", "isActive", flag(True)),
    ("is_da_rut_so_dang_ky", "isDaRutSoDangKy", flag(False)),
    ("is_duoc_phep", "isDuocPhep", flag(False)),
    ("is_het_han", "isHetHan", flag(False)),
    ("dot_cap", "thongTinDangKyThuoc.dotCap", text),
    ("ma_so_ho_so_gia_han", "maSoHoSoGiaHan", text),
    ("ngay_gia_han_so_dang_ky", "thongTinDangKyThuoc.ngayGiaHanSoDangKy", timestamp),
    ("ngay_het_han_so_dang_ky", "thongTinDangKyThuoc.ngayHetHanSoDangKy", timestamp),
    ("ngay_tiep_nhan_hs_gia_han", "ngayTiepNhanHSGiaHan", timestamp),
    ("url_huong_dan_su_dung", "thongTinTaiLieu.urlHuongDanSuDung", text),
    ("url_nhan", "thongTinTaiLieu.urlNhan", text),
]
COLUMN_NAMES = [c for c, _, _ in COLUMNS]


def to_row(rec):
    row = {}
    for col, path, conv in COLUMNS:
        try:
            row[col] = conv(get(rec, path))
        except ValueError as e:
            raise ValueError(f"bản ghi id={rec.get('id')}, {path}: {e}") from None
    if row["dav_id"] is None or row["ten_thuoc"] is None:
        raise ValueError(f"bản ghi id={rec.get('id')}: thiếu id hoặc tenThuoc")
    return row


def literal(v):
    """Giá trị → literal SQL. Chuỗi thường ('...', standard_conforming_strings bật như mọi
    Postgres ≥ 9.1): chỉ nhân đôi dấu nháy đơn, dấu \\ giữ nguyên."""
    if v is None:
        return "null"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int):
        return str(v)
    return "'" + v.replace("'", "''") + "'"


def insert_sql(rows):
    values = ",\n".join("  (" + ", ".join(literal(r[c]) for c in COLUMN_NAMES) + ")" for r in rows)
    return (f"insert into {TABLE} ({', '.join(COLUMN_NAMES)}) values\n{values}\n"
            "on conflict (dav_id) do nothing;\n")


def batches(rows, size):
    for i in range(0, len(rows), size):
        yield rows[i:i + size]


def split_parts(rows, batch=500, max_bytes=3_000_000):
    """Các câu insert (mỗi câu ≤ batch dòng) gom thành phần, mỗi phần ≤ max_bytes (UTF-8),
    trừ khi một câu đơn lẻ đã vượt. Trả list[(các câu, số dòng)]."""
    parts, cur, size, count = [], [], 0, 0
    for b in batches(rows, batch):
        stmt = insert_sql(b)
        n = len(stmt.encode("utf-8"))
        if cur and size + n > max_bytes:
            parts.append((cur, count))
            cur, size, count = [], 0, 0
        cur.append(stmt)
        size += n
        count += len(b)
    if cur:
        parts.append((cur, count))
    return parts


def render_part(k, total, stmts, rows, rows_total, source):
    return (
        f"-- SINH TỰ ĐỘNG bởi scripts/drugs/build.py từ {source} — đừng sửa tay.\n"
        f"-- 041 · phần {k}/{total}: {rows} thuốc. Chạy SAU BƯỚC 1 của 041_replace_commercial_drugs.sql,\n"
        "-- các phần theo thứ tự nào cũng được, chạy lại được. Không begin/commit: nhiều câu gửi một\n"
        "-- lần đã là một transaction ngầm — lỗi thì cả phần không được ghi, không treo transaction.\n\n"
        + "\n".join(stmts) +
        f"\ninsert into {PARTS_TABLE} (part, parts_total, rows_total) values ({k}, {total}, {rows_total})\n"
        "on conflict (part) do update set parts_total = excluded.parts_total, rows_total = excluded.rows_total;\n")


def load(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    kept = [r for r in data if not r.get("isDeleted")]
    rows = sorted((to_row(r) for r in kept), key=lambda r: r["dav_id"])
    ids = [r["dav_id"] for r in rows]
    if len(set(ids)) != len(ids):
        raise SystemExit("id của DAV bị trùng — dav_id là khoá, không nạp được")
    return rows, len(data) - len(kept)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--input", type=Path, default=DEFAULT_INPUT)
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--max-bytes", type=int, default=3_000_000)
    ap.add_argument("--batch", type=int, default=500)
    a = ap.parse_args(argv)

    rows, deleted = load(a.input)
    parts = split_parts(rows, a.batch, a.max_bytes)
    a.out.mkdir(parents=True, exist_ok=True)
    for old in a.out.glob("041_data_part*.sql"):
        old.unlink()
    for k, (stmts, n) in enumerate(parts, 1):
        p = a.out / f"041_data_part{k:02d}.sql"
        p.write_text(render_part(k, len(parts), stmts, n, len(rows), a.input.name), encoding="utf-8", newline="\n")
        print(f"  {p.name}  {p.stat().st_size / 1e6:.2f} MB")
    print(f"{len(rows)} thuốc ({deleted} bản ghi isDeleted bị bỏ) → {len(parts)} phần trong {a.out}")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")  # console Windows mặc định cp1252
    main()
