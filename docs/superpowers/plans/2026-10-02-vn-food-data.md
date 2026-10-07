# Thực phẩm cho trợ lý AI (Viện Dinh dưỡng + USDA lấp ô trống) — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

> **Viết lại 03/10/2026**, thay bản 02/10 (đọc PDF 2007 bằng PyMuPDF). Lý do: trang tra cứu của
> Viện Dinh dưỡng có API JSON công khai — 853 món (PDF 2007 chỉ 526), tên tiếng Việt Unicode sẵn,
> có kali / natri / vitamin K. Không còn TCVN3, toạ độ chữ, PyMuPDF.

**Goal:** Bảng `foods` (853 món của Viện + vài món USDA) có nhóm tương tác thuốc–thực phẩm và RPC
`find_foods(names[])`, để plan sau nối vào trợ lý AI (S28).

**Architecture:** Dữ liệu được **chụp một lần, chạy tay** — app và BE không bao giờ gọi API của Viện
hay USDA.

```
viendinhduong.vn API ──fetch.py (một lần)──► out/vdd/page_*.json      (gitignore)
USDA SR Legacy zip   ──fetch.py (một lần)──► out/usda_sr_legacy.zip   (gitignore)
                         draft_usda.py (Gemini) ──► usda_map.csv ──► NGƯỜI duyệt cột ok   (commit)
                         usda_extra.csv, aliases.csv (viết tay)                           (commit)
                                       build.py ──► migrations/035_foods_data.sql         (commit)
                                       SQL editor ──► public.foods ◄── find_foods() ◄── agent
```

- **Lấp ô trống bằng USDA:** chỉ kali / natri / vitamin K, chỉ ở nhóm thô (khoai củ, hạt, rau, quả,
  dầu mỡ), chỉ ô Viện để trống, chỉ dòng `ok = y` trong `usda_map.csv`. `usda_fields` ghi cột nào là
  số Mỹ. Gemini **dịch và chọn** món USDA (USDA gọi rau muống là "Swamp cabbage", bưởi là "Pummelo")
  nhưng **không tự quyết** — người duyệt.
- **Món Viện không có** (cà phê pha, trà, nước bưởi, cải bó xôi, cải xoăn) lấy nguyên từ USDA,
  mã `US<fdc_id>`, khai ở `usda_extra.csv`.
- **Trích nguồn (Khoa, 03/10):** dùng số của món nào thì trích cả món gốc và món USDA. Mỗi món có cột
  `citation` do `build.py` dựng — vd `Viện Dinh dưỡng Quốc gia — Cải cúc, tươi (mã 4013); vitamin K: USDA
  FoodData Central SR Legacy #169995 "Chrysanthemum, garland, raw" (món tương ứng, Viện chưa có số liệu)`;
  `find_foods` trả kèm, trợ lý trích nguyên câu đó (plan nối agent).
- **Hỏi bằng tiếng Anh:** `find_foods` khớp cả `name_en`, nên khi tên Việt không ra, trợ lý tự hỏi
  lại bằng tên tiếng Anh nó biết — "Gemini dịch" lúc chạy mà không thêm lời gọi API nào (dòng
  system prompt thuộc plan nối agent).

**Tech Stack:** Python 3.11, **chỉ stdlib** (urllib, json, csv, zipfile, unittest); Node + PGlite
0.5.8 chỉ để test migration; Gemini REST (key của BE, `.env` của `drfamilyoi-backend-java`) chỉ ở
bước nháp.

---

## Bối cảnh — đọc trước khi làm

**API của Viện** (thấy trong bundle JS của trang, không cần đăng nhập, `robots.txt` cho phép):
- `GET https://viendinhduong.vn/api/fe/foodNatunal/getPageFoodData?page=N&pageSize=100` →
  `{data: [...], current_page, per_page, total}`; mỗi món có `code`, `name_vi`, `name_en`,
  `category`, `energy`, `nutrition: [{key, value, unit}]` (60 key). Ngày 03/10: `total` 853.
- Trang món ăn (`/api/fe/tool/getPageFoodData`, 1.250 món) **không** dùng ở plan này — key lộn xộn
  (`calcium`/`canxi`), không có vitamin K. Để plan sau (tên món như "phở bò" → natri).
- Bản quyền: "Bản Quyền Thuộc Viện Dinh Dưỡng Quốc Gia". Đồ án capstone, repo **private**, ghi nguồn
  ở cột `source`. Gọi nhẹ: 9 request, nghỉ 2 s, User-Agent ghi rõ dự án.

**Số liệu thật (03/10/2026):**
- Mã cùng hệ với bảng 2007 (10001 Sữa bò tươi); mã 7 chữ số (1007014 Ngô tươi, tẻ, nướng) là món
  chế biến → nhóm lấy theo `category`, có nhóm mới 15 "Thức ăn truyền thống".
- Tên có hậu tố: "Bưởi, tươi", "Rau muống, tươi / luộc / khô" → `find_foods` so phần trước dấu
  phẩy và ưu tiên món tươi.
- Có số liệu: kali 409/853, natri 413, vitamin K 156, chất xơ 451. 236 món thô còn thiếu ít nhất
  một trong kali / natri / vitamin K.
- Thiếu hẳn: cà phê pha (chỉ "Cà phê sữa hòa tan", "Kẹo cà phê"), nước bưởi, cải bó xôi.
- "Chè" ở đây là món ngọt (Chè bưởi, Chè đỗ đen) → không gắn `cafein`.

**USDA SR Legacy** (`FoodData_Central_sr_legacy_food_csv_2018-04.zip`, 6 MB, CC0): 7.793 món; nutrient
1092 kali, 1093 natri, 1185 vitamin K (µg). Đưa Gemini 2.056 món thuộc nhóm 2, 4, 9, 11, 12, 16, 20.

**`usda_map.csv` đã sinh và đã duyệt** (03/10, `gemini-3.8-flash`, 6 lần gọi, ~4 phút): 236 dòng, 120 có
`fdc_id`, 116 null có lý do. Khoa duyệt cả 120 (`ok = y`) sau khi sửa tay hai cặp Gemini chọn nhầm:
3022 Bột đậu tương, rang chín: Soy sauce → **Soy flour, full-fat, roasted**; 6008 Dầu cọ: palm kernel →
**Oil, palm**. Ví dụ đúng: Bưởi → Pummelo, Rau mồng tơi → Vinespinach (basella), Cải cúc → Chrysanthemum
garland. Nằm trong repo — Task 3 chỉ chạy lại Gemini cho món mới (dòng mới cần duyệt lại).

**Đã kiểm trước khi bàn giao (03/10/2026, bản sao repo trong thư mục nháp, đúng đường dẫn):**
`python -m unittest discover -s scripts/foods` → 16 OK; `fetch.py` → 853 món, 9 trang; `build.py` →
859 thực phẩm, 120 món lấp từ USDA: kali 409→452, natri 413→460, vitamin K 156→223;
`node test032.mjs` → `032 OK (859 món)`. Mọi khối code dưới đây **chép tự động** từ đúng các file
đã chạy xanh. **Chưa kiểm:** chạy trên Supabase thật (Task 6).

**Đánh số:** 032 để dành từ trước (033, 034 là lịch sử chat / đánh giá AI). CLAUDE.md đã ghi.

## File

| File | Việc |
|---|---|
| `scripts/foods/foods.py` | Hàm thuần: chuẩn hoá, tag, đọc zip USDA, lấp ô trống, sinh SQL |
| `scripts/foods/test_foods.py` | unittest (+ kiểm trên dữ liệu thật khi đã fetch) |
| `scripts/foods/fetch.py` | Tải API Viện + zip USDA vào `out/` (một lần) |
| `scripts/foods/draft_usda.py` | Gemini nháp cặp Viện ↔ USDA → `usda_map.csv` |
| `scripts/foods/build.py` | `out/` + 3 CSV → `migrations/035_foods_data.sql`, `out/foods.csv` |
| `scripts/foods/usda_map.csv` | Sinh bởi `draft_usda.py`, **người duyệt cột ok** (đã duyệt 03/10) |
| `scripts/foods/usda_extra.csv` | Viết tay: món lấy nguyên từ USDA |
| `scripts/foods/aliases.csv` | Viết tay: tên gọi khác |
| `scripts/foods/.gitignore` | `out/`, `node_modules/`, `__pycache__/` |
| `scripts/foods/test032.mjs` | 032 trên PGlite: chạy 2 lần, `find_foods`, quyền |
| `migrations/032_foods.sql` | Bảng `foods`, `food_tags`, RLS, `food_key()`, `find_foods()` |
| `migrations/035_foods_data.sql` | **Sinh tự động** |
| `CLAUDE.md` | Dòng 032 |

---

### Task 0: Chuẩn bị

- [ ] **Step 1:** Làm trong worktree `D:\Claudecode-android\drfamilyoi-food-data`, nhánh `feat/vn-food-data`.
  `git fetch mobile && git merge mobile/dev` (dev đã đi tiếp từ khi mở nhánh; nhánh chỉ có commit plan nên không xung đột).
- [ ] **Step 2:** Kiểm công cụ: `python --version` (3.11+), `node --version` (18+). Không cần `pip install`.
- [ ] **Step 3:** Bỏ thư mục của plan cũ nếu có: `git rm -r --ignore-unmatch scripts/fct`.

---

### Task 1: `foods.py` — hàm thuần (TDD)

**Files:** Create `scripts/foods/test_foods.py`, `scripts/foods/foods.py`, `scripts/foods/.gitignore`

- [ ] **Step 1: `scripts/foods/.gitignore`**

```text
out/
node_modules/
__pycache__/
```

- [ ] **Step 2: `scripts/foods/test_foods.py`** (test trước)

```python
"""python -m unittest discover -s scripts/foods -v"""
import json
import tempfile
import unittest
from pathlib import Path

import foods

OUT = Path(__file__).parent / "out"


def raw(**kw):
    base = {"code": "5001", "name_vi": "Bưởi, tươi", "name_en": "Pomelo, raw", "category": "Quả chín",
            "energy": 30, "nutrition": []}
    return {**base, **kw}


def nut(key, value, unit):
    return {"key": key, "value": value, "unit": unit}


def rec(**kw):
    base = {"food_group": 4, "name_vi": "", "name_en": "", **{f: None for f in foods.FIELDS}}
    return {**base, **kw}


class Normalize(unittest.TestCase):
    def test_columns(self):
        r = foods.normalize(raw(nutrition=[nut("k", 150, "mg"), nut("vit-k-phylloquinone", 0.5, "mcg"),
                                           nut("na", None, "mg")]))
        self.assertEqual((r["code"], r["food_group"], r["name_vi"]), ("5001", 5, "Bưởi, tươi"))
        self.assertEqual((r["energy_kcal"], r["potassium_mg"], r["vitamin_k_ug"]), (30.0, 150.0, 0.5))
        self.assertIsNone(r["sodium_mg"], "value null = chưa có số liệu")
        self.assertIsNone(r["fiber_g"], "không có key = chưa có số liệu")

    def test_whitespace_and_empty_english(self):
        r = foods.normalize(raw(name_vi=" Rau muống,  tươi ", name_en=""))
        self.assertEqual(r["name_vi"], "Rau muống, tươi")
        self.assertIsNone(r["name_en"])

    def test_group_from_category_not_code(self):
        self.assertEqual(foods.normalize(raw(code="1007014", category="Ngũ cốc và sản phẩm chế biến"))["food_group"], 1)
        self.assertEqual(foods.normalize(raw(category="Thức ăn truyền thống"))["food_group"], 15)
        with self.assertRaises(KeyError):
            foods.normalize(raw(category="Nhóm lạ"))

    def test_wrong_unit_stops(self):
        with self.assertRaises(ValueError):
            foods.normalize(raw(nutrition=[nut("k", 1.5, "g")]))


class Tags(unittest.TestCase):
    def test_thresholds(self):
        self.assertEqual(foods.tags_for(rec(potassium_mg=476, vitamin_k_ug=120)), ["giau_kali", "giau_vitamin_k"])
        self.assertEqual(foods.tags_for(rec(potassium_mg=299)), [])
        self.assertEqual(foods.tags_for(rec()), [], "ô trống không gắn nhãn")
        self.assertEqual(foods.tags_for(rec(food_group=10, name_vi="Sữa bò tươi")), ["giau_calci"])

    def test_names(self):
        self.assertIn("buoi", foods.tags_for(rec(name_vi="Bưởi, tươi")))
        self.assertIn("buoi", foods.tags_for(rec(name_vi="Nước ép bưởi", name_en="Grapefruit juice, white, raw")))
        self.assertIn("tyramin", foods.tags_for(rec(name_vi="Dưa cải bẹ")))
        self.assertIn("tyramin", foods.tags_for(rec(name_vi="Kiệu, muối")))
        self.assertIn("tyramin", foods.tags_for(rec(name_vi="Cà pháo, muối nén")))
        self.assertIn("tyramin", foods.tags_for(rec(name_vi="Tương nếp")))
        self.assertIn("tyramin", foods.tags_for(rec(name_vi="Phó mát")))
        self.assertNotIn("tyramin", foods.tags_for(rec(name_vi="Dưa hấu, tươi")))
        self.assertNotIn("tyramin", foods.tags_for(rec(name_vi="Đậu tương, đậu nành, hạt khô")))
        self.assertNotIn("tyramin", foods.tags_for(rec(name_vi="Muối")))
        self.assertNotIn("tyramin", foods.tags_for(rec(name_vi="Muối vừng")))
        self.assertIn("cafein", foods.tags_for(rec(name_vi="Cà phê sữa hòa tan")))
        self.assertIn("cafein", foods.tags_for(rec(name_vi="Trà túi lọc")))
        self.assertNotIn("cafein", foods.tags_for(rec(name_vi="Chè đỗ đen")), "chè ở đây là món ngọt")
        self.assertIn("dau_nanh", foods.tags_for(rec(name_vi="Đậu phụ, sống")))
        self.assertIn("co_con", foods.tags_for(rec(food_group=14, name_vi="Bia (cồn: 4,5 g)")))
        self.assertNotIn("co_con", foods.tags_for(rec(food_group=14, name_vi="Nước cam tươi")))


class Usda(unittest.TestCase):
    def test_fills_only_empty_gap_fields(self):
        r = rec(potassium_mg=100.0, sodium_mg=None, vitamin_k_ug=None, fiber_g=None)
        foods.apply_usda(r, 168462, "Spinach, raw",
                        {"potassium_mg": 558, "sodium_mg": 79, "vitamin_k_ug": 482.9, "fiber_g": 2.2})
        self.assertEqual(r["potassium_mg"], 100.0, "không đè số của Viện")
        self.assertEqual((r["sodium_mg"], r["vitamin_k_ug"]), (79, 482.9))
        self.assertIsNone(r["fiber_g"], "chỉ lấp kali / natri / vitamin K")
        self.assertEqual(r["usda_fields"], ["sodium_mg", "vitamin_k_ug"])
        self.assertEqual((r["usda_fdc_id"], r["usda_description"]), (168462, "Spinach, raw"))

    def test_nothing_to_fill(self):
        r = rec(potassium_mg=1.0, sodium_mg=1.0, vitamin_k_ug=1.0)
        foods.apply_usda(r, 1, "X", {"potassium_mg": 9})
        self.assertEqual((r["usda_fdc_id"], r["usda_description"], r["usda_fields"]), (None, None, []))

    def test_extra_row(self):
        r = foods.usda_row("US171890", "Cà phê đen (pha)", 14, 171890, "Beverages, coffee, brewed",
                           {"potassium_mg": 49, "energy_kcal": 1}, ["cà phê"])
        self.assertEqual((r["code"], r["source"], r["aliases"]), ("US171890", foods.SOURCE_USDA, ["cà phê"]))
        self.assertEqual(r["usda_fields"], ["energy_kcal", "potassium_mg"])
        self.assertIsNone(r["sodium_mg"])

    def test_citation(self):
        r = rec(code="5001", name_vi="Bưởi, tươi", potassium_mg=150.0, source=foods.SOURCE_VDD)
        foods.apply_usda(r, 167754, "Pummelo, raw", {"potassium_mg": 216, "vitamin_k_ug": 0, "sodium_mg": 1})
        self.assertEqual(foods.citation(r),
                         'Viện Dinh dưỡng Quốc gia — Bưởi, tươi (mã 5001); natri, vitamin K: '
                         'USDA FoodData Central SR Legacy #167754 "Pummelo, raw" (món tương ứng, Viện chưa có số liệu)')
        plain = rec(code="13023", name_vi="Mật ong", source=foods.SOURCE_VDD, usda_fields=[], usda_fdc_id=None,
                    usda_description=None)
        self.assertEqual(foods.citation(plain), "Viện Dinh dưỡng Quốc gia — Mật ong (mã 13023)")
        extra = foods.usda_row("US171890", "Cà phê đen (pha)", 14, 171890, "Beverages, coffee, brewed", {})
        self.assertEqual(foods.citation(extra), 'USDA FoodData Central SR Legacy #171890 "Beverages, coffee, brewed" '
                                                "(Viện Dinh dưỡng không có món này; tên Việt do nhóm đặt)")

    def test_needs_gap_fill(self):
        self.assertTrue(foods.needs_gap_fill(rec(food_group=4)))
        self.assertFalse(foods.needs_gap_fill(rec(food_group=13)), "gia vị không đem đi ghép")
        self.assertFalse(foods.needs_gap_fill(rec(food_group=4, potassium_mg=1, sodium_mg=1, vitamin_k_ug=1)))


class Sql(unittest.TestCase):
    def test_values(self):
        self.assertEqual(foods.sql_value(None), "null")
        self.assertEqual(foods.sql_value(74.0), "74")
        self.assertEqual(foods.sql_value(0.0), "0")
        self.assertEqual(foods.sql_value(111.33), "111.33")
        self.assertEqual(foods.sql_value(0.0000004), "0")
        self.assertEqual(foods.sql_value(171890), "171890")
        self.assertEqual(foods.sql_value("Milk goat's whole"), "'Milk goat''s whole'")
        self.assertEqual(foods.sql_value([]), "'{}'::text[]")
        self.assertEqual(foods.sql_value(["a", "b'c"]), "array['a', 'b''c']")

    def test_upsert(self):
        r = {c: None for c in foods.COLUMNS}
        r.update(code="1", food_group=1, name_vi="Gạo", aliases=[], tags=[], usda_fields=[], source="x")
        s = foods.to_sql([r])
        self.assertTrue(s.startswith("insert into public.foods (code, food_group,"))
        self.assertIn("on conflict (code) do update set food_group = excluded.food_group", s)
        self.assertNotIn("code = excluded.code", s)


class LoadVdd(unittest.TestCase):
    def test_pages_in_order_and_duplicates(self):
        with tempfile.TemporaryDirectory() as d:
            for page, codes in ((2, ["2"]), (10, ["10"]), (1, ["1"])):
                Path(d, f"page_{page}.json").write_text(
                    json.dumps({"data": [raw(code=c) for c in codes], "total": 3}), encoding="utf-8")
            self.assertEqual([r["code"] for r in foods.load_vdd(d)], ["1", "2", "10"])
            Path(d, "page_11.json").write_text(json.dumps({"data": [raw(code="1")]}), encoding="utf-8")
            with self.assertRaises(ValueError):
                foods.load_vdd(d)

    def test_missing(self):
        with tempfile.TemporaryDirectory() as d, self.assertRaises(FileNotFoundError):
            foods.load_vdd(d)


@unittest.skipUnless((OUT / "vdd").exists(), "chưa chạy fetch.py")
class RealData(unittest.TestCase):
    def test_all_rows_normalize(self):
        recs = foods.load_vdd(OUT / "vdd")
        self.assertGreaterEqual(len(recs), 850)
        by = {r["name_vi"]: r for r in recs}
        self.assertEqual(by["Sữa bò tươi"]["food_group"], 10)
        self.assertIn("giau_vitamin_k", foods.tags_for(by["Rau muống, tươi"]))


if __name__ == "__main__":
    unittest.main()
```

- [ ] **Step 3: Chạy, thấy hỏng**

Run: `python -m unittest discover -s scripts/foods`
Expected: `ModuleNotFoundError: No module named 'foods'`.

- [ ] **Step 4: `scripts/foods/foods.py`**

```python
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
```

- [ ] **Step 5: Chạy lại**

Run: `python -m unittest discover -s scripts/foods`
Expected: `Ran 16 tests … OK (skipped=1)` — `RealData` bỏ qua vì chưa fetch.

- [ ] **Step 6: Commit**

```bash
git add scripts/foods/.gitignore scripts/foods/foods.py scripts/foods/test_foods.py
git commit -m "feat(food): foods.py — chuẩn hoá dữ liệu Viện Dinh dưỡng, tag tương tác, lấp ô trống USDA, sinh SQL"
```

---

### Task 2: Tải dữ liệu + build

**Files:** Create `scripts/foods/fetch.py`, `scripts/foods/build.py`, `scripts/foods/usda_extra.csv`, `scripts/foods/aliases.csv`

- [ ] **Step 1: `scripts/foods/fetch.py`**

```python
"""Tải dữ liệu nguồn về out/ một lần (chạy tay, không bao giờ chạy từ app):
  - API công khai sau trang "Tra cứu giá trị dinh dưỡng thực phẩm" của Viện Dinh dưỡng
    → out/vdd/page_<n>.json (100 món/trang, nghỉ 2 s giữa hai lần gọi);
  - USDA FoodData Central SR Legacy (CSV, CC0, ~6 MB) → out/usda_sr_legacy.zip.
Đã có file thì không tải lại; --refresh để tải lại dữ liệu Viện.
  python scripts/foods/fetch.py [--refresh]"""
import json
import sys
import time
import urllib.request
from pathlib import Path

OUT = Path(__file__).parent / "out"
VDD_API = "https://viendinhduong.vn/api/fe/foodNatunal/getPageFoodData?page={page}&pageSize=100"
USDA_ZIP = "https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_csv_2018-04.zip"
UA = "DrFamilyOi capstone data import (one-off; contact anhkhoadovan@gmail.com)"


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def vdd(refresh=False):
    d = OUT / "vdd"
    d.mkdir(parents=True, exist_ok=True)
    page, seen, total = 1, 0, None
    while total is None or seen < total:
        f = d / f"page_{page}.json"
        if refresh or not f.exists():
            if page > 1 or refresh:
                time.sleep(2)  # lịch sự với máy chủ của Viện
            f.write_bytes(get(VDD_API.format(page=page)))
        j = json.loads(f.read_text(encoding="utf-8"))
        total, seen = j["total"], seen + len(j["data"])
        if not j["data"]:
            raise RuntimeError(f"trang {page} rỗng trước khi đủ {total} món")
        page += 1
    for stale in d.glob("page_*.json"):  # bớt trang thừa nếu Viện bớt món
        if int(stale.stem.split("_")[1]) >= page:
            stale.unlink()
    print(f"Viện Dinh dưỡng: {seen} món, {page - 1} trang → {d}")


def usda():
    f = OUT / "usda_sr_legacy.zip"
    if not f.exists():
        f.write_bytes(get(USDA_ZIP))
    print(f"USDA SR Legacy → {f} ({f.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")  # console Windows mặc định cp1252
    vdd(refresh="--refresh" in sys.argv)
    usda()
```

- [ ] **Step 2: `scripts/foods/build.py`**

```python
"""out/ (fetch.py) + usda_map.csv (chỉ dòng ok = y) + usda_extra.csv + aliases.csv
→ migrations/035_foods_data.sql và out/foods.csv. Không gọi mạng.
  python scripts/foods/build.py"""
import csv
import sys
from pathlib import Path

import foods

HERE = Path(__file__).parent
OUT = HERE / "out"
SQL = HERE.parent.parent / "migrations" / "035_foods_data.sql"


def read_csv(name):
    p = HERE / name
    if not p.exists():
        return []
    with p.open(encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def coverage(recs, col):
    return sum(1 for r in recs if r[col] is not None)


def main():
    recs = foods.load_vdd(OUT / "vdd")
    for r in recs:
        r.update(aliases=[], usda_fdc_id=None, usda_description=None, usda_fields=[], source=foods.SOURCE_VDD)
    before = {c: coverage(recs, c) for c in foods.GAP_FIELDS}
    by = {r["code"]: r for r in recs}

    mapping = read_csv("usda_map.csv")
    approved = [m for m in mapping if m["ok"].strip().lower() == "y" and m["fdc_id"].strip()]
    extra = read_csv("usda_extra.csv")
    zip_path = OUT / "usda_sr_legacy.zip"
    ids = {int(m["fdc_id"]) for m in approved} | {int(e["fdc_id"]) for e in extra}
    values = foods.usda_values(zip_path, ids) if ids else {}
    names = foods.usda_foods(zip_path, categories=range(1, 29)) if ids else {}

    for m in approved:
        if m["code"] not in by:
            raise SystemExit(f"usda_map.csv: mã {m['code']} không còn trong dữ liệu Viện")
        fdc = int(m["fdc_id"])
        foods.apply_usda(by[m["code"]], fdc, names[fdc], values[fdc])
    for e in extra:
        if e["code"] in by:
            raise SystemExit(f"usda_extra.csv: mã {e['code']} trùng")
        fdc = int(e["fdc_id"])
        r = foods.usda_row(e["code"], e["name_vi"], int(e["food_group"]), fdc, names[fdc], values[fdc],
                           [a for a in e["aliases"].split("|") if a])
        recs.append(r)
        by[r["code"]] = r
    for a in read_csv("aliases.csv"):
        if a["code"] not in by:
            raise SystemExit(f"aliases.csv: không có mã {a['code']}")
        by[a["code"]]["aliases"] = sorted(set(by[a["code"]]["aliases"]) | {x for x in a["aliases"].split("|") if x})
    for r in recs:
        r["tags"] = foods.tags_for(r)
        r["citation"] = foods.citation(r)

    SQL.write_text(
        "-- SINH TỰ ĐỘNG bởi scripts/foods/build.py — đừng sửa tay; sửa nguồn rồi chạy lại build.py.\n"
        f"-- {len(recs)} thực phẩm. Chạy sau 032_foods.sql. Chạy lại được.\n\n"
        + foods.to_sql(recs), encoding="utf-8")
    with (OUT / "foods.csv").open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, foods.COLUMNS)
        w.writeheader()
        for r in recs:
            w.writerow({**r, "aliases": "|".join(r["aliases"]), "tags": "|".join(r["tags"]),
                        "usda_fields": "|".join(r["usda_fields"])})

    pending = sum(1 for m in mapping if m["fdc_id"].strip() and m["ok"].strip().lower() != "y")
    print(f"{len(recs)} thực phẩm ({len(extra)} thêm từ USDA) → {SQL.name}")
    print(f"USDA lấp ô trống: {len(approved)} món đã duyệt, {pending} món có gợi ý chưa duyệt")
    for c in foods.GAP_FIELDS:
        vdd = [r for r in recs if r["source"] == foods.SOURCE_VDD]
        print(f"  {c}: {before[c]} → {coverage(vdd, c)} / {len(vdd)}")
    counts = {t: sum(1 for r in recs if t in r["tags"]) for t in foods.TAGS}
    print("tags:", ", ".join(f"{k} {v}" for k, v in counts.items()))


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")  # console Windows mặc định cp1252
    main()
```

- [ ] **Step 3: `scripts/foods/usda_extra.csv`** — fdc_id đã kiểm có trong SR Legacy

```csv
code,name_vi,food_group,fdc_id,aliases
US171890,Cà phê đen (pha),14,171890,cà phê|cà phê đen|cafe|coffee
US173227,Trà đen (pha),14,173227,trà|trà đen|hồng trà|black tea|tea
US171917,Trà xanh (pha),14,171917,trà xanh|chè xanh|green tea
US173039,Nước ép bưởi,14,173039,nước bưởi|nước ép bưởi chùm|grapefruit juice
US168462,Cải bó xôi (rau chân vịt),4,168462,rau chân vịt|cải bó xôi|rau bina|spinach
US168421,Cải xoăn,4,168421,cải kale|kale
```

- [ ] **Step 4: `scripts/foods/aliases.csv`** — thêm tên gọi khác ở đây (plan nối agent sẽ thêm nhiều)

```csv
code,aliases
10009,phô mai|pho mai|phomai
```

- [ ] **Step 5: Tải** (9 request tới Viện, nghỉ 2 s; zip USDA 6 MB)

Run: `python scripts/foods/fetch.py`
Expected:
```
Viện Dinh dưỡng: 853 món, 9 trang → …\scripts\foods\out\vdd
USDA SR Legacy → …\scripts\foods\out\usda_sr_legacy.zip (5932 KB)
```
(Nếu Viện đã thêm món, số lớn hơn 853 — được.)

- [ ] **Step 6: Build** (`usda_map.csv` có sẵn từ commit plan, đã duyệt)

Run: `python scripts/foods/build.py`
Expected:
```
859 thực phẩm (6 thêm từ USDA) → 035_foods_data.sql
USDA lấp ô trống: 120 món đã duyệt, 0 món có gợi ý chưa duyệt
  potassium_mg: 409 → 452 / 853
  sodium_mg: 413 → 460 / 853
  vitamin_k_ug: 156 → 223 / 853
tags: giau_kali 188, giau_vitamin_k 25, giau_natri 27, giau_calci 54, nhieu_chat_xo 88, nhieu_chat_beo 89, co_con 10, buoi 3, cafein 13, tyramin 34, dau_nanh 17
```

- [ ] **Step 7:** `python -m unittest discover -s scripts/foods` → `Ran 16 tests … OK` (lần này `RealData` chạy).

- [ ] **Step 8: Commit**

```bash
git add scripts/foods/fetch.py scripts/foods/build.py scripts/foods/usda_extra.csv scripts/foods/aliases.csv migrations/035_foods_data.sql
git commit -m "feat(food): fetch.py + build.py — chụp dữ liệu Viện Dinh dưỡng, USDA, sinh 035_foods_data.sql"
```

---

### Task 3: Nháp ghép USDA + **người duyệt**

**Files:** Create `scripts/foods/draft_usda.py`; Modify `scripts/foods/usda_map.csv` (đã có)

- [ ] **Step 1: `scripts/foods/draft_usda.py`**

```python
"""Nháp ghép thực phẩm của Viện ↔ USDA bằng Gemini → usda_map.csv để NGƯỜI duyệt.

Chỉ các món thô (foods.GAP_GROUPS) còn thiếu kali / natri / vitamin K. Gemini dịch và
chọn trong danh sách USDA gửi kèm — USDA hay dùng tên khác ("Swamp cabbage" là rau
muống, "Pummelo" là bưởi), nên so chữ không đủ. fdc_id ngoài danh sách thì bỏ.

Cột ok để trống: người duyệt ghi y cho dòng đúng. build.py chỉ dùng dòng ok = y.
Chạy lại thì giữ các dòng đã có (kể cả ok), chỉ hỏi những món chưa có.
  GEMINI_API_KEY=... [GEMINI_MODEL=gemini-3.8-flash] python scripts/foods/draft_usda.py"""
import csv
import json
import os
import sys
import urllib.request
from pathlib import Path

import foods

HERE = Path(__file__).parent
MAP = HERE / "usda_map.csv"
HEADER = ["code", "name_vi", "name_en", "fdc_id", "usda_description", "note", "ok"]
BATCH = 40

PROMPT = """Ghép mỗi thực phẩm Việt Nam với MỘT mục USDA SR Legacy là cùng thực phẩm và cùng
trạng thái chế biến: tươi/sống ↔ raw; luộc ↔ boiled/cooked; khô/sấy ↔ dried; bột ↔ flour;
rang ↔ roasted; dầu ↔ oil. USDA có thể dùng tên khác (tên thông dụng ở Mỹ, tên vùng, tên
khoa học) — dựa vào loài thật, không dựa vào chữ giống nhau. Chỉ chọn fdc_id có trong danh
sách USDA bên dưới. Không có mục đúng loài và đúng trạng thái thì fdc_id = null; không đoán.
note: một câu tiếng Việt ngắn — lý do chọn (vd "cùng loài Ipomoea aquatica"), hoặc vì sao null.
Trả về đúng một phần tử cho mỗi mã thực phẩm."""

SCHEMA = {
    "type": "ARRAY",
    "items": {
        "type": "OBJECT",
        "properties": {
            "code": {"type": "STRING"},
            "fdc_id": {"type": "INTEGER", "nullable": True},
            "note": {"type": "STRING"},
        },
        "required": ["code", "fdc_id", "note"],
    },
}


def ask(foods_batch, catalog):
    key = os.environ["GEMINI_API_KEY"]
    model = os.environ.get("GEMINI_MODEL", "gemini-3.8-flash")
    text = (PROMPT
            + "\n\nUSDA (fdc_id<TAB>mô tả):\n" + "\n".join(f"{i}\t{d}" for i, d in catalog.items())
            + "\n\nThực phẩm (mã<TAB>tên Việt<TAB>tên Anh của Viện):\n"
            + "\n".join(f"{r['code']}\t{r['name_vi']}\t{r['name_en'] or ''}" for r in foods_batch))
    body = {
        "contents": [{"role": "user", "parts": [{"text": text}]}],
        "generationConfig": {"temperature": 0, "responseMimeType": "application/json", "responseSchema": SCHEMA},
    }
    req = urllib.request.Request(
        f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent",
        data=json.dumps(body).encode(), headers={"Content-Type": "application/json", "x-goog-api-key": key})
    with urllib.request.urlopen(req, timeout=600) as r:
        j = json.load(r)
    parts = j["candidates"][0]["content"]["parts"]
    return json.loads("".join(p["text"] for p in parts if not p.get("thought")))


def main():
    out = HERE / "out"
    recs = [r for r in foods.load_vdd(out / "vdd") if foods.needs_gap_fill(r)]
    catalog = foods.usda_foods(out / "usda_sr_legacy.zip")
    old = {}
    if MAP.exists():
        with MAP.open(encoding="utf-8", newline="") as f:
            old = {row["code"]: row for row in csv.DictReader(f)}
    todo = [r for r in recs if r["code"] not in old]
    print(f"{len(recs)} món cần lấp, {len(old)} đã có trong {MAP.name}, hỏi {len(todo)}; USDA {len(catalog)} mục")
    for i in range(0, len(todo), BATCH):
        batch = todo[i:i + BATCH]
        got = {str(a["code"]): a for a in ask(batch, catalog)}
        for r in batch:
            a = got.get(r["code"]) or {"fdc_id": None, "note": "Gemini không trả dòng này"}
            fdc = a.get("fdc_id")
            if fdc is not None and fdc not in catalog:
                fdc, a["note"] = None, f"Gemini trả fdc_id {fdc} không có trong danh sách — bỏ"
            old[r["code"]] = {"code": r["code"], "name_vi": r["name_vi"], "name_en": r["name_en"] or "",
                              "fdc_id": fdc or "", "usda_description": catalog.get(fdc, ""),
                              "note": a.get("note", ""), "ok": ""}
        print(f"  {min(i + BATCH, len(todo))}/{len(todo)}")
    order = {r["code"]: n for n, r in enumerate(recs)}
    with MAP.open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, HEADER)
        w.writeheader()
        w.writerows(sorted(old.values(), key=lambda row: order.get(row["code"], len(order))))
    matched = sum(1 for row in old.values() if row["fdc_id"])
    print(f"{MAP.name}: {len(old)} dòng, {matched} có fdc_id, {len(old) - matched} null — duyệt cột ok rồi chạy build.py")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")  # console Windows mặc định cp1252
    main()
```

- [ ] **Step 2: Chạy** — giữ 236 dòng có sẵn, chỉ hỏi món mới (thường là 0, không tốn gì)

```bash
export GEMINI_API_KEY="$(grep '^GEMINI_API_KEY=' ../drfamilyoi-backend-java/.env | cut -d= -f2- | tr -d '\r"')"
python scripts/foods/draft_usda.py
```
Expected: `236 món cần lấp, 236 đã có trong usda_map.csv, hỏi 0; USDA 2056 mục` … `usda_map.csv: 236 dòng, 120 có fdc_id, 116 null`.
Không in key ra màn hình.

- [ ] **Step 3: Duyệt `usda_map.csv`** — **đã làm 03/10** cho 236 dòng hiện có; chỉ cần lại khi Step 2 thêm dòng mới. Mở bằng Excel/LibreOffice (UTF-8).
  Với mỗi dòng có `fdc_id`: đúng loài **và** đúng trạng thái (tươi ↔ raw, luộc ↔ boiled, khô ↔ dried)
  → ghi `y` ở cột `ok`; sai → để trống (có thể sửa `fdc_id` sang món đúng nếu biết). Dòng null bỏ qua.
  Lưu lại đúng định dạng CSV UTF-8.

- [ ] **Step 4: Build lại** (chỉ khi Step 3 có thay đổi)

Run: `python scripts/foods/build.py` — như Task 2 Step 6.

- [ ] **Step 5: Commit**

```bash
git add scripts/foods/draft_usda.py scripts/foods/usda_map.csv migrations/035_foods_data.sql
git commit -m "feat(food): ghép USDA cho món thô thiếu kali/natri/vitamin K — Gemini nháp, người duyệt"
```

---

### Task 4: Migration `032_foods.sql` + test PGlite

**Files:** Create `migrations/032_foods.sql`, `scripts/foods/test032.mjs`

- [ ] **Step 1: `scripts/foods/test032.mjs`** (test trước)

```javascript
// Kiểm migrations/032 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/foods && npm install --no-save @electric-sql/pglite@0.5.8 && node test032.mjs
import { PGlite } from '@electric-sql/pglite';
import { pg_trgm } from '@electric-sql/pglite/contrib/pg_trgm';
import { unaccent } from '@electric-sql/pglite/contrib/unaccent';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const mig = f => readFileSync(new URL(`../../migrations/${f}`, import.meta.url), 'utf8');
const db = await PGlite.create({ extensions: { pg_trgm, unaccent } });

// Như Supabase: hai role, schema extensions, mặc định cấp execute cho anon (032 phải tự thu lại),
// và f_unaccent của 025.
await db.exec(`
  create schema if not exists extensions;
  create role anon nologin; create role authenticated nologin;
  grant usage on schema public, extensions to anon, authenticated;
  alter default privileges in schema public grant execute on functions to anon, authenticated;
  create extension if not exists pg_trgm with schema extensions;
  create extension if not exists unaccent with schema extensions;
  create or replace function public.f_unaccent(text) returns text
    language sql immutable parallel safe strict set search_path = ''
    as $$ select extensions.unaccent('extensions.unaccent'::regdictionary, $1) $$;`);

for (let i = 0; i < 2; i++) {          // chạy lại được
  await db.exec(mig('032_foods.sql'));
  await db.exec(mig('035_foods_data.sql'));
}

async function as(role, sql, params) {
  await db.exec(`begin; set local role ${role};`);
  try { return await db.query(sql, params); } finally { await db.exec('rollback;'); }
}
const find = async names => (await as('authenticated', 'select public.find_foods($1::text[]) j', [names])).rows[0].j;

const n = (await as('authenticated', 'select count(*)::int n from public.foods')).rows[0].n;
assert.ok(n >= 850, `foods: ${n}`);
assert.equal((await as('authenticated', 'select count(*)::int n from public.food_tags')).rows[0].n, 11);

const names = ['bưởi', 'Rau muống', 'rau muong', 'bia', 'phó mát', 'phô mai', 'nước mắm', 'mật ong',
  'cà phê', 'coffee', 'nước bưởi', 'water spinach', 'xyz123', ' ', 'x'];
const res = await find(names);
for (const r of res) console.log(r.query.padEnd(14), r.match.padEnd(5), r.food?.name_vi ?? '', r.food ? JSON.stringify(r.food.tags) : '');
const by = Object.fromEntries(res.map(r => [r.query, r]));
assert.deepEqual(res.map(r => r.query), names.slice(0, -2), 'giữ thứ tự, bỏ tên rỗng / 1 ký tự');
assert.equal(by['bưởi'].food.name_vi, 'Bưởi, tươi', 'phần trước dấu phẩy thắng "Chè bưởi"');
assert.ok(by['bưởi'].food.tags.includes('buoi'));
assert.equal(by['Rau muống'].food.name_vi, 'Rau muống, tươi', 'tươi trước luộc / khô');
assert.equal(by['rau muong'].food.name_vi, 'Rau muống, tươi', 'không dấu vẫn ra');
assert.equal(by['bia'].food.name_vi, 'Bia (cồn: 4,5 g)');
assert.ok(by['bia'].food.tags.includes('co_con'));
assert.equal(by['phó mát'].food.name_vi, 'Phó mát');
assert.ok(by['phó mát'].food.tags.includes('tyramin'));
assert.equal(by['phô mai'].food.name_vi, 'Phó mát', 'alias từ aliases.csv');
assert.ok(by['nước mắm'].food.name_vi.startsWith('Nước mắm'));
assert.equal(by['mật ong'].food.name_vi, 'Mật ong');
assert.equal(by['cà phê'].food.name_vi, 'Cà phê đen (pha)', 'món thêm từ USDA, alias');
assert.ok(by['cà phê'].food.tags.includes('cafein'));
assert.ok(by['cà phê'].food.usda_fields.includes('potassium_mg'), 'số của USDA được đánh dấu');
assert.equal(by['coffee'].food.name_vi, 'Cà phê đen (pha)');
assert.match(by['cà phê'].food.citation, /^USDA FoodData Central SR Legacy #171890 "Beverages, coffee, brewed/);
assert.equal(by['mật ong'].food.citation, `Viện Dinh dưỡng Quốc gia — Mật ong (mã ${by['mật ong'].food.code})`);
// Cải cúc: Viện chưa có vitamin K → lấy của "Chrysanthemum, garland, raw" (usda_map.csv đã duyệt),
// đủ để gắn giau_vitamin_k (warfarin) — và trích cả món gốc lẫn món USDA.
const cuc = (await find(['cải cúc']))[0].food;
assert.equal(cuc.name_vi, 'Cải cúc, tươi');
assert.deepEqual(cuc.usda_fields, ['vitamin_k_ug']);
assert.ok(cuc.tags.includes('giau_vitamin_k'));
assert.equal(cuc.citation,
  'Viện Dinh dưỡng Quốc gia — Cải cúc, tươi (mã 4013); vitamin K: USDA FoodData Central SR Legacy #169995 "Chrysanthemum, garland, raw" (món tương ứng, Viện chưa có số liệu)');
assert.equal(by['nước bưởi'].food.name_vi, 'Nước ép bưởi');
assert.ok(by['nước bưởi'].food.tags.includes('buoi'));
assert.equal(by['water spinach'].food.name_vi, 'Rau muống, tươi', 'tên tiếng Anh của Viện');
assert.equal(by['xyz123'].match, 'none');
assert.equal(by['xyz123'].food, null);
assert.deepEqual(Object.keys(by['bưởi'].food).sort(),
  ['calcium_mg', 'citation', 'code', 'fat_g', 'fiber_g', 'name_en', 'name_vi', 'potassium_mg', 'sodium_mg',
    'tags', 'usda_fields', 'vitamin_k_ug']);
const noCite = (await as('authenticated', "select count(*)::int n from public.foods where usda_fields <> '{}' and citation not like '%USDA%#' || usda_fdc_id || '%'")).rows[0].n;
assert.equal(noCite, 0, 'mọi món có số USDA đều trích đúng món USDA');

assert.deepEqual((await as('authenticated', 'select public.find_foods(null) j')).rows[0].j, []);
assert.deepEqual((await as('authenticated', "select public.find_foods('{}') j")).rows[0].j, []);
for (const f of ["public.find_foods(array['bưởi'])", "public.food_key('x')"])
  await assert.rejects(as('anon', `select ${f}`), /permission denied/, f);
await assert.rejects(as('anon', 'select count(*) from public.foods'), /permission denied/);
await assert.rejects(as('authenticated', "update public.foods set name_vi = 'x'"), /permission denied/);

console.log(`032 OK (${n} món)`);
```

- [ ] **Step 2: Chạy, thấy hỏng**

```bash
cd scripts/foods
npm install --no-save @electric-sql/pglite@0.5.8
node test032.mjs
```
Expected: lỗi `ENOENT … migrations/032_foods.sql`.

- [ ] **Step 3: `migrations/032_foods.sql`**

```sql
-- 032 · Thực phẩm cho trợ lý AI: thành phần dinh dưỡng + nhóm tương tác thuốc–thực phẩm.
--
-- VÌ SAO CẦN
-- Trợ lý (S28) phải trả lời "uống X với sữa / bưởi / rượu được không" bằng dữ liệu tra
-- được, và khớp tên món tiếng Việt như find_drugs khớp tên thuốc (025/026).
--
-- NGUỒN (bản chụp một lần, không gọi API lúc chạy)
--   foods      853 món của Viện Dinh dưỡng Quốc gia (viendinhduong.vn, Tra cứu giá trị dinh
--              dưỡng thực phẩm), giá trị trên 100 g phần ăn được; null = Viện chưa có số liệu.
--              Kali / natri / vitamin K còn trống ở món thô được lấp bằng USDA SR Legacy (CC0)
--              khi người duyệt đã đồng ý cặp ghép — usda_fields ghi cột nào là số của USDA.
--              Vài món Viện không có (cà phê pha, trà, nước bưởi, cải bó xôi…) lấy nguyên từ USDA,
--              mã 'US<fdc_id>'.
--              citation: câu trích nguồn của món — món gốc của Viện, và với từng số lấy từ
--              USDA thì đúng món USDA (#fdc_id + mô tả). TRỢ LÝ DÙNG SỐ CỦA MÓN NÀO THÌ PHẢI
--              TRÍCH NGUYÊN citation CỦA MÓN ĐÓ.
--   food_tags  nghĩa của từng tag + chữ cần tìm trong phần tương tác của chuyên luận.
-- RPC find_foods(names[]) — cùng khuôn với find_drugs.
--
-- HỆ QUẢ CHO CODE
-- Dữ liệu ở 035_foods_data.sql, SINH bởi scripts/foods/build.py — sửa nguồn (usda_map.csv,
-- usda_extra.csv, aliases.csv) rồi build lại, đừng sửa tay trong DB. Thứ tự chạy: 025 (cần
-- f_unaccent) → 032_foods.sql → 035_foods_data.sql. Cả hai chạy lại được.
--
-- ponytail: ngưỡng của tags là tạm (scripts/foods/foods.py TAGS) — dược sĩ duyệt trước
-- khi trợ lý dùng chúng để cảnh báo.

begin;

create table if not exists public.foods (
  code         text primary key,            -- mã của Viện (5042, 1007014…) hoặc 'US<fdc_id>'
  food_group   integer not null check (food_group between 1 and 15),
  name_vi      text not null,
  name_en      text,
  aliases      text[] not null default '{}',
  energy_kcal  numeric,
  water_g      numeric,
  protein_g    numeric,
  fat_g        numeric,
  carb_g       numeric,
  fiber_g      numeric,
  calcium_mg   numeric,
  iron_mg      numeric,
  potassium_mg numeric,
  sodium_mg    numeric,
  vitamin_c_mg numeric,
  vitamin_k_ug numeric,
  tags         text[] not null default '{}',
  usda_fdc_id  integer,                     -- món USDA đã dùng để lấp / lấy số
  usda_description text,                   -- mô tả của món USDA đó
  usda_fields  text[] not null default '{}', -- cột nào là số của USDA
  source       text not null,
  citation     text not null
);

create table if not exists public.food_tags (
  tag             text primary key,
  label_vi        text not null,
  rule            text not null,
  monograph_terms text[] not null
);

insert into public.food_tags (tag, label_vi, rule, monograph_terms) values
  ('giau_kali',      'Giàu kali',             'kali ≥ 300 mg',                                   array['kali']),
  ('giau_vitamin_k', 'Giàu vitamin K',        'vitamin K ≥ 100 µg',                              array['vitamin k']),
  ('giau_natri',     'Nhiều muối (natri)',    'natri ≥ 600 mg',                                  array['natri', 'muối']),
  ('giau_calci',     'Sữa / giàu calci',      'nhóm 10 (sữa) hoặc calci ≥ 300 mg',               array['calci', 'sữa']),
  ('nhieu_chat_xo',  'Nhiều chất xơ',         'chất xơ ≥ 3 g',                                   array['chất xơ']),
  ('nhieu_chat_beo', 'Nhiều chất béo',        'lipid ≥ 20 g',                                    array['chất béo', 'nhiều mỡ']),
  ('co_con',         'Có cồn',                'nhóm 14 có cồn: bia, rượu',                       array['rượu', 'ethanol', 'alcol', 'cồn']),
  ('buoi',           'Bưởi',                  'tên có ''bưởi'' / grapefruit / pomelo',           array['bưởi', 'grapefruit']),
  ('cafein',         'Có cafein',             'cà phê, trà, ca cao, sô-cô-la',                   array['cafein', 'caffein', 'cà phê']),
  ('tyramin',        'Lên men / ủ (tyramin)', 'mắm, dưa muối, cà muối, phomat, tương, xì dầu, xúc xích, lạp xường', array['tyramin']),
  ('dau_nanh',       'Đậu nành',              'đậu tương, đậu phụ, sữa đậu nành, tào phớ',       array['đậu nành', 'đậu tương'])
on conflict (tag) do update set label_vi = excluded.label_vi, rule = excluded.rule,
  monograph_terms = excluded.monograph_terms;

alter table public.foods enable row level security;
alter table public.food_tags enable row level security;
drop policy if exists "foods read all" on public.foods;
create policy "foods read all" on public.foods for select to authenticated using (true);
drop policy if exists "food tags read all" on public.food_tags;
create policy "food tags read all" on public.food_tags for select to authenticated using (true);
grant select on public.foods, public.food_tags to authenticated;

-- Khoá tìm: bỏ dấu, chữ thường, bỏ phần trong ngoặc ("Bia (cồn: 4,5 g)" → "bia").
create or replace function public.food_key(text)
returns text
language sql immutable parallel safe strict
set search_path = ''
as $$ select btrim(regexp_replace(public.f_unaccent(lower($1)), '\([^()]*\)?', '', 'g')) $$;

-- names → [{query, match: 'food' | 'none', food}], giữ thứ tự, bỏ tên rỗng / 1 ký tự.
-- Thứ tự ưu tiên: đúng khoá cả tên hoặc alias; đúng phần trước dấu phẩy ("bưởi" =
-- "Bưởi, tươi", không phải "Chè bưởi"); món tươi/sống trước món luộc/khô ("Rau muống,
-- tươi"); rồi tên chứa trọn cụm từ hỏi (word_similarity ≥ 0.6) — cả tên tiếng Anh, để
-- trợ lý hỏi lại bằng tiếng Anh khi tên Việt không ra; tên ngắn trước.
-- ponytail: không index — ~860 dòng, quét tuần tự đủ nhanh.
create or replace function public.find_foods(names text[])
returns jsonb
language sql stable
security invoker
set search_path = public, extensions
as $$
  with q as (
    select btrim(n) as query, food_key(n) as k, ord
      from unnest(coalesce(names, '{}')) with ordinality as u(n, ord)
     where length(btrim(n)) >= 2
  )
  select coalesce(jsonb_agg(
           case when f.code is null
             then jsonb_build_object('query', q.query, 'match', 'none', 'food', null)
             else jsonb_build_object('query', q.query, 'match', 'food', 'food', jsonb_build_object(
               'code', f.code, 'name_vi', f.name_vi, 'name_en', f.name_en, 'tags', f.tags,
               'potassium_mg', f.potassium_mg, 'sodium_mg', f.sodium_mg, 'calcium_mg', f.calcium_mg,
               'vitamin_k_ug', f.vitamin_k_ug, 'fat_g', f.fat_g, 'fiber_g', f.fiber_g,
               'usda_fields', f.usda_fields, 'citation', f.citation))
           end order by q.ord), '[]'::jsonb)
    from q
    left join lateral (
      select fo.*
        from foods fo
       cross join lateral (
         select food_key(fo.name_vi) = q.k
                  or q.k = any (select food_key(a) from unnest(fo.aliases) a) as exact,
                food_key(split_part(fo.name_vi, ',', 1)) = q.k as head,
                greatest(word_similarity(q.k, food_key(fo.name_vi)),
                         word_similarity(q.k, food_key(coalesce(fo.name_en, '')))) as sim
       ) s
       where s.exact or s.head or s.sim >= 0.6
       order by s.exact desc, s.head desc, (fo.name_vi ~* ',\s*(tươi|sống)') desc, s.sim desc,
                length(fo.name_vi), fo.code
       limit 1
    ) f on true
$$;

revoke execute on function public.find_foods(text[]) from public, anon;
grant  execute on function public.find_foods(text[]) to authenticated;
revoke execute on function public.food_key(text) from public, anon;
grant  execute on function public.food_key(text) to authenticated;

commit;

-- KIỂM TRA (sau khi chạy 035_foods_data.sql):
--   select count(*) from public.foods;                                          -- 859
--   select public.find_foods(array['bưởi', 'rau muống', 'bia', 'cà phê', 'xyz']);
--     -- Bưởi, tươi · Rau muống, tươi · Bia (cồn: 4,5 g) · Cà phê đen (pha) · none
--   select tag, count(*) from public.foods, unnest(tags) tag group by 1 order by 2 desc;
--   select count(*) filter (where usda_fields <> '{}') from public.foods;      -- số món có số USDA
```

- [ ] **Step 4: Chạy lại** (vẫn trong `scripts/foods`)

Run: `node test032.mjs`
Expected (dòng `tags` có thể thêm nhãn nếu đã duyệt USDA):
```
bưởi           food  Bưởi, tươi ["buoi"]
Rau muống      food  Rau muống, tươi ["giau_kali","giau_vitamin_k"]
rau muong      food  Rau muống, tươi ["giau_kali","giau_vitamin_k"]
bia            food  Bia (cồn: 4,5 g) ["co_con"]
phó mát        food  Phó mát ["giau_calci","giau_natri","nhieu_chat_beo","tyramin"]
phô mai        food  Phó mát ["giau_calci","giau_natri","nhieu_chat_beo","tyramin"]
nước mắm       food  Nước mắm cá ["giau_natri","tyramin"]
mật ong        food  Mật ong []
cà phê         food  Cà phê đen (pha) ["cafein"]
coffee         food  Cà phê đen (pha) ["cafein"]
nước bưởi      food  Nước ép bưởi ["buoi"]
water spinach  food  Rau muống, tươi ["giau_kali","giau_vitamin_k"]
xyz123         none
032 OK (859 món)
```

- [ ] **Step 5: Commit**

```bash
cd ../..
git add migrations/032_foods.sql scripts/foods/test032.mjs
git commit -m "feat(db): 032 — foods, food_tags, find_foods() cho trợ lý AI"
```

---

### Task 5: Tài liệu, đẩy lên

**Files:** Modify `CLAUDE.md`

- [ ] **Step 1: CLAUDE.md** — trong bảng Migration, ngay **trước** dòng bắt đầu bằng `| 033 |`, thêm:

```
| 032 | **Chưa chạy.** Thực phẩm cho trợ lý AI: `foods` (853 món chụp từ API tra cứu của Viện Dinh dưỡng + món USDA, giá trị /100 g, `tags` = nhóm tương tác thuốc–thực phẩm, `usda_fields` = cột lấy từ USDA SR Legacy), `food_tags`, RPC `find_foods(names[])` (khớp tên Việt, alias, tên Anh; chỉ `authenticated`). Chạy `032_foods.sql` rồi `035_foods_data.sql`, sau 025 (cần `f_unaccent`). File data **sinh bởi `scripts/foods/build.py`** — sửa CSV nguồn rồi build lại, đừng sửa tay. Ngưỡng tag là tạm, chờ dược sĩ duyệt |
```
Và sửa câu "032 để dành cho bảng thực phẩm (`feat/vn-food-data`)" ở cuối dòng 033 thành không còn (xoá câu đó).

- [ ] **Step 2: Commit**

```bash
git add CLAUDE.md
git commit -m "docs: 032 trong bảng migration"
```

- [ ] **Step 3: Hỏi Khoa trước khi push.** Rồi:

```bash
git push -u mobile feat/vn-food-data
gh pr create --repo drfamilyoi/drfamilyoi-mobile --base dev --head feat/vn-food-data --title "feat(food): bảng foods + find_foods (032) — Viện Dinh dưỡng, lấp ô trống bằng USDA" --body "Chụp một lần API tra cứu thực phẩm của Viện Dinh dưỡng (853 món); kali/natri/vitamin K còn trống ở món thô lấp bằng USDA SR Legacy (CC0) theo usda_map.csv — Gemini nháp, người duyệt; cà phê pha, trà, nước bưởi, cải bó xôi lấy từ USDA. find_foods khớp tên Việt, alias, tên Anh. Mỗi món có citation — món gốc của Viện + món USDA (#fdc_id, mô tả) cho từng số lấy từ USDA; trợ lý phải trích nguyên. Test: unittest 16 OK, PGlite 032 OK. Plan: docs/superpowers/plans/2026-10-02-vn-food-data.md. Chưa chạy trên Supabase.

🤖 Generated with [Claude Code](https://claude.com/claude-code)"
```

---

### Task 6: Chạy trên Supabase (người có quyền SQL editor)

- [ ] **Step 1:** SQL editor → chạy **`migrations/032_foods.sql`**, rồi **`migrations/035_foods_data.sql`** (~250 KB, một câu insert; quá dài để dán thì chạy bằng `psql` với connection string của project).
- [ ] **Step 2:** Chạy các câu kiểm tra ở cuối `032_foods.sql`. Expected: `859`; `find_foods` ra Bưởi, tươi · Rau muống, tươi · Bia (cồn: 4,5 g) · Cà phê đen (pha) · none.
- [ ] **Step 3:** Đổi dòng 032 trong CLAUDE.md thành `**Đã chạy <ngày>.**`, commit, push.

---

## Sau plan này (không làm ở đây)

1. **Nối agent:** tool `find_foods` trong `AgentLoop` (BE); dòng system prompt "tên Việt không ra thì hỏi
   lại `find_foods` bằng tên tiếng Anh"; lưới cảnh báo thực phẩm trong `Verifier` (tag của món đã tra mà
   `food_tags.monograph_terms` có trong phần tương tác của chuyên luận đã tra → CAUTION + dòng ⚠ cố định);
   thêm alias; ca eval (bưởi + simvastatin, rau muống + warfarin, cà phê + theophylin…). **Dùng số của món
   nào thì trích nguyên `citation` của món đó** (món gốc + món USDA) — đưa vào citations của AiReply và
   kiểm trong `Verifier`.
2. **Dược sĩ duyệt** ngưỡng tag + danh sách món tyramin.
3. **Món ăn** (API `/api/fe/tool/getPageFoodData`, 1.250 món): tên món ("phở bò", "bún chả") → natri.
4. **DDID** (thảo dược, CC BY 4.0) — server từ chối kết nối ngày 02/10; tải CSV bằng trình duyệt, xác nhận license.
