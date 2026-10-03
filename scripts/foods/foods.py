"""Thực phẩm cho trợ lý AI: chuẩn hoá dữ liệu Viện Dinh dưỡng, gắn tag tương tác,
ghép giá trị USDA vào ô trống, sinh SQL. Toàn hàm thuần (đọc zip USDA cũng là đọc
file cục bộ) — mạng nằm ở fetch.py, Gemini ở draft_usda.py."""
import csv
import io
import re
import zipfile

SOURCE_VDD = "Viện Dinh dưỡng Quốc gia — viendinhduong.vn, Tra cứu giá trị dinh dưỡng thực phẩm"
SOURCE_USDA = "USDA FoodData Central, SR Legacy 2018-04 (CC0)"

# category của API → số nhóm của Bảng thành phần thực phẩm VN (15 = Thức ăn truyền thống,
# nhóm mới so với bản 2007). Mã 7 chữ số (1007014 Ngô tươi, tẻ, nướng) là món chế biến của
# mã 4–5 chữ số, nên lấy nhóm theo category chứ không theo mã.
GROUPS = {
    "Ngũ cốc và sản phẩm chế biến": 1,
    "Khoai củ và sản phẩm chế biến": 2,
    "Hạt, quả giàu đạm, béo và sản phẩm chế biến": 3,
    "Rau, quả, củ dùng làm rau": 4,
    "Quả chín": 5,
    "Dầu, mỡ, bơ": 6,
    "Thịt và sản phẩm chế biến": 7,
    "Thủy sản và sản phẩm chế biến": 8,
    "Trứng và sản phẩm chế biến": 9,
    "Sữa và sản phẩm chế biến": 10,
    "Đồ hộp": 11,
    "Đồ ngọt (đường, bánh, mứt, kẹo)": 12,
    "Gia vị, nước chấm": 13,
    "Nước giải khát": 14,
    "Thức ăn truyền thống": 15,
}

# cột của bảng foods → (key trong API Viện Dinh dưỡng, đơn vị API phải trả, id nutrient USDA).
# Giá trị trên 100 g phần ăn được ở cả hai nguồn.
FIELDS = {
    "energy_kcal": ("energy", None, 1008),
    "water_g": ("water", "g", 1051),
    "protein_g": ("protein", "g", 1003),
    "fat_g": ("total-lipid-fat", "g", 1004),
    "carb_g": ("carbohydrate-by-difference", "g", 1005),
    "fiber_g": ("fibre-total-dietary", "g", 1079),
    "calcium_mg": ("ca", "mg", 1087),
    "iron_mg": ("fe", "mg", 1089),
    "potassium_mg": ("k", "mg", 1092),
    "sodium_mg": ("na", "mg", 1093),
    "vitamin_c_mg": ("vit-c", "mg", 1162),
    "vitamin_k_ug": ("vit-k-phylloquinone", "mcg", 1185),
}

# Chỉ ba cột này được lấp từ USDA: đó là các số mà tag tương tác dựa vào và Viện
# Dinh dưỡng bỏ trống nhiều nhất (kali/natri ~48%, vitamin K ~18% có số liệu).
GAP_FIELDS = ("potassium_mg", "sodium_mg", "vitamin_k_ug")

# Nhóm của Viện được đem đi lấp: thực phẩm thô, có món tương ứng trong USDA.
GAP_GROUPS = (2, 3, 4, 5, 6)

# Nhóm USDA đưa cho Gemini chọn (food_category.csv của SR Legacy).
USDA_CATEGORIES = (2, 4, 9, 11, 12, 16, 20)


def clean(s):
    """Gộp khoảng trắng: "Rau muống,  tươi" → "Rau muống, tươi"."""
    return " ".join((s or "").split())


def normalize(raw):
    """Một dòng của API getPageFoodData → dict theo cột của bảng foods."""
    n = {x["key"]: x for x in raw.get("nutrition") or []}
    rec = {
        "code": raw["code"].strip(),
        "food_group": GROUPS[raw["category"]],
        "name_vi": clean(raw["name_vi"]),
        "name_en": clean(raw.get("name_en")) or None,
    }
    for col, (key, unit, _) in FIELDS.items():
        if key == "energy":
            v = raw.get("energy")
        else:
            x = n.get(key)
            v = None if x is None else x.get("value")
            if v is not None and x.get("unit") != unit:
                raise ValueError(f"{rec['code']} {key}: đơn vị {x.get('unit')!r}, cần {unit!r}")
        rec[col] = None if v is None else float(v)
    return rec


# --- Nhóm tương tác thuốc–thực phẩm -----------------------------------------
# ponytail: ngưỡng tạm, theo 100 g phần ăn được — dược sĩ duyệt trước khi trợ lý
# dùng chúng để cảnh báo. monograph_terms là chữ cần tìm trong phần tương tác của
# chuyên luận (cho plan nối vào agent sau).
TAGS = {
    "giau_kali": ("Giàu kali", "kali ≥ 300 mg", ["kali"]),
    "giau_vitamin_k": ("Giàu vitamin K", "vitamin K ≥ 100 µg", ["vitamin k"]),
    "giau_natri": ("Nhiều muối (natri)", "natri ≥ 600 mg", ["natri", "muối"]),
    "giau_calci": ("Sữa / giàu calci", "nhóm 10 (sữa) hoặc calci ≥ 300 mg", ["calci", "sữa"]),
    "nhieu_chat_xo": ("Nhiều chất xơ", "chất xơ ≥ 3 g", ["chất xơ"]),
    "nhieu_chat_beo": ("Nhiều chất béo", "lipid ≥ 20 g", ["chất béo", "nhiều mỡ"]),
    "co_con": ("Có cồn", "nhóm 14 có cồn: bia, rượu", ["rượu", "ethanol", "alcol", "cồn"]),
    "buoi": ("Bưởi", "tên có 'bưởi' / grapefruit / pomelo", ["bưởi", "grapefruit"]),
    "cafein": ("Có cafein", "cà phê, trà, ca cao, sô-cô-la", ["cafein", "caffein", "cà phê"]),
    "tyramin": ("Lên men / ủ (tyramin)", "mắm, dưa muối, cà muối, phomat, tương, xì dầu, xúc xích, lạp xường",
                ["tyramin"]),
    "dau_nanh": ("Đậu nành", "đậu tương, đậu phụ, sữa đậu nành, tào phớ", ["đậu nành", "đậu tương"]),
}

_NAME_TAGS = {
    "buoi": (r"bưởi", r"grapefruit|pomelo|pummelo"),
    # "chè" không tính: ở đây "Chè bưởi", "Chè đỗ đen"… là món tráng miệng.
    "cafein": (r"cà phê|\btrà\b|ca cao|cacao|sô ?cô ?la|socola", r"coffee|\btea\b|cocoa|chocolate"),
    # "tương" chỉ khi đứng đầu (Tương ngô) — "đậu tương" là hạt đậu. "muối" chỉ khi
    # không đứng đầu (Kiệu, muối; Cà pháo, muối nén) — "Muối", "Muối vừng" là muối ăn.
    "tyramin": (r"mắm|phó mát|phô mai|pho mát|phomat|^tương (ngô|nếp|bần)|xì dầu|xúc xích|lạp x|dưa (cải|chua|góp|giá)|^\S.*\bmuối\b",
                r"pickled|fermented|cheese|sausage|fish sauce|shrimp sauce|soy sauce"),
    "dau_nanh": (r"đậu tương|đậu nành|đậu phụ|sữa đậu|tào phớ", r"\bsoy"),
}


def tags_for(rec):
    """Các nhóm tương tác của một thực phẩm. Ô trống (None) không bao giờ gắn nhãn."""
    t = set()

    def at_least(field, limit):
        return rec.get(field) is not None and rec[field] >= limit

    if at_least("potassium_mg", 300):
        t.add("giau_kali")
    if at_least("vitamin_k_ug", 100):
        t.add("giau_vitamin_k")
    if at_least("sodium_mg", 600):
        t.add("giau_natri")
    if rec["food_group"] == 10 or at_least("calcium_mg", 300):
        t.add("giau_calci")
    if at_least("fiber_g", 3):
        t.add("nhieu_chat_xo")
    if at_least("fat_g", 20):
        t.add("nhieu_chat_beo")
    vi = (rec.get("name_vi") or "").lower()
    en = (rec.get("name_en") or "").lower()
    if rec["food_group"] == 14 and re.search(r"cồn|bia|rượu", vi):
        t.add("co_con")
    for tag, (vi_re, en_re) in _NAME_TAGS.items():
        if re.search(vi_re, vi) or re.search(en_re, en):
            t.add(tag)
    return sorted(t)


def load_vdd(vdd_dir):
    """out/vdd/page_*.json (fetch.py) → list dict đã chuẩn hoá, theo thứ tự trang."""
    import json
    from pathlib import Path
    pages = sorted(Path(vdd_dir).glob("page_*.json"), key=lambda p: int(p.stem.split("_")[1]))
    if not pages:
        raise FileNotFoundError(f"{vdd_dir}: chưa có dữ liệu — chạy fetch.py trước")
    recs = [normalize(x) for p in pages for x in json.loads(p.read_text(encoding="utf-8"))["data"]]
    codes = [r["code"] for r in recs]
    if len(set(codes)) != len(codes):
        raise ValueError("trùng mã thực phẩm giữa các trang — chạy lại fetch.py --refresh")
    return recs


def needs_gap_fill(rec):
    return rec["food_group"] in GAP_GROUPS and any(rec[c] is None for c in GAP_FIELDS)


# --- USDA SR Legacy (zip CSV) ------------------------------------------------
_SR = "FoodData_Central_sr_legacy_food_csv_2018-04/"


def _rows(zip_path, name):
    z = zipfile.ZipFile(zip_path)
    return csv.DictReader(io.TextIOWrapper(z.open(_SR + name), encoding="utf-8"))


def usda_foods(zip_path, categories=USDA_CATEGORIES):
    """{fdc_id: mô tả} của các nhóm USDA cho trước."""
    cats = {str(c) for c in categories}
    return {int(r["fdc_id"]): r["description"] for r in _rows(zip_path, "food.csv")
            if r["food_category_id"] in cats}


def usda_values(zip_path, fdc_ids):
    """{fdc_id: {cột: giá trị}} — chỉ các nutrient trong FIELDS."""
    want = {int(i) for i in fdc_ids}
    by_nutrient = {str(u): col for col, (_, _, u) in FIELDS.items()}
    out = {i: {} for i in want}
    for r in _rows(zip_path, "food_nutrient.csv"):
        fdc = int(r["fdc_id"])
        col = by_nutrient.get(r["nutrient_id"])
        if fdc in want and col and r["amount"] != "":
            out[fdc][col] = float(r["amount"])
    return out


def apply_usda(rec, fdc_id, description, usda):
    """Lấp GAP_FIELDS còn trống bằng số của USDA; không bao giờ đè số của Viện.
    Ghi lại cột nào lấy từ USDA (usda_fields) và món USDA nào (usda_fdc_id,
    usda_description) — dùng số nào thì phải trích được nguồn của số đó."""
    filled = [c for c in GAP_FIELDS if rec[c] is None and usda.get(c) is not None]
    for c in filled:
        rec[c] = usda[c]
    rec["usda_fdc_id"] = fdc_id if filled else None
    rec["usda_description"] = description if filled else None
    rec["usda_fields"] = filled
    return rec


def usda_row(code, name_vi, food_group, fdc_id, description, usda, aliases=()):
    """Thực phẩm Viện không có (cà phê pha, trà, nước bưởi…) — mọi số lấy từ USDA."""
    rec = {"code": code, "food_group": food_group, "name_vi": clean(name_vi), "name_en": description}
    for col in FIELDS:
        rec[col] = usda.get(col)
    rec["aliases"] = list(aliases)
    rec["usda_fdc_id"] = fdc_id
    rec["usda_description"] = description
    rec["usda_fields"] = [c for c in FIELDS if usda.get(c) is not None]
    rec["source"] = SOURCE_USDA
    return rec


FIELD_VI = {"potassium_mg": "kali", "sodium_mg": "natri", "vitamin_k_ug": "vitamin K"}


def citation(rec):
    """Câu trích nguồn đi kèm mỗi món — trợ lý dùng số của món nào thì trích nguyên câu này:
    món gốc của Viện, và với từng số lấy từ USDA thì đúng món USDA đã dùng."""
    usda = f'USDA FoodData Central SR Legacy #{rec["usda_fdc_id"]} "{rec["usda_description"]}"'
    if rec["source"] == SOURCE_USDA:
        return f"{usda} (Viện Dinh dưỡng không có món này; tên Việt do nhóm đặt)"
    vdd = f'Viện Dinh dưỡng Quốc gia — {rec["name_vi"]} (mã {rec["code"]})'
    if not rec["usda_fields"]:
        return vdd
    fields = ", ".join(FIELD_VI[c] for c in rec["usda_fields"])
    return f"{vdd}; {fields}: {usda} (món tương ứng, Viện chưa có số liệu)"


# --- SQL ---------------------------------------------------------------------
COLUMNS = ["code", "food_group", "name_vi", "name_en", "aliases", *FIELDS, "tags", "usda_fdc_id",
           "usda_description", "usda_fields", "source", "citation"]


def sql_value(v):
    if v is None:
        return "null"
    if isinstance(v, bool):
        raise TypeError(v)
    if isinstance(v, (int, float)):
        s = f"{v:.6f}".rstrip("0").rstrip(".")
        return s if s not in ("", "-0") else "0"
    if isinstance(v, (list, tuple)):
        return "'{}'::text[]" if not v else "array[" + ", ".join(sql_value(x) for x in v) + "]"
    return "'" + str(v).replace("'", "''") + "'"


def to_sql(recs):
    """Một câu insert … on conflict (code) do update — chạy lại được, sửa dữ liệu bằng cách
    sinh lại file chứ không sửa tay trong DB."""
    cols = ", ".join(COLUMNS)
    rows = ",\n".join("  (" + ", ".join(sql_value(r[c]) for c in COLUMNS) + ")" for r in recs)
    upd = ", ".join(f"{c} = excluded.{c}" for c in COLUMNS if c != "code")
    return f"insert into public.foods ({cols}) values\n{rows}\non conflict (code) do update set {upd};\n"
